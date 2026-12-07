#include-once
#include <AutoItConstants.au3>
#include "Log.au3"
#include "Process.au3"
#include "Winws.au3"

; =========================================================================
; --- WINDOWS SERVİSİ ---
; Kurma, strateji güncelleme, kaldırma ve durum sorgulama. GUI'ye bağımlı değildir.
; _Service*Parse* ve _ServiceBuildBinPath saf fonksiyonlardır (birim testli).
;
; Kurulumda servis otomatik başlar (gecikmesiz: Discord zapret'ten önce açılıp takılmasın).
; Çökme/kapatılma sonrası otomatik yeniden başlatma İSTEĞE BAĞLIDIR ve varsayılan kapalıdır:
; hile koruma (anti-cheat) yazılımları winws'i kapattığında onu inatla geri açmak oyun
; hesabına risk oluşturabilir (ADR-007). Kullanıcı açarsa yeniden başlatma sınırlıdır.
; =========================================================================

Global Const $SERVICE_DESCRIPTION = "RedRiveRR Zapret - DPI atlatma motoru (winws). Bu programın Servis düğmeleriyle yönetilir."

; winws yolu ve argümanlardan sc.exe binPath değerini üretir (iç tırnaklar \" ile kaçışlanır).
Func _ServiceBuildBinPath($sExePath, $sArgs)
    Return StringReplace('"' & $sExePath & '" ' & $sArgs, '"', '\"')
EndFunc

; binPath içeren sc.exe komut satırı. cmd.exe'siz çalıştırılır: cmd \" kaçışını tanımaz, her " tırnak
; durumunu değiştirir; stratejideki "<s1" / "s1<d1" gibi değerler yönlendirme sayılıp komut hiç
; çalışmıyordu (servis kurulamıyor / güncellenemiyordu). sc.exe C çalışma zamanı kurallarıyla \"'i doğru okur.
Func _ServiceScBinPathCmd($sVerb, $sName, $sBinPath, $sTail = "")
    Return '"' & @SystemDir & '\sc.exe" ' & $sVerb & " " & $sName & ' binPath= "' & $sBinPath & '"' & ($sTail = "" ? "" : " " & $sTail)
EndFunc

; "sc query" çıktısından durum: RUNNING, STOPPED, START_PENDING, STOP_PENDING...
; Servis yoksa "", servis var ama STATE satırı okunamıyorsa "UNKNOWN".
Func _ServiceParseState($sQueryOut)
    If Not StringInStr($sQueryOut, "SERVICE_NAME") Then Return ""
    Local $a = StringRegExp($sQueryOut, "(?m)^\s*STATE\s*:\s*\d+\s+(\w+)", 1)
    If @error Then Return "UNKNOWN"
    Return $a[0]
EndFunc

; "sc qc" çıktısından binPath.
Func _ServiceParseBinPath($sQcOut)
    Local $a = StringRegExp($sQcOut, "(?m)^\s*BINARY_PATH_NAME\s*:\s*(.+?)\s*$", 1)
    If @error Then Return ""
    Return $a[0]
EndFunc

; "sc qc" çıktısından başlangıç türü: "AUTO_START", "AUTO_START (DELAYED)", "DEMAND_START", "DISABLED".
Func _ServiceParseStartType($sQcOut)
    Local $a = StringRegExp($sQcOut, "(?m)^\s*START_TYPE\s*:\s*\d+\s+(\w+)(\s+\(DELAYED\))?", 1)
    If @error Then Return ""
    If UBound($a) > 1 And StringStripWS($a[1], 3) <> "" Then Return $a[0] & " (DELAYED)"
    Return $a[0]
EndFunc

Func __ServiceSc($sArgs)
    Local $iPid = Run(@ComSpec & " /c sc " & $sArgs, "", @SW_HIDE, $STDOUT_CHILD + $STDERR_MERGED)
    If $iPid = 0 Then Return ""
    ProcessWaitClose($iPid, 30)
    Return StdoutRead($iPid)
EndFunc

Func _ServiceGetState($sName)
    Return _ServiceParseState(__ServiceSc("query " & $sName))
EndFunc

Func _ServiceGetConfig($sName)
    Return __ServiceSc("qc " & $sName)
EndFunc

Func _ServiceIsInstalled($sName)
    Return _ServiceGetState($sName) <> ""
EndFunc

; Servis durumunun $sState olmasını bekler (ms). Olduysa True.
Func _ServiceWaitState($sName, $sState, $iTimeoutMs)
    Local $hT = TimerInit()
    While TimerDiff($hT) < $iTimeoutMs
        If _ServiceGetState($sName) = $sState Then Return True
        Sleep(200)
    WEnd
    Return _ServiceGetState($sName) = $sState
EndFunc

; Kurtarma ayarı. Açıkken: çökme/dışarıdan kapatılma sonrası 10 sn ve 60 sn sonra en fazla
; 2 kez yeniden başlatılır, sonra durur (sayaç 24 saatte sıfırlanır) — anti-cheat ile sonsuz
; döngüye girmesin. Kapalıyken kurtarma eylemleri temizlenir. Tekrar çağrılabilir.
Func _ServiceSetRecovery($sName, $bEnable)
    If $bEnable Then
        ; Üçüncü eylem açıkça "none": aksi halde Windows son eylemi (restart) sonsuza dek tekrarlar.
        RunWait(@ComSpec & " /c sc failure " & $sName & " reset= 86400 actions= restart/10000/restart/60000/none/0", "", @SW_HIDE)
        RunWait(@ComSpec & " /c sc failureflag " & $sName & " 1", "", @SW_HIDE)
    Else
        RunWait(@ComSpec & " /c sc failure " & $sName & " reset= 0 actions= none/0", "", @SW_HIDE)
        RunWait(@ComSpec & " /c sc failureflag " & $sName & " 0", "", @SW_HIDE)
    EndIf
EndFunc

; Kullanıcıya otomatik yeniden başlatmayı sorar. Cevap $sIniPath [Service] AutoRestart'ta saklanır
; ve sonraki kurulumda varsayılan düğme olur. İlk kez: varsayılan Hayır (ADR-007).
Func _ServiceAskRecovery($sIniPath)
    Local $bPrev = (IniRead($sIniPath, "Service", "AutoRestart", "0") = "1")
    Local $iAns = MsgBox(($bPrev ? 4 : 4 + 256) + 32 + 8192, "Otomatik Yeniden Başlatma", _
            "Zapret servisi kapanırsa (çökme veya başka bir program tarafından kapatılma) Windows onu otomatik yeniden başlatsın mı?" & @CRLF & @CRLF & _
            "Hile korumalı (anti-cheat) oyun oynuyorsanız HAYIR önerilir: bazı hile korumaları Zapret'i kapatır ve tekrar tekrar açılması hesabınız için risk oluşturabilir." & @CRLF & @CRLF & _
            "Evet derseniz en fazla 2 kez (10 sn ve 60 sn sonra) yeniden başlatılır, sonra durur.")
    Local $bYes = ($iAns = 6)
    IniWrite($sIniPath, "Service", "AutoRestart", $bYes ? "1" : "0")
    Return $bYes
EndFunc

; Servisi kurar ve başlatır. Dönüş: sc create çıkış kodu (0 = başarılı).
Func _ServiceInstall($sName, $sExePath, $sArgs, $bRecovery = False)
    Local $iCreate = RunWait(_ServiceScBinPathCmd("create", $sName, _ServiceBuildBinPath($sExePath, $sArgs), "start= auto"), "", @SW_HIDE)
    If $iCreate <> 0 Then Return $iCreate
    RunWait(@ComSpec & ' /c sc description ' & $sName & ' "' & $SERVICE_DESCRIPTION & '"', "", @SW_HIDE)
    _ServiceSetRecovery($sName, $bRecovery)
    RunWait(@ComSpec & " /c sc start " & $sName, "", @SW_HIDE)
    Return 0
EndFunc

; Kurulu servisin stratejisini (binPath) değiştirip yeniden başlatır; DNS'e dokunmaz.
; Dönüş: True = yeni ayarla çalışıyor.
Func _ServiceUpdateArgs($sName, $sExePath, $sArgs)
    RunWait(@ComSpec & " /c sc stop " & $sName, "", @SW_HIDE)
    _ServiceWaitState($sName, "STOPPED", 10000)
    Local $iCfg = RunWait(_ServiceScBinPathCmd("config", $sName, _ServiceBuildBinPath($sExePath, $sArgs)), "", @SW_HIDE)
    If $iCfg <> 0 Then
        RunWait(@ComSpec & " /c sc start " & $sName, "", @SW_HIDE)
        Return SetError(1, $iCfg, False)
    EndIf
    RunWait(@ComSpec & " /c sc start " & $sName, "", @SW_HIDE)
    Return _ServiceWaitState($sName, "RUNNING", 10000)
EndFunc

; Servisin binPath'ini "sc qc"den okunan ham değere geri yükler (ör. başarısız onarım sonrası).
Func _ServiceRestoreBinPath($sName, $sRawBinPath)
    If $sRawBinPath = "" Then Return False
    RunWait(@ComSpec & " /c sc stop " & $sName, "", @SW_HIDE)
    _ServiceWaitState($sName, "STOPPED", 10000)
    Local $iCfg = RunWait(_ServiceScBinPathCmd("config", $sName, StringReplace($sRawBinPath, '"', '\"')), "", @SW_HIDE)
    RunWait(@ComSpec & " /c sc start " & $sName, "", @SW_HIDE)
    Return $iCfg = 0 And _ServiceWaitState($sName, "RUNNING", 10000)
EndFunc

; Eski sürümün kurduğu servis tüm UDP'yi yakalıyorsa (açılışta DHCP'yi bozar, H31) komutu düzeltir.
; Çalışıyorsa yeni komutla yeniden başlatılır (birkaç saniye), durmuşsa yalnız kayıt değişir.
; Düzeltildiyse True.
Func _ServiceMigrateDhcpFilter($sName)
    Local $sRaw = _ServiceParseBinPath(_ServiceGetConfig($sName))
    If $sRaw = "" Then Return False
    Local $sFixed = _WinwsArgsFixFilterless(_WinwsArgsFixDhcp($sRaw))
    If $sFixed == $sRaw Then Return False
    Local $bOk
    If _ServiceGetState($sName) = "RUNNING" Then
        $bOk = _ServiceRestoreBinPath($sName, $sFixed)
    Else
        $bOk = RunWait(_ServiceScBinPathCmd("config", $sName, StringReplace($sFixed, '"', '\"')), "", @SW_HIDE) = 0
    EndIf
    If $bOk Then
        _LogInfo("Servis komutu düzeltildi (DHCP UDP 67 yakalanmaz H31; syndata/OOB filtresiz H39)")
    Else
        _LogWarn("Servis komutu düzeltilemedi (H31/H39)")
    EndIf
    Return $bOk
EndFunc

; Servisi durdurur (strateji testleri için). Durduysa True.
Func _ServiceStop($sName, $iTimeoutMs = 10000)
    RunWait(@ComSpec & " /c sc stop " & $sName, "", @SW_HIDE)
    Return _ServiceWaitState($sName, "STOPPED", $iTimeoutMs)
EndFunc

Func _ServiceStart($sName, $iTimeoutMs = 10000)
    RunWait(@ComSpec & " /c sc start " & $sName, "", @SW_HIDE)
    Return _ServiceWaitState($sName, "RUNNING", $iTimeoutMs)
EndFunc

; ------------------------------------------------------------------------
; Sürücü kalıntısı temizliği (H20)
; ------------------------------------------------------------------------

; WinDivert / monkey sürücü kayıtları silinebilir mi? Kullanımdaki sürücü "silinmek üzere"
; işaretlenir; servis ya da analiz durunca sürücü yeniden yüklenemez (servis başlamaz,
; analizde her aday anında düşer, puanlar 0.0). Bu yüzden zapret çalışırken dokunulmaz.
;   $bWinwsRunning: winws.exe / winws2.exe süreci var mı, $sSvcState: servisin durumu ("" = kurulu değil)
Func _ServiceDriverCleanupAllowed($bWinwsRunning, $sSvcState)
    If $bWinwsRunning Then Return False
    If $sSvcState = "RUNNING" Or StringInStr($sSvcState, "PENDING") Then Return False
    Return True
EndFunc

; Eski sürücü kayıtlarını temizler; zapret (süreç veya $sServiceName servisi) çalışıyorsa atlar.
; Temizlendiyse True.
Func _ServiceDriverCleanup($sServiceName)
    Local $bWinws = (ProcessExists("winws.exe") <> 0) Or (ProcessExists("winws2.exe") <> 0)
    Local $sState = _ServiceGetState($sServiceName)
    If Not _ServiceDriverCleanupAllowed($bWinws, $sState) Then
        _LogInfo("Sürücü temizliği atlandı: zapret çalışıyor (winws=" & $bWinws & ", servis=" & $sState & ")")
        Return False
    EndIf
    RunWait(@ComSpec & " /c sc stop WinDivert & sc delete WinDivert & sc stop WinDivert14 & sc delete WinDivert14 & sc stop monkey & sc delete monkey", "", @SW_HIDE)
    Return True
EndFunc
