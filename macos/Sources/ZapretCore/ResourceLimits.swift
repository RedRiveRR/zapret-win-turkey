import Foundation
import Darwin

/// Süreç kaynak sınırları (taslak).
public enum ResourceLimits {
    public static func desiredOpenFiles(soft: rlim_t, hard: rlim_t, target: rlim_t) -> rlim_t { soft }
    @discardableResult
    public static func raiseOpenFiles(target: rlim_t = 8192) -> rlim_t { 0 }
}
