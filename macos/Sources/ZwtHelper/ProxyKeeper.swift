import Foundation
import Darwin
import ZapretCore

/// Sistem SOCKS ve Güvenli Web proxy'sini açar/kapatır, önceki ayarları yedekler ve korur (yardımcı içinde, root).
final class ProxyKeeper {
    let queue = DispatchQueue(label: "com.redriverr.zapret.helper.keeper")
    private var on = false
    private var ownerPid: Int32 = 0
    private var port = 0
    private var failures = 0
    private var gateway: Process?
    private var gatewayOwner: Int32 = 0
    private var gatewayPipe: PipeLog?
    /// Hata döngüsünden sonra yeniden deneme (H46): sahip yaşadıkça, 30 sn'den 10 dk'ya artan aralıkla.
    private var gatewayRetryAt: Date?
    private var gatewayRetryOwner: Int32 = 0
    private var gatewayRetryDelay: TimeInterval = 30

    func handle(_ cmd: HelperCommand, peerPid: Int32 = 0) -> String {
        switch cmd {
        case .proxyOn(let p, let pid):
            proxyOn(port: p, ownerPid: HelperProtocol.owner(claimed: pid, peer: peerPid))
            return HelperProtocol.encodeReply(ok: on, message: on ? "proxy açık" : "proxy açılamadı")
        case .proxyOff:
            proxyOff()
            return HelperProtocol.encodeReply(ok: true, message: "proxy kapalı")
        case .status:
            return HelperProtocol.encodeReply(ok: true, message: HelperProtocol.statusMessage(on: on))
        case .gatewayOn(let pid):
            let err = gatewayOn(ownerPid: HelperProtocol.owner(claimed: pid, peer: peerPid))
            if err == nil { gatewayRetryAt = nil; gatewayRetryDelay = 30 }
            return HelperProtocol.encodeReply(ok: err == nil, message: err ?? "ağ geçidi açık")
        case .gatewayOff:
            gatewayRetryAt = nil
            gatewayOff()
            return HelperProtocol.encodeReply(ok: true, message: "ağ geçidi kapalı")
        }
    }

    func tick() {
        if gateway == nil, let at = gatewayRetryAt, Date() >= at {
            let owner = gatewayRetryOwner
            if kill(owner, 0) == 0 || errno == EPERM {
                if let err = gatewayOn(ownerPid: owner) {
                    gatewayRetryDelay = min(gatewayRetryDelay * 2, 600)
                    gatewayRetryAt = Date().addingTimeInterval(gatewayRetryDelay)
                    log("ağ geçidi yeniden açılamadı (\(Int(gatewayRetryDelay)) sn sonra yeniden): \(err)")
                } else {
                    gatewayRetryAt = nil
                    log("ağ geçidi hata döngüsünden sonra yeniden açıldı")
                }
            } else {
                gatewayRetryAt = nil
            }
        }
        if let g = gateway {
            let ownerAlive = kill(gatewayOwner, 0) == 0 || errno == EPERM
            if !g.isRunning || !ownerAlive {
                log("ağ geçidi durduruluyor (süreç çalışıyor: \(g.isRunning), sahip yaşıyor: \(ownerAlive))")
                gatewayOff()
            }
        }
        guard on else { return }
        let ownerAlive = kill(ownerPid, 0) == 0 || errno == EPERM
        failures = TpwsArgs.isPortFree(port) ? failures + 1 : 0
        if ProxyKeeperLogic.shouldRestore(proxyOn: on, ownerAlive: ownerAlive, engineFailures: failures) {
            log("proxy geri alınıyor (sahip yaşıyor: \(ownerAlive), tpws cevapsız: \(failures))")
            proxyOff()
        }
    }

    func restoreLeftover() {
        if FileManager.default.fileExists(atPath: HelperPaths.backup) {
            log("önceki oturumdan kalan proxy yedeği geri yükleniyor")
            proxyOff()
        }
    }

    private func proxyOn(port p: Int, ownerPid pid: Int32) {
        let services = SystemProxy.parseServices(run([SystemProxy.networksetup, "-listallnetworkservices"]))
        // Var olan yedek kayıtları korunur (zaten açıkken yeniden açmak kullanıcı ayarını ezmesin); oturum
        // sırasında eklenen hizmetler (USB Ethernet, telefon paylaşımı, VPN) önce yedeğe eklenir (gözden geçirme #1).
        var existing: [String: ProxyBackup] = [:]
        if let data = FileManager.default.contents(atPath: HelperPaths.backup),
           let old = try? JSONDecoder().decode([String: ProxyBackup].self, from: data) { existing = old }
        var current: [String: ProxyBackup] = [:]
        for s in services where existing[s] == nil {
            current[s] = ProxyBackup(
                socks: SystemProxy.parseProxy(run([SystemProxy.networksetup, "-getsocksfirewallproxy", s])),
                secureWeb: SystemProxy.parseProxy(run([SystemProxy.networksetup, "-getsecurewebproxy", s])))
        }
        let backup = SystemProxy.mergeBackup(existing: existing, current: current)
        try? FileManager.default.createDirectory(atPath: (HelperPaths.backup as NSString).deletingLastPathComponent,
                                                 withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(backup),
              FileManager.default.createFile(atPath: HelperPaths.backup, contents: data) else {
            log("yedek yazılamadı; proxy açılmadı")
            return
        }
        for s in services { for c in SystemProxy.enableCommands(service: s, port: p) { _ = run(c) } }
        on = true
        ownerPid = pid
        port = p
        failures = 0
        log("proxy açıldı: 127.0.0.1:\(p) (\(services.count) hizmet), sahip pid \(pid)")
    }

    private func proxyOff() {
        if let data = FileManager.default.contents(atPath: HelperPaths.backup),
           let backup = try? JSONDecoder().decode([String: ProxyBackup].self, from: data) {
            for (s, st) in backup { for c in SystemProxy.restoreCommands(service: s, previous: st) { _ = run(c) } }
            try? FileManager.default.removeItem(atPath: HelperPaths.backup)
            log("proxy önceki hâline döndü (\(backup.count) hizmet)")
        }
        on = false
        failures = 0
    }

    /// go-pcap2socks'u başlatır: yalnız root'a ait sabit ikili, yapılandırmayı yardımcı yazar (istemciden yol/argüman alınmaz).
    private func gatewayOn(ownerPid pid: Int32) -> String? {
        if let g = gateway, g.isRunning { gatewayOwner = pid; return nil }
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: HelperPaths.gatewayBinary),
              (attrs[.ownerAccountID] as? NSNumber)?.intValue == 0, fm.isExecutableFile(atPath: HelperPaths.gatewayBinary) else {
            return "Ağ geçidi aracı kurulu değil; yardımcı yeniden kurulmalı."
        }
        let lan = LanShare.pickAddress(LanShare.interfaces())
        let plan = GatewayPlan.make(lanAddress: lan)
        try? fm.createDirectory(atPath: (HelperPaths.gatewayConfig as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        guard fm.createFile(atPath: HelperPaths.gatewayConfig, contents: Data(plan.config(socksPort: GatewayPorts.socks, interfaceAddress: lan).utf8),
                            attributes: [.posixPermissions: 0o644]) else { return "Ağ geçidi yapılandırması yazılamadı." }
        // Çıktı boru + sınırla (H46): ağ kartı kaybolunca go-pcap2socks saniyede yüz binlerce hata satırı yazar
        // (bir kullanıcıda 200 GB). Fırtına sezilince durdurulur, sonra yeniden denenir.
        var storm = LogLimits.gatewayStorm()
        var stormFired = false
        let p = Process()
        let pipe = PipeLog(log: CappedLog(url: URL(fileURLWithPath: HelperPaths.gatewayLog), limit: LogLimits.gateway, truncate: true)) {
            [weak self, weak p] chunk in
            guard !stormFired, storm.feed(chunk) else { return }
            stormFired = true
            guard let self = self, let p = p else { return }
            self.queue.async { self.gatewayStormed(p) }
        }
        p.executableURL = URL(fileURLWithPath: HelperPaths.gatewayBinary)
        p.arguments = [HelperPaths.gatewayConfig]
        p.environment = ["SLOG_LEVEL": "info", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        pipe.attach(to: p)
        do { try p.run() } catch { return "Ağ geçidi başlatılamadı: \(error.localizedDescription)" }
        pipe.didLaunch()
        Thread.sleep(forTimeInterval: 1.5)
        guard p.isRunning else {
            _ = pipe.waitForEnd(timeout: 1)
            let tail = (try? String(contentsOfFile: HelperPaths.gatewayLog, encoding: .utf8))?
                .split(separator: "\n").suffix(3).joined(separator: " | ") ?? ""
            return "Ağ geçidi hemen kapandı. " + tail
        }
        gateway = p
        gatewayPipe = pipe
        gatewayOwner = pid
        log("ağ geçidi açıldı: \(plan.gateway) (\(plan.network)), arayüz \(lan ?? "otomatik"), sahip pid \(pid)")
        return nil
    }

    /// Okuma iş parçacığı hata fırtınası gördü: araç işe yaramıyor (ağ kartı yok), yalnız diski dolduruyor.
    private func gatewayStormed(_ p: Process) {
        guard gateway === p else { return }
        let owner = gatewayOwner
        gatewayOff()
        gatewayRetryOwner = owner
        gatewayRetryAt = Date().addingTimeInterval(gatewayRetryDelay)
        log("ağ geçidi hata döngüsünde (ağ kartı kayboldu? uyku / Wi-Fi kopması): durduruldu, \(Int(gatewayRetryDelay)) sn sonra yeniden denenecek")
    }

    private func gatewayOff() {
        guard let p = gateway else { return }
        gateway = nil
        gatewayPipe = nil
        if p.isRunning {
            p.terminate()
            let deadline = Date().addingTimeInterval(3)
            while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
            if p.isRunning { kill(p.processIdentifier, SIGKILL) }
        }
        log("ağ geçidi kapandı")
    }

    private func run(_ argv: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: argv[0])
        p.arguments = Array(argv.dropFirst())
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { log("çalıştırılamadı: \(argv[0])"); return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private func log(_ s: String) {
        Self.trimOwnLog()
        let d = Data("\(Date()) \(s)\n".utf8)
        _ = d.withUnsafeBytes { write(STDERR_FILENO, $0.baseAddress, $0.count) } // FileHandle.write disk doluyken çöker
    }

    /// Yardımcının kendi günlüğü (launchd StandardErrorPath, ekleme kipi): sınırı aşarsa boşaltılır (H46).
    static func trimOwnLog() {
        var st = stat()
        if fstat(STDERR_FILENO, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, UInt64(st.st_size) > LogLimits.helper {
            _ = ftruncate(STDERR_FILENO, 0)
        }
    }
}
