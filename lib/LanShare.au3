#include-once
#include <AutoItConstants.au3>
#include <FileConstants.au3>
#include <StringConstants.au3>
#include <Date.au3>
#include "Log.au3"
#include "Network.au3"
#include "Process.au3"

; =========================================================================
; --- AĞ PAYLAŞIMI (go-pcap2socks) ---
; Konsol / akıllı TV gibi cihazlar bilgisayardaki zapret üzerinden çıksın diye
; go-pcap2socks yerel ağda sahte bir ağ geçidi olur (Npcap ile). Trafik bilgisayarın
; kendi bağlantılarıyla çıktığı için winws'in --wf-tcp-out filtresine takılır.
; go-pcap2socks'ta DHCP sunucusu yok: cihaza IP elle girilir (bkz. _LanPlan).
; GUI'ye bağlı değildir; saf fonksiyonlar tests/test_lanshare.au3 ile sınanır.
; =========================================================================

Global Const $LAN_EXE_REL = "\bin\go-pcap2socks\go-pcap2socks.exe"
Global Const $LAN_LOG_REL = "\logs\paylasim.log"
; Paylaşılan cihazların DNS'i için yerel şifreli DNS (paketteki dnscrypt-proxy, ayrı portta).
; Sağlayıcı Discord adları için ŞİFRESİZ DNS sorularını düşürüyor (2026-10-27, 1.1.1.1 ve 8.8.8.8'e
; ham UDP ile doğrulandı); go-pcap2socks yalnız şifresiz DNS konuşabildiği için arada bu aracı gerekir.
Global Const $LAN_DNS_DIR_REL = "\bin\dnscrypt-proxy"
Global Const $LAN_DNS_PORT = 5354
Global Const $LAN_DNS_LOG_REL = "\logs\paylasim-dns.log"
Global $__g_iLanDnsPid = 0, $__g_bLanDnsUsed = False
; Son paylaşımda kullanılan DNS yolu (bkz. _LanDnsMode): "sistem" | "paylasim" | "sifresiz" | ""
Global $__g_sLanDnsMode = ""
; Paylaşım ağı için aday /16 önekleri (ev ağıyla çakışmayan ilki seçilir).
Global Const $LAN_PREFIXES = "172.24|10.77|172.29|10.123"

; Npcap durumu: "var" | "uyumsuz" (kurulu ama "WinPcap API-compatible Mode" kapalı; go-pcap2socks
; belgesi bu modu şart koşar) | "yok".
Func _LanNpcapState($bCompatDll, $bNpcapDirDll, $sDriverState)
    If $bCompatDll Then Return "var"
    If $bNpcapDirDll Or $sDriverState <> "" Then Return "uyumsuz"
    Return "yok"
EndFunc

Func _LanNpcapStatus()
    Local $iPid = Run(@ComSpec & " /c sc query npcap", "", @SW_HIDE, $STDOUT_CHILD)
    ProcessWaitClose($iPid, 5)
    Local $sOut = StdoutRead($iPid)
    Return _LanNpcapState(FileExists(@SystemDir & "\wpcap.dll") = 1, FileExists(@SystemDir & "\Npcap\wpcap.dll") = 1, _
            StringInStr($sOut, "SERVICE_NAME") ? "var" : "")
EndFunc

; Bilgisayarın IPv4 adreslerinden ("a,b,c") çakışmayan /16 önekini seçer: "172.24" gibi.
Func _LanPickPrefix($sLocalIPs)
    Local $aPref = StringSplit($LAN_PREFIXES, "|", 2)
    For $sPref In $aPref
        Local $bClash = False
        For $sIP In StringSplit($sLocalIPs, ",", 2)
            $sIP = StringStripWS($sIP, 3)
            If $sIP <> "" And StringLeft($sIP, StringLen($sPref) + 1) = $sPref & "." Then
                $bClash = True
                ExitLoop
            EndIf
        Next
        If Not $bClash Then Return $sPref
    Next
    Return $aPref[0]
EndFunc

; Önekten cihaz ayarları: [ağ (CIDR), ağ geçidi, maske, ilk önerilen cihaz IP'si, son kullanılabilir IP]
Func _LanPlan($sPrefix)
    Local $a[5] = [$sPrefix & ".0.0/16", $sPrefix & ".2.1", "255.255.0.0", $sPrefix & ".2.50", $sPrefix & ".2.254"]
    Return $a
EndFunc

; n'inci cihaz için önerilen IP (1 tabanlı): .2.50, .2.51 ...
Func _LanDeviceIP($sPrefix, $iN)
    If $iN < 1 Then $iN = 1
    If $iN > 200 Then $iN = 200
    Return $sPrefix & ".2." & (49 + $iN)
EndFunc

; go-pcap2socks yapılandırması (config.json, exe'nin yanında).
; $sIfaceIP: dinlenecek kartın BU BİLGİSAYARDAKİ IPv4 adresi (go-pcap2socks belgesi: "interfaceGateway =
; IPv4 address of the physical network interface to capture on"; modemin adresi değil). "" = varsayılan
; rota kartını kendisi seçer.
; Tüm DNS sorguları (53) bilgisayarın çözücüsüne gider: cihaz DNS olarak ağ geçidini kullanabilir.
; $sDnsServers: "|" ile ayrılmış DNS sunucuları (ilk cevap veren kazanır), bkz. _LanDnsServers.
Func _LanBuildConfig($sNetwork, $sLocalIP, $sIfaceIP, $sDnsServers = "local")
    Local $sPcap = '"network": "' & $sNetwork & '", "localIP": "' & $sLocalIP & '"'
    If $sIfaceIP <> "" Then $sPcap &= ', "interfaceGateway": "' & $sIfaceIP & '"'
    Local $sDns = ""
    For $sSrv In StringSplit($sDnsServers, "|", 2)
        If $sSrv = "" Then ContinueLoop
        $sDns &= ($sDns = "" ? "" : ", ") & '{ "address": "' & $sSrv & '" }'
    Next
    Return '{' & @CRLF & _
            '  "pcap": { ' & $sPcap & ' },' & @CRLF & _
            '  "dns": { "servers": [ ' & $sDns & ' ] },' & @CRLF & _
            '  "routing": { "rules": [ { "dstPort": "53", "outboundTag": "dns-out" } ] },' & @CRLF & _
            '  "outbounds": [ { "tag": "", "direct": {} }, { "tag": "dns-out", "dns": {} } ],' & @CRLF & _
            '  "capture": { "enabled": false }' & @CRLF & _
            '}' & @CRLF
EndFunc

; PowerShell çıktısı "ad|açıklama|ev ağı geçidi|tüm IPv4'ler|ortam|kartın IPv4'ü"
; -> [ad, ev ağı geçidi, tüm IPv4'ler (çakışma denetimi için), Wi-Fi mi, kartın kendi IPv4'ü]
Func _LanParseAdapter($sOut)
    Local $a[5] = ["", "", "", False, ""]
    Local $aF = StringSplit(StringStripWS($sOut, 3), "|", 2)
    If UBound($aF) < 6 Then Return $a
    $a[0] = $aF[0]
    $a[1] = StringStripWS($aF[2], 3)
    $a[2] = StringStripWS($aF[3], 3)
    $a[3] = StringRegExp($aF[1] & " " & $aF[4], "(?i)wi-?fi|wireless|802\.11|wlan") = 1
    ; Kartta birden fazla IPv4 olabilir: ilki
    Local $aOwn = StringSplit(StringStripWS($aF[5], 3), ",", 2)
    $a[4] = StringStripWS($aOwn[0], 3)
    Return $a
EndFunc

; Etkin fiziksel kart bilgisi (bkz. _LanParseAdapter). Kart yoksa ad "".
Func _LanReadAdapter()
    Local $sBody = "$c = Get-NetIPConfiguration -InterfaceAlias $adapter.Name; " & _
            "$g = ($c.IPv4DefaultGateway | Select-Object -First 1).NextHop; " & _
            "$ips = (Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object { $_.IPAddress }) -join ','; " & _
            "$own = (Get-NetIPAddress -InterfaceAlias $adapter.Name -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.PrefixOrigin -ne 'WellKnown' } | ForEach-Object { $_.IPAddress }) -join ','; " & _
            "$adapter.Name + '|' + $adapter.InterfaceDescription + '|' + $g + '|' + $ips + '|' + $adapter.PhysicalMediaType + '|' + $own"
    Return _LanParseAdapter(_NetReadPowerShell(_NetWithAdapter($sBody)))
EndFunc

; Log'un son satırlarından kullanıcıya gösterilecek kısa hata nedeni ("" = bilinmiyor).
Func _LanErrorReason($sLogTail)
    ; Yalnızca hata satırları: normal açılış satırları ("Using ethernet interface"...) yanlış neden üretmesin.
    Local $sErrLines = ""
    For $sLine In StringSplit(StringStripCR($sLogTail), @LF, 2)
        If StringRegExp($sLine, "(?i)level=(error|warn)|\berror\b|fatal|panic|couldn't|failed") Then $sErrLines &= $sLine & @LF
    Next
    $sLogTail = $sErrLines
    If StringRegExp($sLogTail, "(?i)wpcap\.dll|couldn't load") Then Return "Npcap yüklenemedi (Npcap'i yeniden kurun)."
    If StringRegExp($sLogTail, "(?i)setup PCAP capture|no such device|interface") Then Return "Ağ kartı dinlenemedi (VPN veya sanal ağ kartı açıksa kapatın)."
    If StringRegExp($sLogTail, "(?i)address already in use|bind") Then Return "Gereken ağ portu başka bir programda."
    If StringRegExp($sLogTail, "(?i)config|json|unmarshal") Then Return "Yapılandırma okunamadı."
    Return ""
EndFunc

; Dosyanın son $iLines satırı.
Func _LanLogTail($sPath, $iLines = 15)
    If Not FileExists($sPath) Then Return ""
    Local $a = StringSplit(StringStripCR(FileRead($sPath)), @LF, 2)
    Local $s = "", $iStart = UBound($a) - $iLines
    If $iStart < 0 Then $iStart = 0
    For $i = $iStart To UBound($a) - 1
        If $a[$i] <> "" Then $s &= $a[$i] & @CRLF
    Next
    Return $s
EndFunc

; Paylaşımı başlatır. Dönüş: süreç PID'i (0 = başlamadı; $sErr nedeni taşır).
; $aPlan/$aAdapter çıkış: kullanılan ayarlar ve kart (arayüzde gösterilir).
Func _LanStart($sRoot, ByRef $aPlan, ByRef $aAdapter, ByRef $sErr)
    $sErr = ""
    Local $sExe = $sRoot & $LAN_EXE_REL
    If Not FileExists($sExe) Then
        $sErr = "go-pcap2socks bulunamadı (" & $sExe & ")."
        Return 0
    EndIf
    Local $sNpcap = _LanNpcapStatus()
    If $sNpcap <> "var" Then
        $sErr = _LanNpcapMessage($sNpcap)
        Return 0
    EndIf
    $aAdapter = _LanReadAdapter()
    If $aAdapter[0] = "" Then
        $sErr = "Etkin fiziksel ağ kartı bulunamadı (VPN veya sanal ağ kartı açıksa kapatın)."
        Return 0
    EndIf
    Local $sPrefix = _LanPickPrefix($aAdapter[2])
    $aPlan = _LanPlan($sPrefix)
    Local $sDir = StringRegExpReplace($sExe, "\\[^\\]+$", "")
    Local $h = FileOpen($sDir & "\config.json", $FO_OVERWRITE + $FO_UTF8_NOBOM)
    If $h = -1 Then
        $sErr = "Yapılandırma yazılamadı (" & $sDir & ")."
        Return 0
    EndIf
    ; DNS: bilgisayar DNSCrypt kullanıyor VE çalışıyorsa onu (ikinci kopya açılmaz); değilse paylaşıma
    ; özel geçici şifreli DNS; o da olmazsa şifresiz.
    Local $bPcLocal = _LanPcUsesLocalDns(_GetActiveAdapterDnsServers())
    Local $bLocalAnswers = $bPcLocal And _LanDnsProbe("127.0.0.1", 53, "discord.com", 2500)
    If $bPcLocal And Not $bLocalAnswers Then _LogWarn("Ağ paylaşımı: bilgisayar DNS'i 127.0.0.1 ama DNSCrypt cevap vermiyor; paylaşıma özel DNS deneniyor")
    Local $bProxy = False
    If Not $bLocalAnswers Then $bProxy = _LanDnsProxyStart($sRoot)
    $__g_sLanDnsMode = _LanDnsMode($bPcLocal, $bLocalAnswers, $bProxy)
    Local $sDnsServers = _LanDnsServers($__g_sLanDnsMode)
    $__g_bLanDnsUsed = $bProxy
    FileWrite($h, _LanBuildConfig($aPlan[0], $aPlan[1], $aAdapter[4], $sDnsServers))
    FileClose($h)
    _LanEnsureFirewall($sExe)

    Local $sLog = $sRoot & $LAN_LOG_REL
    DirCreate($sRoot & "\logs")
    FileDelete($sLog)
    ; Çıktı dosyaya: süreç gizli çalışır, hata nedeni loga ve kullanıcıya ulaşır.
    Local $iPid = Run(@ComSpec & ' /c ""' & $sExe & '" > "' & $sLog & '" 2>&1"', $sDir, @SW_HIDE)
    If $iPid = 0 Then
        $sErr = "go-pcap2socks başlatılamadı."
        Return 0
    EndIf
    ; Erken çökme (Npcap/kart sorunu) genelde ilk saniyede olur.
    Local $hT = TimerInit()
    While TimerDiff($hT) < 2000
        If Not ProcessExists($iPid) Then ExitLoop
        Sleep(100)
    WEnd
    If Not ProcessExists($iPid) Then
        Local $sTail = _LanLogTail($sLog)
        $sErr = _LanErrorReason($sTail)
        If $sErr = "" Then $sErr = "go-pcap2socks hemen kapandı. Ayrıntı: logs\paylasim.log"
        _LanDnsProxyStop()
        _LogWarn("Ağ paylaşımı başlamadı: " & StringReplace(StringStripWS($sTail, 3), @CRLF, " | "))
        Return 0
    EndIf
    _LogInfo("Ağ paylaşımı başladı (PID " & $iPid & ", kart " & $aAdapter[0] & ($aAdapter[3] ? " [Wi-Fi]" : "") & _
            ", ağ " & $aPlan[0] & ", geçit " & $aPlan[1] & ", kart IP " & $aAdapter[4] & ", ev ağı geçidi " & $aAdapter[1] & ", DNS " & $sDnsServers & ")")
    Return $iPid
EndFunc

; Paylaşımı durdurur (cmd + go-pcap2socks süreç ağacı).
Func _LanStop($iPid, $sRoot)
    If $iPid > 0 And ProcessExists($iPid) Then _KillProcessTree($iPid)
    _LanDnsProxyStop()
    $__g_bLanDnsUsed = False
    $__g_sLanDnsMode = ""
    ; Önceki oturumdan kalmış olabilir: yalnızca bu paketteki kopya hedeflenir.
    _KillProcessesUnderDir($sRoot & "\bin\go-pcap2socks")
    _LanLogCompactFile($sRoot)
    _LogInfo("Ağ paylaşımı durduruldu")
EndFunc

; Paylaşım çalışıyor mu? (cmd sarmalayıcısı go-pcap2socks kapanınca o da kapanır)
Func _LanIsRunning($iPid)
    If $__g_bLanDnsUsed And Not _LanDnsProxyRunning() Then Return False ; Discord adları çözülemez hale gelir
    Return $iPid > 0 And ProcessExists($iPid) <> 0
EndFunc

; "netsh ... show rule ... verbose" çıktısında bu exe için kaç kural var (Program: satırları).
; Not: verbose olmadan çıktıda Program satırı yoktur (2026-10-27: her başlatmada kural yineleniyordu).
Func _LanFirewallRuleCount($sShowOut, $sExe)
    Local $n = 0
    For $sLine In StringSplit(StringStripCR($sShowOut), @LF, 2)
        If StringRegExp($sLine, "^\s*Program\s*:") And StringInStr($sLine, $sExe) Then $n += 1
    Next
    Return $n
EndFunc

; Güvenlik duvarında bu exe için tam olarak bir giriş + bir çıkış izni olmasını sağlar (program yönetici
; çalışır; Windows uyarısı beklenmez). Yinelenmiş kurallar bir kez temizlenir.
Func _LanEnsureFirewall($sExe)
    Local $sName = "RedRiveRR Zapret - ağ paylaşımı"
    Local $iPid = Run(@ComSpec & ' /c netsh advfirewall firewall show rule name="' & $sName & '" verbose', "", @SW_HIDE, $STDOUT_CHILD)
    ProcessWaitClose($iPid, 10)
    Local $n = _LanFirewallRuleCount(StdoutRead($iPid), $sExe)
    If $n = 2 Then Return
    If $n > 0 Then RunWait(@ComSpec & ' /c netsh advfirewall firewall delete rule name="' & $sName & '"', "", @SW_HIDE)
    Local $iIn = RunWait(@ComSpec & ' /c netsh advfirewall firewall add rule name="' & $sName & '" dir=in action=allow program="' & $sExe & '" enable=yes profile=any', "", @SW_HIDE)
    Local $iOut = RunWait(@ComSpec & ' /c netsh advfirewall firewall add rule name="' & $sName & '" dir=out action=allow program="' & $sExe & '" enable=yes profile=any', "", @SW_HIDE)
    If $iIn = 0 And $iOut = 0 Then
        _LogInfo("Ağ paylaşımı: güvenlik duvarı izni eklendi" & ($n > 0 ? " (" & $n & " yinelenmiş kural temizlendi)" : ""))
    Else
        _LogWarn("Ağ paylaşımı: güvenlik duvarı izni eklenemedi (netsh " & $iIn & "/" & $iOut & ")")
    EndIf
EndFunc

Func _LanNpcapMessage($sState)
    If $sState = "uyumsuz" Then Return "Npcap kurulu ama 'WinPcap API-compatible Mode' kapalı. Npcap'i bu seçenek işaretli olarak yeniden kurun."
    If $sState = "yok" Then Return "Npcap kurulu değil. npcap.com adresinden indirip kurun ('WinPcap API-compatible Mode' işaretli olsun)."
    Return ""
EndFunc

; go-pcap2socks açılışta cihazda girilecek MTU'yu yazar (PS5 ve Switch'te elle girilmesi gerekir).
; Log'dan sayıyı çıkarır; bulunamazsa "".
Func _LanParseMtu($sLog)
    Local $a = StringRegExp($sLog, "(?i)\bmtu\b\D{0,30}(\d{3,5})", 1)
    If @error Then Return ""
    Local $n = Number($a[0])
    If $n < 576 Or $n > 9000 Then Return ""
    Return String($n)
EndFunc

; ------------------------------------------------------------------------
; Paylaşım DNS'i
; ------------------------------------------------------------------------

; Bilgisayarın DNS'i yerel DNSCrypt mi? ("127.0.0.1,::1" gibi)
Func _LanPcUsesLocalDns($sPcDns)
    Return StringRegExp($sPcDns, "(^|[,\s])127\.0\.0\.1($|[,\s])") = 1
EndFunc

; Paylaşımın DNS yolu:
;   "sistem"   bilgisayar zaten DNSCrypt kullanıyor ve 127.0.0.1:53 Discord adını çözüyor -> ikinci kopya AÇILMAZ
;   "paylasim" paylaşıma özel geçici şifreli DNS (127.0.0.1:5354) hazır
;   "sifresiz" ikisi de yok -> şifresiz DNS (Discord adları sağlayıcıda düşebilir)
Func _LanDnsMode($bPcLocal, $bLocalAnswers, $bProxyOk)
    If $bPcLocal And $bLocalAnswers Then Return "sistem"
    If $bProxyOk Then Return "paylasim"
    Return "sifresiz"
EndFunc

; DNS yolundan go-pcap2socks sunucu listesi.
Func _LanDnsServers($sMode)
    If $sMode = "sistem" Then Return "127.0.0.1:53"
    If $sMode = "paylasim" Then Return "127.0.0.1:" & $LAN_DNS_PORT
    Return "1.1.1.1:53|8.8.8.8:53|local"
EndFunc

; Kullanıcıya gösterilecek açıklama.
Func _LanDnsModeText($sMode)
    Switch $sMode
        Case "sistem"
            Return "Bilgisayardaki DNSCrypt servisi (şifreli)"
        Case "paylasim"
            Return "Paylaşıma özel şifreli DNS"
        Case "sifresiz"
            Return "Şifresiz DNS: Discord açılmayabilir"
    EndSwitch
    Return ""
EndFunc

Func _LanDnsModeCurrent()
    Return $__g_sLanDnsMode
EndFunc

; dnscrypt-proxy yapılandırmasından paylaşım kopyası: dinleme adresi ve sunucu listesi önbellek dosyaları
; değişir (bilgisayarın DNSCrypt servisi aynı klasörde çalışıyorsa aynı dosyaya iki süreç yazmasın).
Func _LanDnsProxyToml($sToml, $iPort)
    Local $s = StringRegExpReplace($sToml, "(?m)^listen_addresses\s*=.*$", "listen_addresses = ['127.0.0.1:" & $iPort & "']")
    Return StringRegExpReplace($s, "(?m)^(\s*cache_file\s*=\s*')([^'/\\]+\.md)'", "${1}paylasim-${2}'")
EndFunc

; Sunucu listesi önbelleklerinin paylaşım kopyaları (imzalarıyla); yoksa ilk açılışta indirilmesi gerekirdi.
Func __LanDnsCopyCaches($sDir)
    For $sName In StringSplit("public-resolvers.md|relays.md", "|", 2)
        For $sExt In StringSplit("|.minisig", "|", 2)
            Local $sSrc = $sDir & "\" & $sName & $sExt, $sDst = $sDir & "\paylasim-" & $sName & $sExt
            If FileExists($sSrc) And (Not FileExists($sDst) Or FileGetTime($sSrc, 0, 1) > FileGetTime($sDst, 0, 1)) Then FileCopy($sSrc, $sDst, 1)
        Next
    Next
EndFunc

; A kaydı için DNS sorgu paketi (binary).
Func _LanDnsQuery($sName, $iId)
    Local $s = Hex(BitAND($iId, 0xFFFF), 4) & "01000001000000000000"
    For $sLabel In StringSplit($sName, ".", 2)
        If $sLabel = "" Then ContinueLoop
        $s &= Hex(StringLen($sLabel), 2) & StringTrimLeft(StringToBinary($sLabel, 1), 2)
    Next
    Return Binary("0x" & $s & "0000010001")
EndFunc

; Yerel DNS'e ham UDP sorusu; $iTimeoutMs içinde cevap gelirse True.
Func _LanDnsProbe($sIP, $iPort, $sName, $iTimeoutMs = 2000)
    UDPStartup()
    Local $aSock = UDPOpen($sIP, $iPort)
    If @error Then Return False
    Local $iId = Random(1, 65535, 1)
    UDPSend($aSock, _LanDnsQuery($sName, $iId))
    Local $hT = TimerInit(), $bOk = False
    While TimerDiff($hT) < $iTimeoutMs
        Local $bData = UDPRecv($aSock, 512, 1)
        If BinaryLen($bData) >= 12 And Dec(Hex(BinaryMid($bData, 1, 2))) = $iId Then
            $bOk = True
            ExitLoop
        EndIf
        Sleep(50)
    WEnd
    UDPCloseSocket($aSock)
    Return $bOk
EndFunc

; Paylaşım için yerel şifreli DNS'i başlatır (sistem DNS'ine dokunmaz). Discord adını çözene kadar
; en fazla 25 sn bekler. Dönüş: True = hazır.
Func _LanDnsProxyStart($sRoot)
    _LanDnsProxyStop()
    Local $sDir = $sRoot & $LAN_DNS_DIR_REL
    If Not FileExists($sDir & "\dnscrypt-proxy.exe") Or Not FileExists($sDir & "\dnscrypt-proxy.toml") Then Return False
    Local $h = FileOpen($sDir & "\paylasim.toml", $FO_OVERWRITE + $FO_UTF8_NOBOM)
    If $h = -1 Then Return False
    FileWrite($h, _LanDnsProxyToml(FileRead($sDir & "\dnscrypt-proxy.toml"), $LAN_DNS_PORT))
    FileClose($h)
    __LanDnsCopyCaches($sDir)
    Local $sLog = $sRoot & $LAN_DNS_LOG_REL
    FileDelete($sLog)
    $__g_iLanDnsPid = Run(@ComSpec & ' /c ""' & $sDir & '\dnscrypt-proxy.exe" -config paylasim.toml > "' & $sLog & '" 2>&1"', $sDir, @SW_HIDE)
    If $__g_iLanDnsPid = 0 Then Return False
    Local $hT = TimerInit()
    While TimerDiff($hT) < 25000
        If Not ProcessExists($__g_iLanDnsPid) Then ExitLoop
        If _LanDnsProbe("127.0.0.1", $LAN_DNS_PORT, "discord.com", 1500) Then
            _LogInfo("Ağ paylaşımı: yerel şifreli DNS hazır (127.0.0.1:" & $LAN_DNS_PORT & ", " & Int(TimerDiff($hT) / 1000) & " sn)")
            Return True
        EndIf
        Sleep(500)
    WEnd
    _LogWarn("Ağ paylaşımı: yerel şifreli DNS hazırlanamadı; şifresiz DNS'e düşülüyor (Discord adları çözülemeyebilir)")
    _LanDnsProxyStop()
    Return False
EndFunc

; Yalnızca kendi başlattığımız kopyayı (PID) kapatır; kullanıcının DNSCrypt servisine dokunulmaz.
Func _LanDnsProxyStop()
    If $__g_iLanDnsPid > 0 And ProcessExists($__g_iLanDnsPid) Then _KillProcessTree($__g_iLanDnsPid)
    $__g_iLanDnsPid = 0
EndFunc

Func _LanDnsProxyRunning()
    Return $__g_iLanDnsPid > 0 And ProcessExists($__g_iLanDnsPid) <> 0
EndFunc

; =========================================================================
; --- BAĞLI CİHAZLAR (go-pcap2socks çıktısından) ---
; go-pcap2socks bir cihaz katılınca  msg="Device <IP> (<MAC>) joined the network"  ve her bağlantıda
; msg="[TCP] Connection" source=<IP>:<port>  yazar. Çıktı (logs\paylasim.log) her saniye yalnız yeni
; eklenen kısmından okunur. MAC adresi tutulmaz ve gösterilmez: yalnız ilk üç baytından (OUI) üretici
; etiketi bulunur (veri\cihaz-ureticileri.txt, scripts\make-vendors.ps1 ile üretilir).
; Tablo: [n][5] = IP, ilk görülme, son etkinlik ("YYYY/MM/DD HH:MM:SS"), bağlantı sayısı, tür (üretici).
; =========================================================================
Global Const $LAN_VENDORS_REL = "\veri\cihaz-ureticileri.txt"
Global Const $LAN_ACTIVE_SEC = 60 ; son yeni bağlantı bu kadar saniye içindeyse "Etkin"
Global $__g_aLanDevices[0][5]
Global $__g_iLanLogPos = 0, $__g_sLanLogRest = "", $__g_sLanVendors = ""

; go-pcap2socks zaman damgası -> _DateDiff biçimi: time=2026-10-27T02:21:48.426+03:00 -> 2026/10/27 02:21:48
Func _LanLogTime($sLine)
    Local $a = StringRegExp($sLine, "time=(\d{4})-(\d\d)-(\d\d)T(\d\d:\d\d:\d\d)", 1)
    If @error Then Return ""
    Return $a[0] & "/" & $a[1] & "/" & $a[2] & " " & $a[3]
EndFunc

Func __LanDeviceIndex(ByRef $aDev, $sIP)
    For $i = 0 To UBound($aDev) - 1
        If $aDev[$i][0] = $sIP Then Return $i
    Next
    Return -1
EndFunc

; MAC adresinden cihaz türü (saf). $sTable: "OUI<TAB>Etiket" satırları. Rastgele (yerel yönetilen) adresler
; telefon/tabletlerin gizlilik özelliğidir; üretici bilinemez.
Func _LanVendorFromMac($sMac, $sTable)
    Local $sHex = StringUpper(StringRegExpReplace($sMac, "[^0-9A-Fa-f]", ""))
    If StringLen($sHex) <> 12 Then Return ""
    If BitAND(Dec(StringLeft($sHex, 2)), 2) Then Return "Gizli adres (telefon / tablet olabilir)"
    Local $a = StringRegExp($sTable, "(?m)^" & StringLeft($sHex, 6) & "\t([^\r\n]+)", 1)
    If @error Then Return ""
    Return $a[0]
EndFunc

; Çıktı satırlarını cihaz tablosuna işler (saf). Dönüş: tabloya yeni eklenen cihaz sayısı.
Func _LanDevicesUpdate(ByRef $aDev, $sText, $sVendors = "")
    Local $iNew = 0
    For $sLine In StringSplit(StringStripCR($sText), @LF, 2)
        Local $bConn = False, $sKind = ""
        Local $m = StringRegExp($sLine, 'msg="Device (\d{1,3}(?:\.\d{1,3}){3}) ', 1)
        If Not @error Then
            Local $mm = StringRegExp($sLine, 'msg="Device [\d.]+ \(([0-9A-Fa-f:-]{17})\)', 1)
            If Not @error Then $sKind = _LanVendorFromMac($mm[0], $sVendors)
        Else
            $m = StringRegExp($sLine, 'Connection" source=(\d{1,3}(?:\.\d{1,3}){3}):', 1)
            If @error Then ContinueLoop
            $bConn = True
        EndIf
        Local $sT = _LanLogTime($sLine)
        Local $i = __LanDeviceIndex($aDev, $m[0])
        If $i < 0 Then
            $i = UBound($aDev)
            ReDim $aDev[$i + 1][5]
            $aDev[$i][0] = $m[0]
            $aDev[$i][1] = $sT
            $aDev[$i][2] = $sT
            $aDev[$i][3] = 0
            $aDev[$i][4] = ""
            $iNew += 1
        ElseIf $sT <> "" Then
            $aDev[$i][2] = $sT
        EndIf
        If $sKind <> "" Then $aDev[$i][4] = $sKind
        If $bConn Then $aDev[$i][3] += 1
    Next
    Return $iNew
EndFunc

; Son etkinliğe göre kısa durum (saf): $LAN_ACTIVE_SEC içinde "Etkin", bir saat içinde "N dk önce", sonra "HH:MM'de".
; Not: çıktı yalnız YENİ bağlantıları yazar; ayrılan cihaz 1 dk içinde "Etkin" olmaktan çıkar, bağlı ama boşta
; bekleyen cihaz da öyle görünebilir.
Func _LanDeviceAgo($sLast, $sNow)
    If $sLast = "" Then Return ""
    Local $iSec = _DateDiff("s", $sLast, $sNow)
    If @error Then Return ""
    If $iSec < $LAN_ACTIVE_SEC Then Return "Etkin"
    If $iSec < 120 Then Return "1 dk önce"
    If $iSec < 3600 Then Return Int($iSec / 60) & " dk önce"
    Return StringMid($sLast, 12, 5) & "'de"
EndFunc

Func _LanDevicesReset()
    ReDim $__g_aLanDevices[0][5]
    $__g_iLanLogPos = 0
    $__g_sLanLogRest = ""
EndFunc

; Paylaşım çıktısının yeni kısmını okuyup tabloya işler. Dönüş: yeni bağlanan cihaz sayısı.
Func _LanDevicesPoll($sRoot)
    Local $sLog = $sRoot & $LAN_LOG_REL
    If $__g_sLanVendors = "" Then $__g_sLanVendors = FileRead($sRoot & $LAN_VENDORS_REL) ; yoksa "" (tür gösterilmez)
    Local $h = FileOpen($sLog, $FO_READ + $FO_BINARY)
    If $h = -1 Then Return 0
    ; Boyut açık dosyadan ölçülür: go-pcap2socks dosyayı açık tutup yazarken klasör kaydındaki boyut
    ; (FileGetSize) güncellenmiyor; ilk okumadan sonra hiç yeni satır görülmüyordu (2026-10-27, H29).
    FileSetPos($h, 0, $FILE_END)
    Local $iSize = FileGetPos($h)
    If $iSize < $__g_iLanLogPos Then _LanDevicesReset() ; dosya yeniden başladı
    If $iSize = $__g_iLanLogPos Then
        FileClose($h)
        Return 0
    EndIf
    FileSetPos($h, $__g_iLanLogPos, $FILE_BEGIN)
    Local $bData = FileRead($h, $iSize - $__g_iLanLogPos)
    FileClose($h)
    $__g_iLanLogPos += BinaryLen($bData)
    ; Yarım kalan son satır bir sonraki okumaya bırakılır.
    Local $sText = $__g_sLanLogRest & BinaryToString($bData, $SB_UTF8)
    Local $iCut = StringInStr($sText, @LF, 0, -1)
    $__g_sLanLogRest = StringMid($sText, $iCut + 1)
    Return _LanDevicesUpdate($__g_aLanDevices, StringLeft($sText, $iCut), $__g_sLanVendors)
EndFunc

; =========================================================================
; --- PAYLAŞIM KAYDI: boyut ve gizlilik ---
; go-pcap2socks her yeni bağlantıyı (cihaz IP'si -> hedef adres) bir satır yazar: dakikada 20–700 satır.
; Bu satırlar yalnız çalışırken (bağlı cihazlar listesi) gerekir. Paylaşım durunca ya da açılışta
; kalmış kayıtta bağlantı satırları silinir, MAC adresleri maskelenir; başlık, katılma ve hata satırları
; (sorun bildirmek için) kalır. Çalışırken $LAN_LOG_MAX_BYTES aşılırsa paylaşım yeniden başlatılır.
; =========================================================================
Global Const $LAN_LOG_MAX_BYTES = 64 * 1024 * 1024
; Hata döngüsü (H46): ağ kartı kaybolunca (uyku, kablo, Wi-Fi) go-pcap2socks okuma döngüsünde beklemeden
; "read packet error" yazar: saniyede onlarca MB (bir kullanıcıda kayıt 200 GB oldu). Normal kullanım dakikada ~100 KB.
Global Const $LAN_LOG_STORM_BYTES = 16 * 1024 * 1024

; İki denetim arasında kayıt $LAN_LOG_STORM_BYTES'tan çok büyüdüyse go-pcap2socks hata döngüsündedir (saf).
Func _LanLogStorm($iPrevSize, $iSize)
    Return $iPrevSize > 0 And $iSize - $iPrevSize > $LAN_LOG_STORM_BYTES
EndFunc

; Kaydı küçültür (saf): bağlantı satırları atılır, MAC adresleri maskelenir.
Func _LanLogCompact($sText)
    Local $s = ""
    For $sLine In StringSplit(StringStripCR($sText), @LF, 2)
        If $sLine = "" Or StringInStr($sLine, 'Connection" source=') Then ContinueLoop
        $s &= StringRegExpReplace($sLine, "(?i)\b(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}\b", "xx:xx:xx:xx:xx:xx") & @CRLF
    Next
    Return $s
EndFunc

; Paylaşım kaydını küçültür (paylaşım kapalıyken). Değiştiyse True.
; Sınırı aşmış kayıt (ör. denetimsiz kalmış hata döngüsü, H46) okunmaz — bellek ve süre yetmez — silinir.
Func _LanLogCompactFile($sRoot, $iMaxBytes = $LAN_LOG_MAX_BYTES)
    Local $sLog = $sRoot & $LAN_LOG_REL
    If Not FileExists($sLog) Then Return False
    Local $iSize = FileGetSize($sLog)
    If $iSize > $iMaxBytes Then
        FileDelete($sLog)
        _LogWarn("Ağ paylaşımı kaydı çok büyüktü (" & Round($iSize / 1048576) & " MB); okunmadan silindi")
        Return True
    EndIf
    Local $sOld = FileRead($sLog)
    If @error Then Return False
    Local $sNew = _LanLogCompact($sOld)
    If $sNew == StringReplace(StringStripCR($sOld), @LF, @CRLF) Then Return False
    Local $h = FileOpen($sLog, $FO_OVERWRITE + $FO_UTF8_NOBOM)
    If $h = -1 Then Return False
    FileWrite($h, $sNew)
    FileClose($h)
    Return True
EndFunc

; Çalışan paylaşımın kayıt boyutu (açık dosyadan; klasör kaydındaki boyut yazılırken güncellenmiyor).
Func _LanLogSize($sRoot)
    Local $h = FileOpen($sRoot & $LAN_LOG_REL, $FO_READ + $FO_BINARY)
    If $h = -1 Then Return 0
    FileSetPos($h, 0, $FILE_END)
    Local $i = FileGetPos($h)
    FileClose($h)
    Return $i
EndFunc
