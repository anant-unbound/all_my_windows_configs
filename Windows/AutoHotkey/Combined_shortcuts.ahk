#Requires AutoHotkey v2.0
#SingleInstance Force
#WinActivateForce

LastActiveWindowByDesktop := Map()
DesktopTransitionDepth := 0

; Relaunch under AutoHotkey64_UIA.exe if started without UIAccess (e.g. double-clicked in Explorer)
EnsureUIAccess()

; Automatically register this script to run when Windows starts
EnsureStartupShortcut()

SetTitleMatchMode(2)

; Automatically maximize newly opened Notepad windows
SetTimer(WatchNotepadWindows, 500)

; Remember the active app on every virtual desktop
SetTimer(RememberActiveWindow, 200)

; Initialize SumatraPDF CDisplayEx-style magnifying lens
SumatraLens.Init()


; ============================================================
; APPLICATION SHORTCUTS
; ============================================================

; Win + E opens File Pilot. If it is already running, duplicate its current
; tab into a new File Pilot window instead of trying to switch to it.
#e::OpenFilePilot()

; Win + F opens Edge in InPrivate mode
#f::Run("msedge.exe --inprivate")

; Windows + Enter opens and focuses an Alacritty window ($ forces keyboard hook)
$#Enter::OpenAlacritty()

; Ctrl + Alt + R reloads this script
^!r::Reload()


; ============================================================
; WINDOW SHORTCUTS
; ============================================================

; Guard against closing/maximizing the Desktop or Taskbar
#HotIf IsUsableAppWindow(WinExist("A"))
; Alt + Shift + Q closes the active window (falls back to Alt+F4 if UIPI blocks WM_CLOSE)
!+q::CloseActiveWindow()

; Alt + Shift + A toggles fullscreen
!+a::Send("{F11}")

; Alt + Shift + M toggles maximize / restore on the active window (falls back to Win+Up/Down if UIPI blocks WM_SYSCOMMAND)
!+m::ToggleMaximizeActiveWindow()
#HotIf

; Middle mouse button pastes (terminals use Ctrl+Shift+V)
#HotIf WinActive("ahk_exe alacritty.exe")
MButton::Send("^+v")
#HotIf
MButton::Send("^v")

; Block bare Tab / Shift+Tab in Readest so WebView2 focus doesn't jump to chapter edges
#HotIf WinActive("ahk_exe readest.exe")
Tab::return
+Tab::return
#HotIf

; SumatraPDF: Tab toggles between zoomed Fullscreen and Presentation mode
; (for double-page spreads), then returns to Fullscreen with centered horizontal scroll.
#HotIf IsSumatraCanvasActive()
Tab::ToggleSumatraDoubleSpread()
#HotIf


; ============================================================
; SWITCH TO A VIRTUAL DESKTOP
;
; Win + 1-9 switches to desktops 1-9
; Win + 0 switches to desktop 10
; Missing desktops are created automatically
; ============================================================

Loop 10 {
    n := A_Index
    key := (n = 10) ? "0" : String(n)
    Hotkey("#" key, ((d, *) => SwitchToDesktop(d)).Bind(n))
}

; Keep the standard shortcuts, but restore focus after switching
^#Left::SwitchRelativeDesktop(-1)
^#Right::SwitchRelativeDesktop(1)


; ============================================================
; MOVE ACTIVE WINDOW TO A VIRTUAL DESKTOP
;
; Win + Shift + 1-9 moves the active window
; Win + Shift + 0 moves it to desktop 10
; You remain on your current desktop
; ============================================================

Loop 10 {
    n := A_Index
    key := (n = 10) ? "0" : String(n)
    Hotkey("#+" key, ((d, *) => MoveActiveWindowToDesktop(d)).Bind(n))
}


; ============================================================
; PRIVATE SEARCH
; ============================================================

; Alt + Shift + G searches selected text in a Zen private window
!+g::GoogleSelectedTextInZenPrivate()


; ============================================================
; STARTUP REGISTRATION
; ============================================================

GetPreferredAhkExe() {
    if A_IsCompiled
        return A_ScriptFullPath
    SplitPath(A_AhkPath, , &ahkDir)
    uiaPath := ahkDir "\AutoHotkey64_UIA.exe"
    return FileExist(uiaPath) ? uiaPath : A_AhkPath
}

HasUIAccess() {
    hToken := 0
    if !DllCall("Advapi32\OpenProcessToken", "Ptr", DllCall("Kernel32\GetCurrentProcess", "Ptr"), "UInt", 0x0008, "Ptr*", &hToken, "Int")
        return false
    uia := 0
    retLen := 0
    ok := DllCall("Advapi32\GetTokenInformation", "Ptr", hToken, "Int", 26, "UInt*", &uia, "UInt", 4, "UInt*", &retLen, "Int")
    DllCall("Kernel32\CloseHandle", "Ptr", hToken)
    return ok && (uia != 0)
}

EnsureUIAccess() {
    if A_IsCompiled || HasUIAccess()
        return

    for arg in A_Args {
        if (arg = "/no-uia")
            return
    }

    uiaPath := GetPreferredAhkExe()
    if (uiaPath = A_AhkPath || !FileExist(uiaPath))
        return

    try {
        Run(Chr(34) uiaPath Chr(34) " " Chr(34) A_ScriptFullPath Chr(34) " /no-uia", A_ScriptDir)
        ExitApp()
    }
}

EnsureStartupShortcut() {
    shortcutPath := A_Startup "\Personal AutoHotkeys.lnk"

    target := GetPreferredAhkExe()
    arguments := A_IsCompiled ? "" : (Chr(34) A_ScriptFullPath Chr(34))

    ; Keep an existing correct shortcut, but repair missing/stale shortcuts.
    try {
        FileGetShortcut(shortcutPath, &existingTarget, &existingDir, &existingArgs)
        if (existingTarget = target && existingDir = A_ScriptDir && existingArgs == arguments)
            return
    }

    try {
        FileCreateShortcut(
            target,
            shortcutPath,
            A_ScriptDir,
            arguments,
            "Personal AutoHotkey shortcuts"
        )
    } catch as error {
        MsgBox(
            "The startup shortcut could not be created:`n`n" error.Message,
            "Personal AutoHotkeys"
        )
    }
}


; ============================================================
; NOTEPAD AUTO-MAXIMIZE
; ============================================================

WatchNotepadWindows(*) {
    static seenWindows := Map()
    static retryCounts := Map()
    closedWindows := []

    for hwnd in seenWindows {
        if !WinExist("ahk_id " hwnd)
            closedWindows.Push(hwnd)
    }

    for hwnd in closedWindows
        seenWindows.Delete(hwnd)

    staleRetries := []
    for hwnd in retryCounts {
        if !WinExist("ahk_id " hwnd)
            staleRetries.Push(hwnd)
    }

    for hwnd in staleRetries
        retryCounts.Delete(hwnd)

    for hwnd in WinGetList("ahk_exe notepad.exe") {
        if !seenWindows.Has(hwnd) {
            try {
                WinMaximize("ahk_id " hwnd)
                seenWindows[hwnd] := true
                if retryCounts.Has(hwnd)
                    retryCounts.Delete(hwnd)
            } catch {
                attempts := retryCounts.Get(hwnd, 0) + 1
                ; Stop retrying immediately on ERROR_ACCESS_DENIED (5, e.g. elevated Notepad) or after 5 tries.
                if (A_LastError = 5 || attempts >= 5) {
                    seenWindows[hwnd] := true
                    if retryCounts.Has(hwnd)
                        retryCounts.Delete(hwnd)
                } else {
                    retryCounts[hwnd] := attempts
                }
            }
        }
    }
}


; ============================================================
; APPLICATION LAUNCHING AND FOCUS
; ============================================================

OpenFilePilot() {
    ; Do not send Ctrl+N until the shortcut keys are released.
    KeyWait("e")
    WaitForKeys("LWin", "RWin")

    filePilotPath := EnvGet("LOCALAPPDATA") "\Voidstar\FilePilot\FPilot.exe"

    if !FileExist(filePilotPath) {
        MsgBox("File Pilot was not found at:`n`n" filePilotPath, "Application shortcut")
        return
    }

    ; File Pilot's Ctrl+N command duplicates the active tab into a new window.
    ; Avoid FocusWindowAcrossDesktops here: its virtual-desktop transition is
    ; the path that can leave File Pilot in the unusable task-switcher state.
    ; File Pilot can leave a maximized window parked off-screen. Windows then
    ; shows it as a black Alt+Tab thumbnail even though it cannot be activated.
    ; Hide only those parked windows; normal File Pilot windows are untouched.
    HideParkedFilePilotWindows()
    mainWindow := FindOnScreenFilePilotWindow()

    if mainWindow {
        windowsBeforeNew := Map()

        for hwnd in WinGetList("ahk_exe FPilot.exe")
            windowsBeforeNew[hwnd] := true

        if ForceActivateWindow(mainWindow) {
            Sleep(100)
            Send("^n")

            newWindow := WaitForNewWindow(
                "ahk_exe FPilot.exe",
                windowsBeforeNew,
                2500
            )

            if newWindow
                ForceActivateWindow(newWindow)

            return
        }
    }

    ; First launch, or a recovery fallback if the running window cannot be
    ; activated. File Pilot will handle the second invocation itself.
    LaunchAndFocusApp(filePilotPath, "ahk_exe FPilot.exe", false)
}


FindOnScreenFilePilotWindow() {
    for hwnd in WinGetList("ahk_exe FPilot.exe") {
        try {
            WinGetPos(&x, &y, &width, &height, "ahk_id " hwnd)

            ; Windows parks virtual-desktop/failed windows near -16000. Keep
            ; support for a real monitor positioned to the left or above 0.
            if (width > 0 && height > 0 && x > -15000 && y > -15000)
                return hwnd
        }
    }

    return 0
}


HideParkedFilePilotWindows() {
    for hwnd in WinGetList("ahk_exe FPilot.exe") {
        try {
            WinGetPos(&x, &y, &width, &height, "ahk_id " hwnd)

            if (width > 0 && height > 0 && x <= -15000 && y <= -15000)
                WinHide("ahk_id " hwnd)
        }
    }
}


OpenAlacritty() {
    alacrittyWindow := LaunchAndFocusApp(
        "alacritty.exe",
        "ahk_exe alacritty.exe",
        false
    )

    ; Wait for Win/Enter release after launching so startup isn't delayed,
    ; then give Alacritty one clean focus check once its surface is ready.
    KeyWait("Enter")
    WaitForKeys("LWin", "RWin")

    if (alacrittyWindow && !WinActive("ahk_id " alacrittyWindow))
        SetTimer(() => ForceActivateWindow(alacrittyWindow), -180)
}

LaunchAndFocusApp(command, windowSelector, reuseExisting := false) {
    existingWindows := Map()

    for hwnd in WinGetList(windowSelector)
        existingWindows[hwnd] := true

    if (reuseExisting && existingWindows.Count > 0) {
        for hwnd in existingWindows {
            ; Do not assume an activation succeeded.  Some applications expose
            ; an auxiliary top-level window; if it cannot be foregrounded,
            ; re-running the application lets its own single-instance handler
            ; bring the real window forward.
            if FocusWindowAcrossDesktops(hwnd)
                return hwnd
        }
    }

    try {
        Run(command)
    } catch as error {
        MsgBox(
            "The application could not be opened:`n`n" error.Message,
            "Application shortcut"
        )
        return 0
    }

    newWindow := WaitForNewWindow(windowSelector, existingWindows, 8000)

    if newWindow {
        FocusWindowAcrossDesktops(newWindow, &desktopSwitchFailed)
        return desktopSwitchFailed ? 0 : newWindow
    }

    ; Some single-instance applications reuse an existing window.
    windows := WinGetList(windowSelector)

    if windows.Length {
        FocusWindowAcrossDesktops(windows[1], &desktopSwitchFailed)
        return desktopSwitchFailed ? 0 : windows[1]
    }

    return 0
}


WaitForNewWindow(windowSelector, existingWindows, timeoutMs) {
    timeoutAt := A_TickCount + timeoutMs

    while (A_TickCount < timeoutAt) {
        for hwnd in WinGetList(windowSelector) {
            if !existingWindows.Has(hwnd)
                return hwnd
        }

        Sleep(50)
    }

    return 0
}


FocusWindowAcrossDesktops(hwnd, &desktopSwitchFailed := false) {
    desktopSwitchFailed := false
    BeginDesktopTransition()
    try {
        switchRequested := false
        try {
            getWindowDesktopProc := GetVDAProc("GetWindowDesktopNumber")
            getCurrentProc := GetVDAProc("GetCurrentDesktopNumber")
            goToDesktopProc := GetVDAProc("GoToDesktopNumber")

            windowDesktop := DllCall(getWindowDesktopProc, "Ptr", hwnd, "Int")
            currentDesktop := DllCall(getCurrentProc, "Int")

            if (windowDesktop >= 0 && currentDesktop != windowDesktop) {
                switchRequested := true
                result := DllCall(goToDesktopProc, "Int", windowDesktop, "Int")
                if (result = -1)
                    throw Error("Windows could not switch to the desktop.")

                RequireDesktopIsActive(windowDesktop)
                Sleep(150)
            }
        } catch as error {
            if switchRequested {
                desktopSwitchFailed := true
                ShowDesktopError(error)
                return false
            }
        }

        return ForceActivateWindow(hwnd)
    } finally {
        EndDesktopTransition()
    }
}


ForceActivateWindow(hwnd) {
    if !DllCall("User32\IsWindow", "Ptr", hwnd, "Int")
        return false

    try {
        ; AHK v2 WinActivate automatically restores minimized windows and
        ; applies #WinActivateForce with built-in foreground retries.
        WinShow("ahk_id " hwnd)
        WinActivate("ahk_id " hwnd)
        DllCall("User32\SetForegroundWindow", "Ptr", hwnd)
        return WinWaitActive("ahk_id " hwnd, , 0.5) != 0
    } catch {
        return false
    }
}


; ============================================================
; VIRTUAL DESKTOP FOCUS MEMORY
; ============================================================

BeginDesktopTransition() {
    global DesktopTransitionDepth

    ; Only this short state update is critical; desktop waits remain interruptible.
    previousCritical := Critical("On")
    try {
        RememberActiveWindow()
        DesktopTransitionDepth += 1
    } finally {
        Critical(previousCritical)
    }
}


EndDesktopTransition() {
    global DesktopTransitionDepth
    DesktopTransitionDepth := Max(0, DesktopTransitionDepth - 1)
}


RememberActiveWindow(*) {
    global LastActiveWindowByDesktop, DesktopTransitionDepth
    static lastSampledHwnd := 0

    ; Prevent a partially completed sample from resuming after a desktop switch.
    previousCritical := Critical("On")
    try {
        if DesktopTransitionDepth
            return

        hwnd := WinGetID("A")
        if (hwnd = lastSampledHwnd)
            return

        if !IsUsableAppWindow(hwnd)
            return

        lastSampledHwnd := hwnd
        getCurrentProc := GetVDAProc("GetCurrentDesktopNumber")
        desktopNumber := DllCall(getCurrentProc, "Int")

        if (desktopNumber >= 0)
            LastActiveWindowByDesktop[desktopNumber] := hwnd
    } catch {
        ; No active app or desktop API available; keep the previous sample.
    } finally {
        Critical(previousCritical)
    }
}


IsUsableAppWindow(hwnd) {
    if !hwnd
        return false

    if !DllCall("User32\IsWindow", "Ptr", hwnd, "Int")
        return false

    if !DllCall("User32\IsWindowVisible", "Ptr", hwnd, "Int")
        return false

    try {
        windowClass := WinGetClass("ahk_id " hwnd)
    } catch {
        return false
    }

    static ignoredClasses := Map(
        "Progman", true,
        "WorkerW", true,
        "Shell_TrayWnd", true,
        "Shell_SecondaryTrayWnd", true,
        "MultitaskingViewFrame", true
    )

    return !ignoredClasses.Has(windowClass)
}


RestoreLastActiveWindow(desktopNumber) {
    global LastActiveWindowByDesktop

    Sleep(180)

    if LastActiveWindowByDesktop.Has(desktopNumber) {
        savedWindow := LastActiveWindowByDesktop[desktopNumber]

        if (
            IsUsableAppWindow(savedWindow)
            && IsWindowOnDesktop(savedWindow, desktopNumber)
        ) {
            if ForceActivateWindow(savedWindow)
                return
        }

        LastActiveWindowByDesktop.Delete(desktopNumber)
    }

    fallbackWindow := FindTopWindowOnDesktop(desktopNumber)

    if fallbackWindow {
        LastActiveWindowByDesktop[desktopNumber] := fallbackWindow
        ForceActivateWindow(fallbackWindow)
    }
}


FindTopWindowOnDesktop(desktopNumber) {
    for hwnd in WinGetList() {
        if (
            IsUsableAppWindow(hwnd)
            && IsWindowOnDesktop(hwnd, desktopNumber)
        ) {
            return hwnd
        }
    }

    return 0
}


IsWindowOnDesktop(hwnd, desktopNumber) {
    try {
        isOnDesktopProc := GetVDAProc("IsWindowOnDesktopNumber")

        return DllCall(
            isOnDesktopProc,
            "Ptr", hwnd,
            "Int", desktopNumber,
            "Int"
        ) = 1
    } catch {
        return false
    }
}


RequireDesktopIsActive(desktopNumber) {
    if !WaitUntilDesktopIsActive(desktopNumber)
        throw Error("Timed out waiting for desktop " (desktopNumber + 1) ".")
}


EnsureDesktopCount(targetDesktop, desktopCount) {
    if (desktopCount >= targetDesktop)
        return false

    Loop (targetDesktop - desktopCount) {
        Send("^#d")
        Sleep(350)
    }

    Sleep(200)
    return true
}


WaitUntilDesktopIsActive(desktopNumber, timeoutMs := 2500) {
    try {
        getCurrentProc := GetVDAProc("GetCurrentDesktopNumber")
    } catch {
        return false
    }

    timeoutAt := A_TickCount + timeoutMs

    while (A_TickCount < timeoutAt) {
        if (DllCall(getCurrentProc, "Int") = desktopNumber)
            return true

        Sleep(25)
    }

    return false
}


; ============================================================
; VIRTUAL DESKTOP SWITCHING
; ============================================================

SwitchToDesktop(targetDesktop) {
    BeginDesktopTransition()
    try {
        getCountProc := GetVDAProc("GetDesktopCount")
        goToDesktopProc := GetVDAProc("GoToDesktopNumber")
        desktopCount := DllCall(getCountProc, "Int")

        if (desktopCount < 1)
            throw Error("Could not read the virtual desktops.")

        WaitForKeys("LWin", "RWin")

        EnsureDesktopCount(targetDesktop, desktopCount)

        targetIndex := targetDesktop - 1

        result := DllCall(
            goToDesktopProc,
            "Int", targetIndex,
            "Int"
        )

        if (result = -1)
            throw Error("Windows could not switch to the desktop.")

        RequireDesktopIsActive(targetIndex)
        RestoreLastActiveWindow(targetIndex)
    } catch as error {
        ShowDesktopError(error)
    } finally {
        EndDesktopTransition()
    }
}


SwitchRelativeDesktop(direction) {
    BeginDesktopTransition()
    try {
        getCountProc := GetVDAProc("GetDesktopCount")
        getCurrentProc := GetVDAProc("GetCurrentDesktopNumber")
        goToDesktopProc := GetVDAProc("GoToDesktopNumber")

        desktopCount := DllCall(getCountProc, "Int")
        currentDesktop := DllCall(getCurrentProc, "Int")
        targetDesktop := currentDesktop + direction

        WaitForKeys("LWin", "RWin", "LControl", "RControl")

        if (targetDesktop < 0 || targetDesktop >= desktopCount)
            return

        result := DllCall(
            goToDesktopProc,
            "Int", targetDesktop,
            "Int"
        )

        if (result = -1)
            throw Error("Windows could not switch to the desktop.")

        RequireDesktopIsActive(targetDesktop)
        RestoreLastActiveWindow(targetDesktop)
    } catch as error {
        ShowDesktopError(error)
    } finally {
        EndDesktopTransition()
    }
}


; ============================================================
; MOVE WINDOW FUNCTION
; ============================================================

MoveActiveWindowToDesktop(targetDesktop, followWindow := false) {
    BeginDesktopTransition()
    try {
        activeWindow := WinGetID("A")

        getCountProc := GetVDAProc("GetDesktopCount")
        getCurrentProc := GetVDAProc("GetCurrentDesktopNumber")
        moveWindowProc := GetVDAProc("MoveWindowToDesktopNumber")
        goToDesktopProc := GetVDAProc("GoToDesktopNumber")

        desktopCount := DllCall(getCountProc, "Int")
        originalDesktop := DllCall(getCurrentProc, "Int")

        if (desktopCount < 1 || originalDesktop < 0)
            throw Error("Could not read the virtual desktops.")

        WaitForKeys("LWin", "RWin", "LShift", "RShift")
        createdDesktops := EnsureDesktopCount(targetDesktop, desktopCount)

        targetIndex := targetDesktop - 1

        result := DllCall(
            moveWindowProc,
            "Ptr", activeWindow,
            "Int", targetIndex,
            "Int"
        )

        if (result = -1)
            throw Error("Windows could not move this window.")

        global LastActiveWindowByDesktop
        LastActiveWindowByDesktop[targetIndex] := activeWindow

        if followWindow {
            DllCall(
                goToDesktopProc,
                "Int", targetIndex,
                "Int"
            )

            RequireDesktopIsActive(targetIndex)
            ForceActivateWindow(activeWindow)
        } else if createdDesktops {
            Sleep(150)

            DllCall(
                goToDesktopProc,
                "Int", originalDesktop,
                "Int"
            )

            RequireDesktopIsActive(originalDesktop)
            RestoreLastActiveWindow(originalDesktop)
        }

        ToolTip("Moved window to desktop " targetDesktop)
        SetTimer(HideDesktopToolTip, -1200)
    } catch as error {
        ShowDesktopError(error)
    } finally {
        EndDesktopTransition()
    }
}


; ============================================================
; VIRTUAL DESKTOP DLL
; ============================================================

GetVDAProc(functionName) {
    static dllHandle := 0
    static procedures := Map()

    if procedures.Has(functionName)
        return procedures[functionName]

    if !dllHandle {
        dllPath := A_ScriptDir "\VirtualDesktopAccessor.dll"

        if !FileExist(dllPath) {
            throw Error(
                "VirtualDesktopAccessor.dll was not found.`n`n"
                . "Place it in the same folder as this script."
            )
        }

        dllHandle := DllCall(
            "Kernel32\LoadLibraryW",
            "Str", dllPath,
            "Ptr"
        )

        if !dllHandle
            throw Error("VirtualDesktopAccessor.dll could not be loaded.")
    }

    procedure := DllCall(
        "Kernel32\GetProcAddress",
        "Ptr", dllHandle,
        "AStr", functionName,
        "Ptr"
    )

    if !procedure
        throw Error("The DLL does not support " functionName ".")

    procedures[functionName] := procedure
    return procedure
}


; ============================================================
; ZEN PRIVATE SEARCH
; ============================================================

GoogleSelectedTextInZenPrivate() {
    ; Do not copy while the Alt+Shift+G shortcut modifiers are still down.
    KeyWait("g")
    WaitForKeys("LAlt", "RAlt", "LShift", "RShift")

    savedClipboard := ClipboardAll()
    A_Clipboard := ""

    Send("^c")

    if !ClipWait(1) {
        A_Clipboard := savedClipboard
        ToolTip("Select some text first")
        SetTimer(HideDesktopToolTip, -1200)
        return
    }

    selectedText := Trim(A_Clipboard)
    A_Clipboard := savedClipboard

    if (selectedText = "") {
        ToolTip("Select some text first")
        SetTimer(HideDesktopToolTip, -1200)
        return
    }

    searchURL := "https://www.google.com/search?q=" UriEncode(selectedText)
    zenPath := FindZenBrowser()
    existingWindows := Map()

    for hwnd in WinGetList("ahk_exe zen.exe")
        existingWindows[hwnd] := true

    try {
        ; Passing the URL at launch avoids a focus race with Ctrl+L/SendText.
        Run(Chr(34) zenPath Chr(34) " -private-window " Chr(34) searchURL Chr(34))
    } catch as error {
        MsgBox(
            "Zen Browser could not be opened:`n`n" error.Message,
            "Zen private search"
        )
        return 0
    }

    newWindow := WaitForNewWindow(
        "ahk_exe zen.exe",
        existingWindows,
        8000
    )

    if !newWindow {
        MsgBox(
            "Zen opened, but its new private window could not be detected.",
            "Zen private search"
        )
        return
    }

    FocusWindowAcrossDesktops(newWindow, &desktopSwitchFailed)
    if !desktopSwitchFailed
        WinWaitActive("ahk_id " newWindow, , 3)
}


FindZenBrowser() {
    localAppData := EnvGet("LOCALAPPDATA")

    possiblePaths := [
        A_ProgramFiles "\Zen Browser\zen.exe",
        localAppData "\Programs\Zen Browser\zen.exe",
        localAppData "\Zen Browser\zen.exe"
    ]

    for browserPath in possiblePaths {
        if FileExist(browserPath)
            return browserPath
    }

    return "zen.exe"
}


UriEncode(text) {
    requiredSize := StrPut(text, "UTF-8")
    utf8Buffer := Buffer(requiredSize)
    StrPut(text, utf8Buffer, "UTF-8")
    encodedText := ""

    Loop (requiredSize - 1) {
        byte := NumGet(utf8Buffer, A_Index - 1, "UChar")

        if (
            (byte >= 0x41 && byte <= 0x5A)
            || (byte >= 0x61 && byte <= 0x7A)
            || (byte >= 0x30 && byte <= 0x39)
            || byte = 0x2D
            || byte = 0x2E
            || byte = 0x5F
            || byte = 0x7E
        ) {
            encodedText .= Chr(byte)
        } else {
            encodedText .= "%" Format("{:02X}", byte)
        }
    }

    return encodedText
}


; ============================================================
; HELPER FUNCTIONS
; ============================================================

CloseActiveWindow() {
    hwnd := WinExist("A")
    if !IsUsableAppWindow(hwnd)
        return

    ; Post WM_CLOSE directly. If UIPI blocks it against a higher-integrity
    ; (Administrator) window, PostMessageW returns 0 with ERROR_ACCESS_DENIED (5),
    ; in which case Alt+F4 goes through the input stream (allowed by UIAccess).
    if !DllCall("User32\PostMessageW", "Ptr", hwnd, "UInt", 0x0010, "Ptr", 0, "Ptr", 0, "Int") {
        if (A_LastError = 5)
            Send("!{F4}")
    }
}

ToggleMaximizeActiveWindow() {
    hwnd := WinExist("A")
    if !IsUsableAppWindow(hwnd)
        return

    try isMax := (WinGetMinMax("ahk_id " hwnd) = 1)
    catch
        return

    ; WM_SYSCOMMAND (0x0112): SC_RESTORE (0xF120) or SC_MAXIMIZE (0xF030).
    ; If UIPI blocks it against a higher-integrity (Administrator) window,
    ; fall back to Win+Down / Win+Up through the input stream (allowed by UIAccess).
    cmd := isMax ? 0xF120 : 0xF030
    if !DllCall("User32\PostMessageW", "Ptr", hwnd, "UInt", 0x0112, "Ptr", cmd, "Ptr", 0, "Int") {
        if (A_LastError = 5)
            Send(isMax ? "#{Down}" : "#{Up}")
    }
}

WaitForKeys(keys*) {
    for key in keys
        KeyWait(key)
}


HideDesktopToolTip(*) {
    ToolTip()
}


ShowDesktopError(error) {
    MsgBox(
        "Virtual desktop action failed:`n`n" error.Message,
        "Virtual desktop shortcut"
    )
}


; ============================================================
; SUMATRAPDF DOUBLE-SPREAD TOGGLE
; ============================================================

IsSumatraCanvasActive() {
    hwnd := WinActive("ahk_class SUMATRA_PDF_FRAME ahk_exe SumatraPDF.exe")
    if !hwnd
        return false

    try {
        focused := ControlGetFocus("A")
        if focused {
            cls := WinGetClass("ahk_id " focused)
            if (cls != "SUMATRA_PDF_CANVAS" && cls != "SUMATRA_PDF_FRAME")
                return false
        }
    } catch {
        return false
    }

    return true
}


ToggleSumatraDoubleSpread() {
    static WS_CAPTION := 0x00C00000
    static WS_SCROLLBARS := 0x00300000
    static inPresentationByHwnd := Map()

    hwnd := WinActive("ahk_class SUMATRA_PDF_FRAME ahk_exe SumatraPDF.exe")
    if !hwnd
        return

    try {
        canvas := ControlGetHwnd("SUMATRA_PDF_CANVAS1", "ahk_id " hwnd)
    } catch {
        return
    }

    fStyle := WinGetStyle("ahk_id " hwnd)
    cStyle := WinGetStyle("ahk_id " canvas)

    isFullscreenOrPres := (fStyle & WS_CAPTION) = 0
    hasScrollbars := (cStyle & WS_SCROLLBARS) != 0

    if (isFullscreenOrPres && (!hasScrollbars || inPresentationByHwnd.Get(hwnd, false))) {
        ; Currently in Presentation mode -> exit to Windowed, enter Fullscreen, center horizontally
        inPresentationByHwnd[hwnd] := false
        Send("^l")
        if !WaitForSumatraStyle(hwnd, WS_CAPTION, true, 700)
            return

        Send("f")
        WaitForSumatraStyle(hwnd, WS_CAPTION, false, 700)
        Sleep(30)
        CenterSumatraCanvas(canvas)
    } else {
        ; Currently in Fullscreen or Windowed -> enter Presentation mode for double spread
        inPresentationByHwnd[hwnd] := true
        Send("^l")
    }
}


WaitForSumatraStyle(hwnd, mask, expectSet, timeoutMs := 700) {
    deadline := A_TickCount + timeoutMs
    while (A_TickCount < deadline) {
        try {
            flagSet := (WinGetStyle("ahk_id " hwnd) & mask) != 0
            if (flagSet = expectSet)
                return true
        } catch {
            return false
        }
        Sleep(15)
    }
    return false
}


GetSumatraHScroll(cHwnd, &nMin, &nMax, &nPage, &nPos) {
    si := Buffer(28, 0)
    NumPut("UInt", 28, si, 0)
    NumPut("UInt", 0x17, si, 4) ; SIF_ALL
    ok := DllCall("User32\GetScrollInfo", "Ptr", cHwnd, "Int", 0, "Ptr", si, "Int")
    nMin := ok ? NumGet(si, 8, "Int") : 0
    nMax := ok ? NumGet(si, 12, "Int") : 0
    nPage := ok ? NumGet(si, 16, "UInt") : 0
    nPos := ok ? NumGet(si, 20, "Int") : 0
    return ok
}


CenterSumatraCanvas(cHwnd) {
    static WM_HSCROLL := 0x0114
    static WM_MOUSEHWHEEL := 0x020E
    static SB_LINELEFT := 0
    static SB_LINERIGHT := 1

    if !GetSumatraHScroll(cHwnd, &nMin, &nMax, &nPage, &cur)
        return

    if (nMax <= nMin || nPage = 0 || nPage >= (nMax - nMin + 1))
        return

    mid := nMin + ((nMax - nMin + 1 - nPage) // 2)
    Loop 40 {
        if !GetSumatraHScroll(cHwnd, &nMin, &nMax, &nPage, &cur)
            break
        diff := mid - cur
        if (Abs(diff) <= 16)
            break
        if (Abs(diff) >= 96) {
            delta := (diff > 0) ? 120 : -120
            DllCall("User32\SendMessageW", "Ptr", cHwnd, "UInt", WM_MOUSEHWHEEL, "Ptr", ((delta & 0xFFFF) << 16), "Ptr", 0)
        } else {
            cmd := (diff > 0) ? SB_LINERIGHT : SB_LINELEFT
            DllCall("User32\SendMessageW", "Ptr", cHwnd, "UInt", WM_HSCROLL, "Ptr", cmd, "Ptr", 0)
        }
    }
}


; ============================================================
; SUMATRAPDF MAGNIFYING LENS (CDisplayEx-style)
; Uses Windows Magnification API (GPU/DWM accelerated) with
; isolated Per-Monitor DPI v2 context so nothing else in this
; script is affected.
; ============================================================

class SumatraLens {
    ; --- USER CONFIGURATION ---
    static LensHotkey          := "CapsLock"       ; Ideal for 2-button mouse (or "x", "`", "Space", "F1", "XButton1")
    static LensMode            := "Hold"           ; "Hold" (release hides) or "Toggle" (press to open/close)
    static DefaultZoom         := 2.0              ; Starting magnification (2.0 = 200%)
    static MinZoom             := 1.25
    static MaxZoom             := 6.0
    static ZoomStep            := 0.25             ; Zoom change per scroll notch
    static LensWidth           := 520              ; Width at 100% DPI (auto-scales on HiDPI displays)
    static LensHeight          := 340              ; Height at 100% DPI (auto-scales on HiDPI displays)
    static MinLensWidth        := 180
    static MaxLensWidth        := 1400
    static MinLensHeight       := 120
    static MaxLensHeight       := 1000
    static SizeStep            := 40               ; Width change per scroll notch (height scales proportionally)
    static BorderThickness     := 0                ; 0 = completely borderless, 1-3 = subtle outline
    static BorderColor         := 0x202020         ; RGB hex color used only when BorderThickness > 0
    static ShowMagnifiedCursor := false            ; false = avoids giant/double cursor over speech bubbles
    static ZoomWheelMod        := ""               ; Plain Wheel zooms lens (set "+" or "^" if plain Wheel should scroll pages)
    static SizeWheelMod        := "+"              ; Shift+Wheel resizes lens
    static PageScrollWheelMod  := "!"              ; Alt+Wheel scrolls SumatraPDF while lens stays open
    static TargetExe           := "SumatraPDF.exe"
    static UpdateIntervalMs    := 8                ; ~120 Hz tracking check (0% CPU when mouse is still)

    ; --- WIN32 CONSTANTS ---
    static WS_CHILD                 := 0x40000000
    static WS_VISIBLE               := 0x10000000
    static MS_SHOWMAGNIFIEDCURSOR   := 0x0001
    static LWA_ALPHA                := 0x00000002
    static MW_FILTERMODE_EXCLUDE    := 0
    static HWND_TOPMOST             := -1
    static SW_HIDE                  := 0
    static SW_SHOWNA                := 8
    static SWP_NOSIZE               := 0x0001
    static SWP_NOZORDER             := 0x0004
    static SWP_NOACTIVATE           := 0x0010
    static MONITOR_DEFAULTTONEAREST := 2
    static MDT_EFFECTIVE_DPI        := 0

    ; --- RUNTIME STATE ---
    static hMagDll        := 0
    static magInitialized := false
    static lensGui        := ""
    static hwndHost       := 0
    static hwndMag        := 0
    static lensActive     := false
    static currentZoom    := 2.0
    static baseW          := 520
    static baseH          := 340
    static aspectRatio    := 340 / 520
    static baseKey        := ""
    static updateTimer    := ""

    static ptBuf          := 0
    static srcRectBuf     := 0
    static transformBuf   := 0
    static dpiXBuf        := 0
    static dpiYBuf        := 0

    static lastMX         := -999999
    static lastMY         := -999999
    static lastZoom       := 0.0
    static lastScaledW    := 0
    static lastScaledH    := 0
    static lastBorder     := -1
    static lastDpi        := 0

    static Init() {
        this.currentZoom  := this.DefaultZoom
        this.baseW        := this.LensWidth
        this.baseH        := this.LensHeight
        this.aspectRatio  := this.LensHeight / this.LensWidth
        this.baseKey      := RegExReplace(this.LensHotkey, "^[~*$+^!<>#]+")
        this.updateTimer  := ObjBindMethod(this, "UpdateLens")

        this.ptBuf        := Buffer(8, 0)
        this.srcRectBuf   := Buffer(16, 0)
        this.transformBuf := Buffer(36, 0)
        this.dpiXBuf      := Buffer(4, 0)
        this.dpiYBuf      := Buffer(4, 0)

        prevDpiCtx := this.EnterPMv2()
        try {
            this.hMagDll := DllCall("kernel32\LoadLibraryW", "Str", "Magnification.dll", "Ptr")
            if (!this.hMagDll) {
                throw Error("Failed to load Magnification.dll.")
            }

            if (!DllCall("Magnification\MagInitialize", "Int")) {
                throw Error("MagInitialize() failed. Windows WDDM graphics support is required.")
            }
            this.magInitialized := true

            ; WS_EX_NOACTIVATE (0x08000000) | WS_EX_LAYERED (0x00080000) | WS_EX_TRANSPARENT (0x00000020)
            this.lensGui := Gui("-Caption +ToolWindow +AlwaysOnTop -DPIScale +E0x08080020", "SumatraLensHost")
            this.lensGui.BackColor := Format("{:06X}", this.BorderColor)
            this.hwndHost := this.lensGui.Hwnd

            if (!DllCall("user32\SetLayeredWindowAttributes", "Ptr", this.hwndHost, "UInt", 0, "UChar", 255, "UInt", this.LWA_ALPHA, "Int")) {
                throw Error("SetLayeredWindowAttributes() failed.")
            }

            magStyle := this.WS_CHILD | this.WS_VISIBLE | (this.ShowMagnifiedCursor ? this.MS_SHOWMAGNIFIEDCURSOR : 0)
            hInst := DllCall("kernel32\GetModuleHandleW", "Ptr", 0, "Ptr")
            this.hwndMag := DllCall("user32\CreateWindowExW"
                , "UInt", 0
                , "Str", "Magnifier"
                , "Str", "SumatraLensMag"
                , "UInt", magStyle
                , "Int", 0, "Int", 0, "Int", this.LensWidth, "Int", this.LensHeight
                , "Ptr", this.hwndHost
                , "Ptr", 0
                , "Ptr", hInst
                , "Ptr", 0
                , "Ptr")

            if (!this.hwndMag) {
                throw Error("Failed to create the Magnifier child control.")
            }

            ; Explicitly exclude host window (including optional border) to prevent hall-of-mirrors
            hostExcludeBuf := Buffer(A_PtrSize, 0)
            NumPut("Ptr", this.hwndHost, hostExcludeBuf, 0)
            DllCall("Magnification\MagSetWindowFilterList"
                , "Ptr", this.hwndMag
                , "UInt", this.MW_FILTERMODE_EXCLUDE
                , "Int", 1
                , "Ptr", hostExcludeBuf
                , "Int")
        } catch as err {
            this.Cleanup()
            MsgBox("SumatraPDF Magnifier disabled:`n`n" err.Message, "Combined_shortcuts.ahk", "Icon!")
            return false
        } finally {
            this.RestoreDpiContext(prevDpiCtx)
        }

        OnExit((*) => this.Cleanup())

        ; Trigger hotkey: active ONLY while SumatraPDF is focused
        HotIfWinActive("ahk_exe " this.TargetExe)
        Hotkey(this.LensHotkey, (*) => this.OnTriggerDown())
        HotIf()

        ; Release handler for Hold mode (fires even if focus briefly leaves SumatraPDF)
        if (StrLower(this.LensMode) = "hold") {
            HotIf((*) => this.lensActive)
            Hotkey("*" this.baseKey " up", (*) => this.OnTriggerUp())
            HotIf()
        }

        ; Active-lens wheel & Escape controls
        HotIf((*) => this.lensActive)
        Hotkey(this.ZoomWheelMod "WheelUp",   (*) => this.AdjustZoom(this.ZoomStep))
        Hotkey(this.ZoomWheelMod "WheelDown", (*) => this.AdjustZoom(-this.ZoomStep))
        Hotkey(this.SizeWheelMod "WheelUp",   (*) => this.AdjustSize(this.SizeStep))
        Hotkey(this.SizeWheelMod "WheelDown", (*) => this.AdjustSize(-this.SizeStep))
        if (StrLower(this.LensMode) = "toggle") {
            Hotkey("Escape", (*) => this.HideLens())
        }
        if (this.ZoomWheelMod = "" && this.PageScrollWheelMod != "") {
            Hotkey(this.PageScrollWheelMod "WheelUp",   (*) => Send("{WheelUp}"))
            Hotkey(this.PageScrollWheelMod "WheelDown", (*) => Send("{WheelDown}"))
        }
        HotIf()
        return true
    }

    static OnTriggerDown() {
        if (StrLower(this.LensMode) = "hold") {
            if (!this.lensActive) {
                this.ShowLens()
            }
        } else {
            if (this.lensActive) {
                this.HideLens()
            } else {
                this.ShowLens()
            }
        }
    }

    static OnTriggerUp() {
        if (StrLower(this.LensMode) = "hold" && this.lensActive) {
            this.HideLens()
        }
    }

    static AdjustZoom(delta) {
        newZoom := Max(this.MinZoom, Min(this.MaxZoom, Round((this.currentZoom + delta) * 100) / 100))
        if (newZoom != this.currentZoom) {
            this.currentZoom := newZoom
            this.UpdateLens(false)
        }
    }

    static AdjustSize(widthDelta) {
        newW := Max(this.MinLensWidth, Min(this.MaxLensWidth, Round(this.baseW + widthDelta)))
        newH := Max(this.MinLensHeight, Min(this.MaxLensHeight, Round(newW * this.aspectRatio)))
        if (newW != this.baseW || newH != this.baseH) {
            this.baseW := newW
            this.baseH := newH
            this.UpdateLens(false)
        }
    }

    static ShowLens() {
        if (!WinActive("ahk_exe " this.TargetExe)) {
            return
        }

        this.lensActive  := true
        this.lastMX      := -999999
        this.lastMY      := -999999
        this.lastZoom    := 0.0
        this.lastScaledW := 0
        this.lastScaledH := 0
        this.lastBorder  := -1
        this.lastDpi     := 0

        ; Populate the first frame BEFORE revealing to prevent stale flash
        this.UpdateLens(true)
        DllCall("user32\ShowWindow", "Ptr", this.hwndHost, "Int", this.SW_SHOWNA)
        SetTimer(this.updateTimer, this.UpdateIntervalMs)
    }

    static HideLens() {
        if (!this.lensActive) {
            return
        }
        this.lensActive := false
        SetTimer(this.updateTimer, 0)
        if (this.hwndHost) {
            DllCall("user32\ShowWindow", "Ptr", this.hwndHost, "Int", this.SW_HIDE)
        }
    }

    static UpdateLens(forceTopmost := false) {
        if (!this.lensActive) {
            SetTimer(this.updateTimer, 0)
            return
        }

        if (!WinActive("ahk_exe " this.TargetExe)) {
            this.HideLens()
            return
        }

        if (StrLower(this.LensMode) = "hold" && !GetKeyState(this.baseKey, "P")) {
            this.HideLens()
            return
        }

        prevDpiCtx := this.EnterPMv2()
        try {
            if (!DllCall("user32\GetCursorPos", "Ptr", this.ptBuf, "Int")) {
                return
            }
            mx := NumGet(this.ptBuf, 0, "Int")
            my := NumGet(this.ptBuf, 4, "Int")

            dpi := this.GetMonitorDpiAtPoint(this.ptBuf)
            dpiScale := dpi / 96.0
            scaledW := Round(this.baseW * dpiScale)
            scaledH := Round(this.baseH * dpiScale)
            scaledBorder := (this.BorderThickness > 0) ? Max(1, Round(this.BorderThickness * dpiScale)) : 0

            if (!forceTopmost
                && mx = this.lastMX && my = this.lastMY
                && this.currentZoom = this.lastZoom
                && scaledW = this.lastScaledW && scaledH = this.lastScaledH
                && scaledBorder = this.lastBorder
                && dpi = this.lastDpi) {
                return
            }

            innerW := Max(2, scaledW - scaledBorder * 2)
            innerH := Max(2, scaledH - scaledBorder * 2)
            sizeChanged := (scaledW != this.lastScaledW || scaledH != this.lastScaledH || scaledBorder != this.lastBorder)
            zoomChanged := (this.currentZoom != this.lastZoom)

            lensX := Round(mx - scaledW / 2)
            lensY := Round(my - scaledH / 2)

            if (forceTopmost || sizeChanged) {
                DllCall("user32\SetWindowPos"
                    , "Ptr", this.hwndHost
                    , "Ptr", this.HWND_TOPMOST
                    , "Int", lensX, "Int", lensY
                    , "Int", scaledW, "Int", scaledH
                    , "UInt", this.SWP_NOACTIVATE)
            } else {
                DllCall("user32\SetWindowPos"
                    , "Ptr", this.hwndHost
                    , "Ptr", 0
                    , "Int", lensX, "Int", lensY
                    , "Int", 0, "Int", 0
                    , "UInt", this.SWP_NOACTIVATE | this.SWP_NOZORDER | this.SWP_NOSIZE)
            }

            if (sizeChanged) {
                DllCall("user32\SetWindowPos"
                    , "Ptr", this.hwndMag
                    , "Ptr", 0
                    , "Int", scaledBorder, "Int", scaledBorder
                    , "Int", innerW, "Int", innerH
                    , "UInt", this.SWP_NOACTIVATE | this.SWP_NOZORDER)
            }

            if (zoomChanged) {
                this.SetMagTransform(this.currentZoom)
            }

            srcW := Max(1, Round(innerW / this.currentZoom))
            srcH := Max(1, Round(innerH / this.currentZoom))
            srcLeft := Round(mx - srcW / 2)
            srcTop  := Round(my - srcH / 2)
            this.SetMagSource(srcLeft, srcTop, srcLeft + srcW, srcTop + srcH)

            this.lastMX      := mx
            this.lastMY      := my
            this.lastZoom    := this.currentZoom
            this.lastScaledW := scaledW
            this.lastScaledH := scaledH
            this.lastBorder  := scaledBorder
            this.lastDpi     := dpi
        } finally {
            this.RestoreDpiContext(prevDpiCtx)
        }
    }

    static SetMagTransform(zoom) {
        NumPut("Float", zoom, this.transformBuf, 0)
        NumPut("Float", 0.0,  this.transformBuf, 4)
        NumPut("Float", 0.0,  this.transformBuf, 8)
        NumPut("Float", 0.0,  this.transformBuf, 12)
        NumPut("Float", zoom, this.transformBuf, 16)
        NumPut("Float", 0.0,  this.transformBuf, 20)
        NumPut("Float", 0.0,  this.transformBuf, 24)
        NumPut("Float", 0.0,  this.transformBuf, 28)
        NumPut("Float", 1.0,  this.transformBuf, 32)
        return DllCall("Magnification\MagSetWindowTransform", "Ptr", this.hwndMag, "Ptr", this.transformBuf, "Int")
    }

    static SetMagSource(left, top, right, bottom) {
        if (A_PtrSize = 8) {
            NumPut("Int", left,   this.srcRectBuf, 0)
            NumPut("Int", top,    this.srcRectBuf, 4)
            NumPut("Int", right,  this.srcRectBuf, 8)
            NumPut("Int", bottom, this.srcRectBuf, 12)
            return DllCall("Magnification\MagSetWindowSource", "Ptr", this.hwndMag, "Ptr", this.srcRectBuf, "Int")
        }
        return DllCall("Magnification\MagSetWindowSource"
            , "Ptr", this.hwndMag
            , "Int", left, "Int", top, "Int", right, "Int", bottom
            , "Int")
    }

    static GetMonitorDpiAtPoint(pointBuffer) {
        packedPt := NumGet(pointBuffer, 0, "Int64")
        hMon := DllCall("user32\MonitorFromPoint", "Int64", packedPt, "UInt", this.MONITOR_DEFAULTTONEAREST, "Ptr")
        if (hMon) {
            hr := DllCall("Shcore\GetDpiForMonitor", "Ptr", hMon, "Int", this.MDT_EFFECTIVE_DPI, "Ptr", this.dpiXBuf, "Ptr", this.dpiYBuf, "Int")
            if (hr = 0) {
                return NumGet(this.dpiXBuf, 0, "UInt")
            }
        }
        return A_ScreenDPI
    }

    static EnterPMv2() {
        try {
            return DllCall("user32\SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")
        }
        return 0
    }

    static RestoreDpiContext(prevCtx) {
        if (prevCtx) {
            try {
                DllCall("user32\SetThreadDpiAwarenessContext", "Ptr", prevCtx, "Ptr")
            }
        }
    }

    static Cleanup() {
        if (this.updateTimer) {
            SetTimer(this.updateTimer, 0)
        }
        this.lensActive := false
        if (this.hwndMag) {
            DllCall("user32\DestroyWindow", "Ptr", this.hwndMag)
            this.hwndMag := 0
        }
        if (IsObject(this.lensGui)) {
            try this.lensGui.Destroy()
            this.lensGui := ""
            this.hwndHost := 0
        }
        if (this.magInitialized) {
            DllCall("Magnification\MagUninitialize", "Int")
            this.magInitialized := false
        }
        if (this.hMagDll) {
            DllCall("kernel32\FreeLibrary", "Ptr", this.hMagDll)
            this.hMagDll := 0
        }
    }
}
