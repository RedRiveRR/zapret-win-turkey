import Foundation
import Darwin

/// Boyut sınırlı günlük (H46: bir kullanıcıda go-pcap2socks hata döngüsü günlüğü 200 GB yaptı).
/// Dosya `limit`i aşacaksa `<ad>.1`'e taşınır (eski .1 silinir) ve yeni dosya açılır: toplam en çok ≈ 2 × limit.
/// Açılışta sınırı aşmış eski dosyalar (önceki sürümlerden) silinir. Yazma hataları (disk dolu) yutulur, çökme yok.
/// İş parçacığı güvenli.
public final class CappedLog {
    public let url: URL
    public let limit: UInt64
    private let lock = NSLock()
    private var handle: FileHandle?
    private var size: UInt64 = 0

    public init(url: URL, limit: UInt64, truncate: Bool = false) {
        self.url = url
        self.limit = limit
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if truncate || Self.fileSize(url) > limit { try? fm.removeItem(at: url) }
        if Self.fileSize(backupURL) > limit { try? fm.removeItem(at: backupURL) }
    }

    deinit { try? handle?.close() }

    public var backupURL: URL { URL(fileURLWithPath: url.path + ".1") }

    public func write(line: String) { write(Data((line + "\n").utf8)) }

    public func write(_ data: Data) {
        guard !data.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        if handle == nil { open() }
        if size > 0 && size + UInt64(data.count) > limit { rotate() }
        guard let h = handle else { return }
        do { try h.write(contentsOf: data); size += UInt64(data.count) } catch { /* disk dolu vb.: günlük kaybı kabul */ }
    }

    public func close() {
        lock.lock(); defer { lock.unlock() }
        try? handle?.close()
        handle = nil
    }

    private func open() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o644]) }
        handle = try? FileHandle(forWritingTo: url)
        size = (try? handle?.seekToEnd()) ?? 0
    }

    private func rotate() {
        try? handle?.close()
        handle = nil
        let fm = FileManager.default
        try? fm.removeItem(at: backupURL)
        try? fm.moveItem(at: url, to: backupURL)
        try? fm.removeItem(at: url) // taşıma olmadıysa yine de sınır aşılmasın
        open()
    }

    static func fileSize(_ url: URL) -> UInt64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.uint64Value ?? 0
    }
}

/// Bir sürecin stdout + stderr'ini boru üzerinden `CappedLog`'a aktarır (sürecin dosyaya doğrudan yazması sınırsızdır).
/// Kullanım: `attach(to:)` → `process.run()` → `didLaunch()`. Okuma ayrı iş parçacığında; süreç bitince (EOF) günlük kapanır.
/// `onChunk` okuma iş parçacığında çağrılır (hata fırtınası sezmek için).
public final class PipeLog {
    private let pipe = Pipe()
    private let log: CappedLog
    private let onChunk: ((String) -> Void)?
    private let done = DispatchSemaphore(value: 0)
    private var started = false

    public init(log: CappedLog, onChunk: ((String) -> Void)? = nil) {
        self.log = log
        self.onChunk = onChunk
    }

    public func attach(to p: Process) {
        p.standardOutput = pipe
        p.standardError = pipe
    }

    /// Süreç başladıktan sonra çağrılır: yazma ucunu bu süreçte kapatır (yoksa EOF gelmez), okumayı başlatır.
    public func didLaunch() {
        guard !started else { return }
        started = true
        try? pipe.fileHandleForWriting.close()
        let reader = pipe.fileHandleForReading
        let log = self.log, onChunk = self.onChunk, done = self.done
        Thread.detachNewThread {
            let fd = reader.fileDescriptor
            var buf = [UInt8](repeating: 0, count: 64 * 1024)
            while true {
                let n = buf.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
                if n > 0 {
                    let d = Data(buf[0..<n])
                    log.write(d)
                    onChunk?(String(decoding: d, as: UTF8.self))
                } else if n < 0 && errno == EINTR {
                    continue
                } else {
                    break
                }
            }
            try? reader.close()
            log.close()
            done.signal()
        }
    }

    /// Okuma bitene (süreç kapanıp boru boşalana) kadar bekler.
    public func waitForEnd(timeout: TimeInterval) -> Bool {
        guard started else { return true }
        guard done.wait(timeout: .now() + timeout) == .success else { return false }
        done.signal() // sonraki bekleyenler için
        return true
    }
}

/// Hata fırtınası sezici: `window` saniye içinde kalıplardan `threshold` kez görülürse true.
/// go-pcap2socks ağ kartı kaybolunca (uyku, Wi-Fi/kablo kopması) okuma döngüsünde beklemeden
/// "read packet error" yazar: saniyede yüz binlerce satır.
public struct LogStorm {
    public let patterns: [String]
    public let threshold: Int
    public let window: TimeInterval
    private var hits: [(time: Date, count: Int)] = []

    public init(patterns: [String], threshold: Int, window: TimeInterval) {
        self.patterns = patterns
        self.threshold = threshold
        self.window = window
    }

    public mutating func feed(_ chunk: String, at t: Date = Date()) -> Bool {
        var n = 0
        for p in patterns {
            var r = chunk.startIndex..<chunk.endIndex
            while let f = chunk.range(of: p, range: r) { n += 1; r = f.upperBound..<chunk.endIndex }
        }
        hits.removeAll { t.timeIntervalSince($0.time) > window }
        if n > 0 { hits.append((t, n)) }
        return hits.reduce(0) { $0 + $1.count } >= threshold
    }

    public mutating func reset() { hits = [] }
}
