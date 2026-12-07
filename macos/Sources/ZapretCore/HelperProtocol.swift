import Foundation

/// Uygulama → yönetici yardımcısı komutları. Yardımcı yalnız bunları kabul eder (spec 7.4).
public enum HelperCommand: Equatable {
    case proxyOn(port: Int, ownerPid: Int32)
    case proxyOff
    case status
    /// Ağ paylaşımı (v3): go-pcap2socks sabit konumdan, yardımcının yazdığı yapılandırmayla; sahip ölünce durur.
    case gatewayOn(ownerPid: Int32)
    case gatewayOff
}

public enum HelperError: Error, Equatable {
    case badJson
    case unknownCommand(String)
    case badPort
    case missingPid
}

public enum HelperPaths {
    public static let label = "com.redriverr.zapret.helper"
    public static let socket = "/var/run/com.redriverr.zapret.helper.sock"
    public static let binary = "/Library/PrivilegedHelperTools/com.redriverr.zapret.helper"
    public static let plist = "/Library/LaunchDaemons/com.redriverr.zapret.helper.plist"
    public static let backup = "/Library/Application Support/RedRiveRR Zapret/proxy-yedek.json"
    public static let gatewayBinary = "/Library/PrivilegedHelperTools/com.redriverr.zapret.pcap2socks"
    public static let gatewayConfig = "/Library/Application Support/RedRiveRR Zapret/pcap2socks.json"
    public static let gatewayLog = "/var/log/com.redriverr.zapret.pcap2socks.log"
}

/// Günlük sınırları (H46). Her dosya en çok bu kadar + bir `.1` yedeği.
public enum LogLimits {
    public static let app: UInt64 = 5 * 1024 * 1024
    public static let tpws: UInt64 = 2 * 1024 * 1024
    public static let gateway: UInt64 = 10 * 1024 * 1024
    public static let helper: UInt64 = 1 * 1024 * 1024
    /// go-pcap2socks okuma/yazma hatası: 10 sn'de 2000 satır = hata döngüsü (normal çalışmada hiç görülmez).
    public static func gatewayStorm() -> LogStorm {
        LogStorm(patterns: ["read packet error", "write packet error"], threshold: 2000, window: 10)
    }
}

/// Yardımcının sürümü. 2: Güvenli Web Proxy'yi de yönetir (Discord güncelleyicisi için). 3: ağ geçidi (go-pcap2socks).
/// 4: günlükler sınırlı, go-pcap2socks hata döngüsünde durdurulup yeniden denenir (H46).
/// Eski (sürümsüz) yardımcı `status` yanıtında sürüm vermez; uygulama onu yeniden kurar.
extension HelperProtocol {
    public static let version = 4

    public static func statusMessage(on: Bool) -> String { "\(on ? "acik" : "kapali") v\(version)" }

    public static func parseVersion(_ statusMessage: String) -> Int? {
        guard let last = statusMessage.split(separator: " ").last, last.hasPrefix("v") else { return nil }
        return Int(last.dropFirst())
    }
}

/// Satır başına bir JSON: {"cmd":"proxyOn","port":1080,"pid":123} · {"cmd":"proxyOff"} · {"cmd":"status"}
public enum HelperProtocol {
    public static func decode(_ line: String) -> Result<HelperCommand, HelperError> {
        guard let data = line.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let cmd = obj["cmd"] as? String else { return .failure(.badJson) }
        switch cmd {
        case "proxyOn":
            // Sayı olmalı (metin "1080" kabul edilmez); Bool'un NSNumber olarak gelmesi de reddedilir.
            guard let n = obj["port"] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  n.doubleValue == n.doubleValue.rounded(), (1024...65535).contains(n.intValue) else { return .failure(.badPort) }
            guard let p = obj["pid"] as? NSNumber, p.int32Value > 0 else { return .failure(.missingPid) }
            return .success(.proxyOn(port: n.intValue, ownerPid: p.int32Value))
        case "proxyOff": return .success(.proxyOff)
        case "gatewayOn":
            guard let p = obj["pid"] as? NSNumber, p.int32Value > 0 else { return .failure(.missingPid) }
            return .success(.gatewayOn(ownerPid: p.int32Value))
        case "gatewayOff": return .success(.gatewayOff)
        case "status": return .success(.status)
        default: return .failure(.unknownCommand(cmd))
        }
    }

    public static func encode(_ cmd: HelperCommand) -> String {
        switch cmd {
        case .proxyOn(let port, let pid): return Json.object(["cmd": "proxyOn", "port": port, "pid": Int(pid)])
        case .proxyOff: return Json.object(["cmd": "proxyOff"])
        case .gatewayOn(let pid): return Json.object(["cmd": "gatewayOn", "pid": Int(pid)])
        case .gatewayOff: return Json.object(["cmd": "gatewayOff"])
        case .status: return Json.object(["cmd": "status"])
        }
    }

    public static func encodeReply(ok: Bool, message: String) -> String {
        Json.object(["ok": ok, "mesaj": message])
    }
}

/// Proxy'yi koruma kararı (yardımcı her 2 sn'de çağırır): sahip uygulama öldüyse ya da tpws kapısı
/// art arda `engineFailureLimit` kez cevap vermediyse proxy geri alınır — yoksa Mac'in interneti kesilir.
public enum ProxyKeeperLogic {
    public static let engineFailureLimit = 3

    public static func shouldRestore(proxyOn: Bool, ownerAlive: Bool, engineFailures: Int) -> Bool {
        proxyOn && (!ownerAlive || engineFailures >= engineFailureLimit)
    }
}

extension HelperProtocol {
    /// Proxy/ağ geçidinin sahibi: soketin öbür ucundaki süreç (çekirdek, LOCAL_PEERPID); okunamazsa istemcinin bildirdiği.
    /// Yalnız istemcinin JSON'una güvenilirse başka bir pid (ör. 1) verilip "sahip ölünce geri al" koruması kapatılabilirdi.
    public static func owner(claimed: Int32, peer: Int32) -> Int32 { peer > 0 ? peer : claimed }
}
