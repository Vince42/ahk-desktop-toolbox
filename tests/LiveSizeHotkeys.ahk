#Requires AutoHotkey v2.0
#Warn VarUnset, StdOut
#Warn Unreachable, StdOut
#NoTrayIcon
; This driver registers no application hotkeys. Injected chords are handled
; exclusively by the already-running production main, not this process.
global AHK_WINDOW_ACTION_WORKER := true
#Include ..\lib\App.ahk
#Include ..\lib\modules\WindowManager.ahk

global report := {Passed: false, Checks: [], Captures: [], States: [], Events: [], Expiries: [], ModeToggleCount: 0,
    ModeRestored: false, CleanupVerified: false, Error: '', InputInterrupted: false}
global fixture := 0, fixtureHwnd := 0, inputChanged := false, cursorX := 0, cursorY := 0
global output := '', productionPid := 0, inputGuard := 0, activated := false, lastOverlay := 0
assert(condition, message) {
    global report
    if !condition
        throw Error(message)
    report.Checks.Push(message)
    FileAppend('PASS ' message '`n', '*', 'UTF-8')
}
physicalKey(*) {
    global inputChanged
    inputChanged := true
}
cancelClose(*) {
    physicalKey()
    return true
}
foreground() {
    hwnd := DllCall('GetForegroundWindow', 'Ptr')
    return hwnd ? DllCall('GetAncestor', 'Ptr', hwnd, 'UInt', 2, 'Ptr') : 0
}
guard() {
    global fixtureHwnd, inputChanged, cursorX, cursorY, report
    MouseGetPos(&x, &y)
    if inputChanged || foreground() != fixtureHwnd || x != cursorX || y != cursorY
        || GetKeyState('LButton', 'P') || GetKeyState('RButton', 'P') || GetKeyState('MButton', 'P') {
        report.InputInterrupted := true
        report.InterruptionReason := inputChanged ? 'Physical key input' : foreground() != fixtureHwnd
            ? 'Foreground changed' : (x != cursorX || y != cursorY) ? 'Mouse moved' : 'Mouse button pressed'
        throw Error('User input or foreground changed; live-input automation stopped without reactivating a window.')
    }
}
pause(ms) {
    stopAt := A_TickCount + ms
    while A_TickCount < stopAt {
        guard()
        Sleep(20)
    }
    guard()
}
chord(key, control := true) {
    global report, lastOverlay
    guard()
    previous := overlayWindow(), sentAt := A_TickCount
    SendLevel(1)
    SendEvent('{Blind}{LWin down}' (control ? '{LCtrl down}' : '')
        . '{' key ' down}{' key ' up}{vkE8}' (control ? '{LCtrl up}' : '') '{LWin up}')
    if key = 'NumpadDiv' && control
        report.ModeToggleCount++
    ; Geometry can change before the live main finishes drawing its panel.
    ; Wait for that operation's newly published window, not a previous panel.
    stopAt := A_TickCount + 2500
    loop {
        guard()
        hwnd := overlayWindow()
        if hwnd && hwnd != previous
            break
        if A_TickCount >= stopAt
            throw Error('No new production overlay appeared for ' (control ? 'Win+Ctrl+' : 'Win+') key '.')
        pause(20)
    }
    lastOverlay := hwnd
    report.Events.Push({Key:key,Control:control,PreviousOverlay:previous,OverlayHwnd:hwnd,
        SentAtTick:sentAt,PublishedAtTick:A_TickCount,PublishedAfterMs:A_TickCount-sentAt})
    ; Let the desktop compositor present the newly published layered window.
    pause(80)
}
overlayWindow() {
    global productionPid
    for hwnd in WinGetList('ahk_pid ' productionPid)
        if DllCall('IsWindowVisible', 'Ptr', hwnd) && WinGetClass(hwnd) = 'AutoHotkeyGUI'
            && (WinGetExStyle(hwnd) & 0x08080020) = 0x08080020
            return hwnd
    return 0
}
captureOverlay(name) {
    global output, report, lastOverlay
    guard()
    hwnd := overlayWindow()
    assert(hwnd && hwnd = lastOverlay, 'The production main published the new overlay ' name)
    WinGetPos(&x, &y, &w, &h, hwnd)
    bitmap := CreateDIBSection(w, h), dc := CreateCompatibleDC(), old := SelectObject(dc, bitmap)
    screen := GetDC(), image := 0
    path := output '\' name '.png'
    try {
        if !DllCall('gdi32\BitBlt', 'Ptr', dc, 'Int', 0, 'Int', 0, 'Int', w, 'Int', h,
            'Ptr', screen, 'Int', x, 'Int', y, 'UInt', 0x40CC0020)
            throw OSError()
        image := Gdip_CreateBitmapFromHBITMAP(bitmap)
        if Gdip_SaveBitmapToFile(image, path)
            throw Error('Could not save the owned overlay crop.')
        guard()
        report.Captures.Push({Name: name, Path: path, OverlayHwnd: hwnd, X:x, Y:y, Width:w, Height:h})
    } finally {
        if image
            Gdip_DisposeImage(image)
        ReleaseDC(screen), SelectObject(dc, old), DeleteDC(dc), DeleteObject(bitmap)
    }
}
bounds() {
    global fixtureHwnd
    WinGetPos(&x, &y, &w, &h, fixtureHwnd)
    return {X:x,Y:y,Width:w,Height:h}
}
sameBounds(a, b) => a.X = b.X && a.Y = b.Y && a.Width = b.Width && a.Height = b.Height
matches(actual, expected) => Abs(actual.Width - expected.w) <= 2 && Abs(actual.Height - expected.h) <= 2
waitForExpiry(name) {
    global report, fixtureHwnd
    timeout := Integer(App.setting.cycle_dim_timeout)
    assert(timeout > 0 && timeout <= 5000, 'The configured overlay duration fits the announced test window')
    event := report.Events[-1]
    while overlayWindow() {
        guard()
        if A_TickCount > event.PublishedAtTick + timeout + 500
            throw Error('The production overlay did not expire on time: ' name)
        pause(20)
    }
    expiredAt := A_TickCount
    assert(expiredAt >= event.SentAtTick + timeout - 50,
        'The overlay remains visible for its configured duration: ' name)
    report.Expiries.Push({Name:name,ConfiguredMs:timeout,
        SinceInputMs:expiredAt-event.SentAtTick,SincePublicationObservedMs:expiredAt-event.PublishedAtTick})
    assert(foreground() = fixtureHwnd, 'The target still has focus when the overlay expires: ' name)
    pause(200)
    assert(!overlayWindow(), 'No production overlay markings remain after expiry: ' name)
}
json(value) {
    if IsObject(value) {
        result := ''
        if value is Array {
            for item in value
                result .= (result = '' ? '' : ',') json(item)
            return '[' result ']'
        }
        for key, item in value.OwnProps()
            result .= (result = '' ? '' : ',') json(key) ':' json(item)
        return '{' result '}'
    }
    if Type(value) = 'Integer' || Type(value) = 'Float'
        return value ''
    value := StrReplace(value, '\', '\\')
    value := StrReplace(value, '"', '\"')
    value := StrReplace(StrReplace(StrReplace(value, '`r', '\r'), '`n', '\n'), '`t', '\t')
    return '"' value '"'
}

try {
    output := A_Args[1], productionPid := Integer(A_Args[2])
    expectedForeground := Integer(A_Args[3]), returnWindow := Integer(A_Args[4])
    orientationOnly := A_Args.Length >= 5 && A_Args[5] = 'orientation'
    report.Scope := orientationOnly ? 'Orientation overlay and automatic expiry only' : 'Both preset families and orientation'
    report.MainProcess := productionPid, report.DriverProcess := DllCall('GetCurrentProcessId')
    assert(!A_IsAdmin, 'The driver and fixture use normal user rights')
    for key in ['LWin', 'RWin', 'Ctrl', 'Alt', 'Shift']
        if GetKeyState(key, 'P')
            throw Error('A physical modifier is held; no test input has started.')
    InstallKeybdHook(), InstallMouseHook()
    CoordMode('Mouse', 'Screen')
    SetKeyDelay(15, 15), SetWinDelay(-1), DetectHiddenWindows(true)
    MouseGetPos(&cursorX, &cursorY)
    inputGuard := InputHook('L0 V I2')
    inputGuard.KeyOpt('{All}', 'N')
    inputGuard.OnKeyDown := physicalKey
    inputGuard.Start()
    if foreground() != expectedForeground || inputChanged
        throw Error('Foreground changed before the announced fixture activation.')
    MonitorGetWorkArea(, &left, &top, &right, &bottom)
    fixture := Gui('-DPIScale', 'AutoHotkey size-mode input test')
    fixture.AddText('w320 h100', 'Our live AutoHotkey script is handling the numpad shortcuts.`nPlease leave keyboard and mouse idle.')
    fixture.OnEvent('Close', cancelClose)
    fixture.Show('NA x' (left + 120) ' y' (top + 120) ' w420 h280')
    fixture.Show('NA')
    fixtureHwnd := fixture.Hwnd
    if foreground() != expectedForeground || inputChanged
        throw Error('User focus changed before activation; no keys were sent.')
    WinActivate(fixtureHwnd)
    if !WinWaitActive(fixtureHwnd, , 2)
        throw Error('The announced test window could not gain focus; no keys were sent.')
    activated := true
    guard()
    report.FixtureHwnd := fixtureHwnd
    area := WindowManager.windowWorkArea(fixtureHwnd)
    if !orientationOnly {
    config := WindowSizePresets.configuration()
    pixels := WindowManager.sortedDimensions(area, config.window_sizes)
    fractions := WindowManager.sortedDimensions(area, config.screen_fractions)
    assert(pixels.Length >= 2 && fractions.Length >= 2, 'Both existing preset lists support a forward and backward step')
    startW := Max(120, Min(pixels[1].w, fractions[1].w) // 2)
    startH := Max(100, Min(pixels[1].h, fractions[1].h) // 2)
    assert(startW < pixels[1].w && startW < fractions[1].w
        && startH < pixels[1].h && startH < fractions[1].h, 'The fixture starts below both preset lists')
    for phase in [1, 2] {
        guard()
        WinMove(left + 120, top + 120, startW, startH, fixtureHwnd)
        before := bounds()
        chord('NumpadDiv')
        assert(sameBounds(before, bounds()), 'Win+Ctrl+NumpadDiv switches mode without moving or resizing (phase ' phase ')')
        captureOverlay('mode-' phase)
        chord('NumpadAdd')
        first := bounds()
        chord('NumpadAdd')
        second := bounds()
        pixelMode := matches(first, pixels[1]) && matches(second, pixels[2])
        screenMode := matches(first, fractions[1]) && matches(second, fractions[2])
        assert(pixelMode || screenMode, 'Win+Ctrl+NumpadPlus advances through a real configured list (phase ' phase ')')
        captureOverlay('larger-' phase)
        chord('NumpadSub')
        smaller := bounds()
        assert(first.Width = smaller.Width && first.Height = smaller.Height,
            'Win+Ctrl+NumpadMinus returns to the preceding preset (phase ' phase ')')
        captureOverlay('smaller-' phase)
        report.States.Push({Phase:phase,PixelMode:pixelMode,ScreenMode:screenMode,First:first,Second:second,AfterMinus:smaller})
    }
    assert((report.States[1].PixelMode && report.States[2].ScreenMode)
        || (report.States[1].ScreenMode && report.States[2].PixelMode), 'The two mode toggles exercise both preset families and restore the original mode')
    report.ModeRestored := report.ModeToggleCount = 2
    }
    guard()
    WinMove(left + 150, top + 150, 800, 500, fixtureHwnd)
    repeatCount := orientationOnly ? 2 : 1
    loop repeatCount {
    WindowManager.winGetPosEx(&before, fixtureHwnd)
    scale := Min(1, (area.right-area.left)/before.visible.h, (area.bottom-area.top)/before.visible.w)
    chord('NumpadDiv', false)
    WindowManager.winGetPosEx(&after, fixtureHwnd)
    assert(Abs(after.visible.w - Round(before.visible.h * scale)) <= 2
        && Abs(after.visible.h - Round(before.visible.w * scale)) <= 2,
        'Win+NumpadDiv swaps the actual visible frame dimensions in the running main')
    report.States.Push({Operation:'Orientation',Iteration:A_Index,Before:before.visible,After:after.visible,
        ExpectedOverlayText:'⇄ ' WindowSizePresets.pixelLabel(after.actual.w, after.actual.h)})
    captureOverlay('orientation-' A_Index)
    if orientationOnly
        waitForExpiry('orientation-' A_Index)
    }
    timeout := Integer(App.setting.cycle_dim_timeout)
    report.OverlayTimeoutMs := timeout
    if !orientationOnly && timeout <= 4000 {
        expiryStarted := A_TickCount
        pause(timeout + 150)
        assert(!overlayWindow(), 'The final production overlay expires without leaving markings')
        report.ExpiryWaitMs := A_TickCount-expiryStarted
    }
    assert(!GetKeyState('LWin') && !GetKeyState('RWin') && !GetKeyState('Ctrl'),
        'All injected Windows and Control modifiers finish released')
    report.Passed := true
    ; The return to this exact window was announced before activation. Do
    ; not return after any user-driven focus or input change.
    pause(1000)
    if returnWindow && WinExist(returnWindow) && !inputChanged && foreground() = fixtureHwnd {
        inputGuard.Stop()
        WinActivate(returnWindow)
        report.ReturnedToAnnouncedWindow := !!WinWaitActive(returnWindow, , 2)
    }
} catch Error as err {
    report.Passed := false
    report.Error := err.Message ' at ' err.File ':' err.Line
} finally {
    ; Restore a partially completed test's runtime mode only while the owned
    ; fixture still has focus and the user has not interrupted the run.
    if Mod(report.ModeToggleCount, 2) && activated && !report.InputInterrupted {
        try {
            guard()
            chord('NumpadDiv')
            report.ModeRestored := !Mod(report.ModeToggleCount, 2)
        } catch Error as restoreError {
            report.RestoreError := restoreError.Message
        }
    }
    if inputGuard
        inputGuard.Stop()
    SendLevel(1)
    for key in ['LWin', 'RWin', 'LCtrl', 'RCtrl']
        if !GetKeyState(key, 'P') && GetKeyState(key)
            SendEvent('{Blind}{vkE8}{' key ' up}')
    if fixture
        fixture.Destroy()
    report.CleanupVerified := !fixtureHwnd || !DllCall('IsWindow', 'Ptr', fixtureHwnd)
    report.ModeRestored := report.ModeToggleCount = 0 || report.ModeRestored
    if output != ''
        FileAppend(json(report), output '\verification.json', 'UTF-8-RAW')
}
ExitApp(report.Passed ? 0 : 1)
