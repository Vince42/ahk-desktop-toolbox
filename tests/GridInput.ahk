#Requires AutoHotkey v2.0
#Warn VarUnset, StdOut
#Warn Unreachable, StdOut
#NoTrayIcon
global AHK_WINDOW_ACTION_WORKER := true
#Include ..\lib\App.ahk
#Include ..\lib\modules\WindowManager.ahk

assert(condition, message) {
    if !condition
        throw Error(message)
    FileAppend('PASS ' message '`n', '*', 'UTF-8')
}
global physicalInput := false, fixtureHwnd := 0
physicalKey(*) {
    global physicalInput
    physicalInput := true
    GridSelector.cancel()
}
guard() {
    global physicalInput, fixtureHwnd
    if physicalInput || !WinActive(fixtureHwnd)
        throw Error('Foreground or physical input changed; grid input testing stopped without reactivating a window.')
}
emit(keys) {
    guard()
    SendLevel(1)
    SendEvent('{Blind}' keys)
    Sleep(60)
    guard()
}
releaseModifiers() {
    emit('{vkE8}{LWin up}{RWin up}{LCtrl up}{RCtrl up}')
}
typeDigit(digit) {
    sc := Map(0, 0x052, 1, 0x04F, 2, 0x050, 3, 0x051, 4, 0x04B,
        5, 0x04C, 6, 0x04D, 7, 0x047, 8, 0x048, 9, 0x049)[digit]
    emit(Format('{{sc{:03X} down}}{{sc{:03X} up}}', sc, sc))
}
simulatedModifiers(this, action) {
    ; Only the physical-state source is substituted. Native hotkeys, scan
    ; codes, observers, timers, overlay and window operations remain real.
    return (GetKeyState('LWin') || GetKeyState('RWin'))
        && !!GetKeyState('Ctrl') = (action = 'fit') && !GetKeyState('Alt') && !GetKeyState('Shift')
}
try {
    root := A_Args[1]
    SetWorkingDir(root)
    SetWinDelay(-1)
    SetKeyDelay(15, 15)
    InstallKeybdHook()
    for key in ['LWin', 'RWin', 'Ctrl', 'Alt', 'Shift']
        if GetKeyState(key, 'P')
            throw Error('A physical modifier is held; grid test has not started.')
    IniWrite('3x3', 'settings.ini', 'setting', 'slice_matrix')
    IniWrite('1500', 'settings.ini', 'setting', 'slice_show_timeout')
    originalModifiers := GridSelector.GetOwnPropDesc('validModifiers')
    savedNumLock := GetKeyState('NumLock', 'T')
    originalForeground := WinActive('A')
    manualFocus := A_Args.Length > 1 && A_Args[2] = '--manual-focus'
    inputGuard := InputHook('L0 V I2')
    inputGuard.KeyOpt('{All}', 'N')
    inputGuard.OnKeyDown := physicalKey
    if !manualFocus
        inputGuard.Start()
    window := Gui('-DPIScale' (manualFocus ? ' +AlwaysOnTop' : ''), 'AutoHotkey grid input test')
    window.AddText('w500 h100', manualFocus
        ? 'Click this window to start the numpad test, then leave the keyboard and mouse idle for about twenty seconds.'
        : 'Synthetic numpad input is being verified in this owned window.')
    window.OnEvent('Close', (*) => window.Destroy())
    window.Show('NA x150 y150 w600 h400')
    ; The runner starts the interpreter hidden. Windows may apply that
    ; startup flag to its first ShowWindow call; the explicit second show
    ; makes this owned interactive fixture visible without activating it.
    window.Show('NA')
    try {
        fixtureHwnd := window.Hwnd
        assert(DllCall('IsWindowVisible', 'Ptr', fixtureHwnd), 'The owned fixture is visible before activation')
        if manualFocus {
            FileAppend('Waiting for the requested manual fixture activation.`n', '*', 'UTF-8')
            while !WinActive(fixtureHwnd) {
                if !DllCall('IsWindow', 'Ptr', fixtureHwnd)
                    throw Error('The manual fixture activation was cancelled.')
                Sleep(50)
            }
            inputGuard.Start()
        } else {
            if physicalInput || (originalForeground && !WinActive(originalForeground))
                throw Error('Foreground changed before the announced fixture activation.')
            WinActivate(fixtureHwnd)
            if !WinWaitActive(fixtureHwnd, , 2)
                throw Error('The announced grid fixture could not be activated.')
        }
        GridSelector.DefineProp('validModifiers', {Call: simulatedModifiers})
        GridSelector.register()
        assert(!A_IsAdmin, 'Grid input runs with normal permissions')
        emit('{LWin down}')
        assert(!GridSelector.active && (!GridOverlay.ui || !DllCall('IsWindowVisible', 'Ptr', GridOverlay.ui.Hwnd)),
            'Holding Win alone leaves the grid hidden')
        typeDigit(7)
        assert(!GridSelector.active && DllCall('IsWindowVisible', 'Ptr', GridOverlay.ui.Hwnd),
            'One compact-grid digit moves the window and displays its result')
        releaseModifiers()
        GridSelector.cancel()
        emit('{LWin down}{LCtrl down}')
        assert(!GridSelector.active, 'Holding Win and Ctrl alone does not open the grid')
        typeDigit(1)
        assert(GridSelector.active && GridSelector.active.input.buffer = '1'
            && DllCall('IsWindowVisible', 'Ptr', GridOverlay.ui.Hwnd),
            'The first compact-grid fit digit automatically opens the predefined grid')
        started := A_TickCount
        while A_TickCount - started < 5500 {
            guard()
            Sleep(50)
        }
        assert(GridSelector.active && GridSelector.active.input.buffer = '1',
            'Partial input survives beyond the obsolete five-second deadline')
        typeDigit(9)
        assert(!GridSelector.active, 'The original two-key 3x3 fit completes without Enter')
        releaseModifiers()
        IniWrite('5x4', 'settings.ini', 'setting', 'slice_matrix')
        for numLock in [true, false] {
            SetNumLockState(numLock ? 'On' : 'Off')
            emit('{LWin down}')
            typeDigit(0)
            assert(GridSelector.active && GridSelector.active.input.buffer = '0',
                'The physical zero key starts two-digit input with NumLock ' (numLock ? 'on' : 'off'))
            typeDigit(7)
            assert(!GridSelector.active, 'The second physical digit completes movement with NumLock ' (numLock ? 'on' : 'off'))
            releaseModifiers()
        }
        emit('{LWin down}{LCtrl down}')
        for digit in [0, 1, 2]
            typeDigit(digit)
        assert(GridSelector.active && GridSelector.active.input.buffer = '012', 'Larger-grid fit waits for all four digits')
        typeDigit(0)
        assert(!GridSelector.active, 'The fourth digit completes a larger-grid fit')
        releaseModifiers()
        emit('{LWin down}')
        emit('{sc052 down}')
        emit('{sc052 down}{sc052 down}')
        assert(GridSelector.active && GridSelector.active.input.buffer = '0', 'Repeated key-down events count only once')
        emit('{sc052 up}')
        typeDigit(0)
        assert(GridSelector.active && GridSelector.active.input.error != '', 'Code 00 reports an error without moving')
        emit('{sc053 down}{sc053 up}')
        assert(GridSelector.active.input.buffer = '0' && !GridSelector.active.input.error,
            'The physical decimal key removes one digit')
        typeDigit(1)
        assert(!GridSelector.active, 'A corrected two-digit code completes normally')
        releaseModifiers()
        for cancelKey in ['{Esc}', '{F24}', '{LWin up}'] {
            emit('{LWin down}')
            typeDigit(0)
            emit(cancelKey)
            assert(!GridSelector.active, 'Incomplete input cancels on ' cancelKey)
            releaseModifiers()
        }
        emit('{LWin down}{LCtrl down}')
        typeDigit(0)
        emit('{LCtrl up}')
        assert(!GridSelector.active, 'Releasing Ctrl cancels an incomplete fit')
        releaseModifiers()
        emit('{LWin down}')
        emit('{sc037 down}{sc037 up}')
        assert(GridSelector.active && GridSelector.active.input.buffer = '', 'Multiply opens an empty selection explicitly')
        emit('{sc037 down}{sc037 up}')
        assert(!GridSelector.active, 'A second Multiply cancels the explicit selection')
        releaseModifiers()
        emit('{LWin down}')
        typeDigit(0)
        IniWrite('2x4', 'settings.ini', 'setting', 'slice_matrix')
        Sleep(350)
        assert(!GridSelector.active, 'A grid change cancels a partial selection')
        releaseModifiers()
        emit('{LWin down}')
        typeDigit(0)
        assert(GridSelector.active.input.digits = 2, 'A 2x4 grid uses two-digit codes despite having fewer than ten cells')
        typeDigit(8)
        releaseModifiers()
        assert(!GridSelector.active && !GetKeyState('LWin') && !GetKeyState('RWin'),
            'All gestures finish with released logical Windows keys')
    } finally {
        GridSelector.cancel()
        inputGuard.Stop()
        GridSelector.DefineProp('validModifiers', originalModifiers)
        ; Release only synthetic keys that are not physically held.
        SendLevel(0)
        for key in ['LWin', 'RWin', 'LCtrl', 'RCtrl']
            if !GetKeyState(key, 'P') && GetKeyState(key)
                SendEvent('{Blind}{vkE8}{' key ' up}')
        SetNumLockState(savedNumLock ? 'On' : 'Off')
        GridOverlay.destroy()
        window.Destroy()
    }
} catch Error as err {
    FileAppend(err.Message ' at ' err.File ':' err.Line '`n', '**', 'UTF-8')
    ExitApp(1)
}
ExitApp(0)
