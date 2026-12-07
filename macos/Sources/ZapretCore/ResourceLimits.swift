import Foundation
import Darwin

/// Süreç kaynak sınırları. launchd'den açılan GUI uygulamaları ve LaunchDaemon'lar 256 açık dosya sınırıyla başlar
/// (`launchctl limit maxfiles`). Ön proxy her bağlantı için 2 tanıtıcı kullanır (istemci + tpws): sistem proxy'si tüm
/// uygulamaların trafiğini taşıdığından ~120 eş zamanlı bağlantıda yeni bağlantılar asılı kalıyordu.
public enum ResourceLimits {
    /// setrlimit bunun üstünü reddeder (OPEN_MAX, kern.maxfilesperproc varsayılanı).
    public static let openMax: rlim_t = 10240

    /// Yumuşak sınır hedefe (sert sınırı aşmadan) yükseltilir; hiçbir zaman düşürülmez.
    public static func desiredOpenFiles(soft: rlim_t, hard: rlim_t, target: rlim_t) -> rlim_t {
        max(soft, min(target, hard))
    }

    /// Açık dosya sınırını yükseltir (alt süreçler — tpws, go-pcap2socks — de devralır). Sonuçtaki yumuşak sınır.
    @discardableResult
    public static func raiseOpenFiles(target: rlim_t = 8192) -> rlim_t {
        var rl = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &rl) == 0 else { return 0 }
        let want = desiredOpenFiles(soft: rl.rlim_cur, hard: min(rl.rlim_max, openMax), target: target)
        if want != rl.rlim_cur {
            var n = rl
            n.rlim_cur = want
            _ = setrlimit(RLIMIT_NOFILE, &n)
            _ = getrlimit(RLIMIT_NOFILE, &rl)
        }
        return rl.rlim_cur
    }
}
