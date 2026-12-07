import XCTest
@testable import ZapretCore

/// Günlük boyutu (H46): bir kullanıcıda go-pcap2socks hata döngüsü günlüğü 200 GB'a çıkardı.
/// Hiçbir günlük sınırsız büyümemeli; hata fırtınası sezilmeli.
final class LogLimitTests: XCTestCase {
    private func tmpURL(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zwt-test-\(UUID().uuidString)-\(name)")
    }

    private func size(_ url: URL) -> UInt64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.uint64Value ?? 0
    }

    private func backup(_ url: URL) -> URL { URL(fileURLWithPath: url.path + ".1") }

    func testCappedLogRotatesAtLimit() {
        let url = tmpURL("app.log")
        let log = CappedLog(url: url, limit: 1000)
        for i in 0..<500 { log.write(line: "satır \(i) — biraz uzun bir günlük satırı") }
        log.close()
        XCTAssertLessThanOrEqual(size(url), 1000)
        XCTAssertGreaterThan(size(backup(url)), 0)
        XCTAssertLessThanOrEqual(size(backup(url)), 1000)
        // Son satır yeni dosyada
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        XCTAssertTrue(text.hasSuffix("satır 499 — biraz uzun bir günlük satırı\n"))
    }

    func testCappedLogAppendsAndCountsExistingSize() throws {
        let url = tmpURL("app.log")
        try Data(repeating: 65, count: 900).write(to: url)
        let log = CappedLog(url: url, limit: 1000)
        log.write(line: String(repeating: "b", count: 200)) // 900 + 201 > 1000 → önce döndür
        log.close()
        XCTAssertEqual(size(backup(url)), 900)
        XCTAssertEqual(size(url), 201)
    }

    func testCappedLogTruncateOnOpen() throws {
        let url = tmpURL("tpws.log")
        try Data(repeating: 65, count: 500).write(to: url)
        let log = CappedLog(url: url, limit: 1000, truncate: true)
        log.write(line: "yeni")
        log.close()
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "yeni\n")
    }

    /// Eski büyük dosya (önceki sürümden kalan 200 GB gibi) açılışta döndürülür; .1 de sınırı aşıyorsa silinir.
    func testCappedLogDropsOversizedLeftover() throws {
        let url = tmpURL("app.log")
        try Data(repeating: 65, count: 5000).write(to: url)
        let log = CappedLog(url: url, limit: 1000)
        log.write(line: "x")
        log.close()
        XCTAssertEqual(size(url), 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backup(url).path))
    }

    /// Süreç çıktısı boru üzerinden sınırlı dosyaya: süreç ne kadar yazarsa yazsın toplam ≤ 2 × sınır.
    func testPipeLogCapsProcessOutput() throws {
        let url = tmpURL("pcap.log")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "i=0; while [ $i -lt 20000 ]; do echo 'time=x level=ERROR msg=\"read packet error: %w\"'; i=$((i+1)); done"]
        var seen = 0
        let lock = NSLock()
        let pipeLog = PipeLog(log: CappedLog(url: url, limit: 64 * 1024, truncate: true)) { chunk in
            lock.lock(); seen += chunk.count; lock.unlock()
        }
        pipeLog.attach(to: p)
        try p.run()
        pipeLog.didLaunch()
        p.waitUntilExit()
        XCTAssertTrue(pipeLog.waitForEnd(timeout: 10))
        XCTAssertLessThanOrEqual(size(url), 64 * 1024)
        XCTAssertLessThanOrEqual(size(backup(url)), 64 * 1024)
        lock.lock(); XCTAssertGreaterThan(seen, 500_000); lock.unlock() // ~20000 × 45 bayt hepsi okundu
    }

    func testStormDetectedAboveThresholdInWindow() {
        var s = LogStorm(patterns: ["read packet error", "write packet error"], threshold: 100, window: 10)
        let t0 = Date(timeIntervalSince1970: 1000)
        let line = "time=x level=ERROR msg=\"read packet error: %w\" err=\"device not configured\"\n"
        XCTAssertFalse(s.feed(String(repeating: line, count: 99), at: t0))
        XCTAssertTrue(s.feed(line, at: t0.addingTimeInterval(1)))
    }

    func testStormCountsExpireOutsideWindow() {
        var s = LogStorm(patterns: ["read packet error"], threshold: 100, window: 10)
        let t0 = Date(timeIntervalSince1970: 1000)
        let line = "msg=\"read packet error: %w\"\n"
        XCTAssertFalse(s.feed(String(repeating: line, count: 90), at: t0))
        XCTAssertFalse(s.feed(String(repeating: line, count: 90), at: t0.addingTimeInterval(11)))
    }

    func testNormalTrafficIsNotStorm() {
        var s = LogStorm(patterns: ["read packet error"], threshold: 100, window: 10)
        let line = "time=x level=INFO msg=\"[TCP] Connection\" source=172.24.2.50:5000 dest=1.2.3.4:443\n"
        XCTAssertFalse(s.feed(String(repeating: line, count: 10_000), at: Date()))
    }

    /// tpws de boru + sınırla yazılır: motor günlüğü sınırı aşamaz.
    func testEngineLogIsCapped() throws {
        let url = tmpURL("tpws.log")
        let e = TpwsEngine(port: 1, pidFile: tmpURL("pid"), logLimit: 32 * 1024)
        try e.launch(argv: ["/bin/sh", "-c", "i=0; while [ $i -lt 5000 ]; do echo 'accept: Too many open files'; i=$((i+1)); done; sleep 0.5"],
                     logURL: url)
        let deadline = Date().addingTimeInterval(10)
        while e.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertLessThanOrEqual(size(url), 32 * 1024)
        XCTAssertGreaterThan(size(url), 0)
    }
}
