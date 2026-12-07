import Foundation

/// Boyut sınırlı günlük (taslak).
public final class CappedLog {
    public let url: URL
    public let limit: UInt64
    public init(url: URL, limit: UInt64, truncate: Bool = false) { self.url = url; self.limit = limit }
    public func write(_ data: Data) {}
    public func write(line: String) {}
    public func close() {}
}

/// Süreç çıktısını sınırlı günlüğe aktarır (taslak).
public final class PipeLog {
    public init(log: CappedLog, onChunk: ((String) -> Void)? = nil) {}
    public func attach(to p: Process) {}
    public func didLaunch() {}
    public func waitForEnd(timeout: TimeInterval) -> Bool { false }
}

/// Hata fırtınası sezici (taslak).
public struct LogStorm {
    public init(patterns: [String], threshold: Int, window: TimeInterval) {}
    public mutating func feed(_ chunk: String, at t: Date) -> Bool { false }
}
