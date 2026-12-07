// RedRiveRR Zapret (macOS) giriş noktası.
import AppKit
import ZapretCore

// Yardımcı bağlantıyı reddedip kapatırsa write SIGPIPE ile uygulamayı öldürmesin (gözden geçirme #4)
signal(SIGPIPE, SIG_IGN)
// Ön proxy bağlantı başına 2 tanıtıcı kullanır; launchd'nin 256 sınırı ~120 bağlantıda tıkanıyordu (tpws de devralır).
ResourceLimits.raiseOpenFiles()

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // yalnız menü çubuğu; Dock simgesi yok
app.run()
