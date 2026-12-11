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
sameFile(before) {
    after := FileRead('settings.ini', 'RAW')
    return before.Size = after.Size && DllCall('ntdll\RtlCompareMemory', 'Ptr', before, 'Ptr', after,
        'UPtr', before.Size, 'UPtr') = before.Size
}
fixtureForeground(*) {
    global fixtureHwnd
    return fixtureHwnd
}
global fixtureHwnd := 0, capturedWorker := ''
try {
    root := A_Args[1] '\size-presets'
    DirCreate(root), SetWorkingDir(root)
    DetectHiddenWindows(true), SetWinDelay(-1)
    values := WindowSizePresets.values()
    assert(values.dimension_mode = 'window' && InStr(values.window_sizes, '640x480')
        && values.screen_fractions = '25%, 50%, 75%', 'Both preset families have usable independent defaults')
    assert(!FileExist('settings.ini'), 'Reading missing preset settings performs no migration write')
    IniWrite(0, 'settings.ini', 'setting', 'admin_run_check')
    IniWrite('800x600, 1280x800', 'settings.ini', 'setting', 'dimensions')
    before := FileRead('settings.ini', 'RAW'), values := WindowSizePresets.values()
    assert(values.dimension_mode = 'window' && values.window_sizes = '800x600, 1280x800',
        'Legacy pixel presets are preserved in Window sizes')
    assert(sameFile(before), 'Legacy preset import is strictly read-only')
    IniWrite('25%, 50%, 75%', 'settings.ini', 'setting', 'dimensions')
    values := WindowSizePresets.values()
    assert(values.dimension_mode = 'screen' && values.screen_fractions = '25%, 50%, 75%',
        'Legacy percentage-only users retain their original active mode and list')
    IniWrite('800x600, 50%, 1280x80%', 'settings.ini', 'setting', 'dimensions')
    values := WindowSizePresets.values()
    assert(values.window_sizes = '800x600' && values.screen_fractions = '50%, 1280x80%',
        'Mixed legacy lists retain all pixel, percentage and hybrid entries')
    IniWrite('640x480, 800x600, 1280x800', 'settings.ini', 'setting', 'window_sizes')
    IniWrite('25%, 50%, 75%', 'settings.ini', 'setting', 'screen_fractions')
    IniWrite('window', 'settings.ini', 'setting', 'dimension_mode')
    IniWrite('preserve me', 'settings.ini', 'private', 'unknown')
    assert(WindowSizePresets.validList('640x480, 1280x800', 'window'), 'Fixed dimensions accept positive pixel pairs')
    assert(WindowSizePresets.validList('25%, 50%x80%, 1280x80%', 'screen'),
        'Relative dimensions retain both percentage pairs and legacy hybrid entries')
    for entries in ['', '0x600', '800x0', '50%', '800x600,']
        assert(!WindowSizePresets.validList(entries, 'window'), 'Invalid fixed preset list is rejected: [' entries ']')
    for entries in ['', '0%', '800x600', '50%, nope', '50%x0%']
        assert(!WindowSizePresets.validList(entries, 'screen'), 'Invalid fraction preset list is rejected: [' entries ']')
    area := {left: -2000, top: 100, right: 0, bottom: 1100}
    list := WindowManager.sortedDimensions(area, '75%,25%,50%x80%')
    assert(list[1].w = 500 && list[1].h = 250 && list[2].w = 1000 && list[2].h = 800,
        'Screen fractions resolve against each supplied monitor work area')
    assert(WindowSizePresets.pixelLabel(1280, 800) = '1280 × 800 (WXGA)', 'Exact WXGA presets include the documented name')
    assert(WindowSizePresets.pixelLabel(640, 480) = '640 × 480 (VGA)', 'Exact VGA presets include the documented name')
    assert(WindowSizePresets.pixelLabel(1279, 800) = '1279 × 800', 'Custom dimensions never inherit an approximate format name')
    assert(WindowSizePresets.resultLabel({w:1280,h:800,label:''}, 'window', 1000, 700)
        = '1280 × 800 (WXGA) · Actual: 1000 × 700', 'Constrained windows retain preset identity and report the actual size separately')
    assert(WindowSizePresets.resultLabel({w:1000,h:500,label:'50%'}, 'screen', 1000, 500)
        = '50% · 1000 × 500', 'Fraction feedback includes the percentage and resolved pixel preset')

    fixture := Gui('-DPIScale +ToolWindow', 'AutoHotkey hidden size preset fixture')
    fixture.Show('Hide x150 y150 w400 h300'), fixtureHwnd := fixture.Hwnd
    originalForeground := DllCall('GetForegroundWindow', 'Ptr')
    originalProvider := GridSelector.GetOwnPropDesc('foreground')
    GridSelector.DefineProp('foreground', {Call:fixtureForeground})
    try {
        before := FileRead('settings.ini', 'RAW')
        WinGetPos(&x, &y, &w, &h, fixtureHwnd)
        WindowManager.cycleState[fixtureHwnd] := {index:99,w:w,h:h,signature:'old list'}
        assert(WindowSizePresets.toggle() = 'screen' && SizeOverlay.lastText = 'Screen fractions',
            'The mode shortcut selects Screen fractions and renders its name')
        WinGetPos(&ax, &ay, &aw, &ah, fixtureHwnd)
        assert(x = ax && y = ay && w = aw && h = ah, 'Switching preset mode never resizes or moves the target')
        assert(!WindowManager.cycleState.Has(fixtureHwnd), 'Mode switches discard obsolete cycle indices')
        assert(sameFile(before), 'The mode shortcut leaves all persistent settings unchanged')
        assert(WindowSizePresets.toggle() = 'window' && SizeOverlay.lastText = 'Window sizes',
            'The second mode shortcut returns to Window sizes')
        assert(DllCall('GetForegroundWindow', 'Ptr') = originalForeground, 'Mode panels never activate the hidden fixture')
        assert((WinGetExStyle(SizeOverlay.ui.Hwnd) & 0x08000020) = 0x08000020,
            'Mode and preset panels are click-through and non-activating')
        assert(WindowManager.windowAction('cycleTarget', fixtureHwnd, 1), 'Native size cycling applies the active pixel list')
        WinGetPos(, , &aw, &ah, fixtureHwnd)
        assert(aw = 640 && ah = 480 && InStr(SizeOverlay.lastText, 'Window sizes') && InStr(SizeOverlay.lastText, '(VGA)'),
            'The applied pixel preset and its exact format name reach the visible overlay')
        WindowSizePresets.select('screen')
        assert(WindowManager.windowAction('cycleTarget', fixtureHwnd, 1), 'Native size cycling applies the active percentage list')
        assert(InStr(SizeOverlay.lastText, 'Screen fractions') && InStr(SizeOverlay.lastText, '%'),
            'Percentage cycling reaches the same overlay with the correct active mode')
        resources := DllCall('GetGuiResources', 'Ptr', DllCall('GetCurrentProcess', 'Ptr'), 'UInt', 0)
        Loop 25
            SizeOverlay.show(fixtureHwnd, 'Screen fractions · 50%')
        assert(DllCall('GetGuiResources', 'Ptr', DllCall('GetCurrentProcess', 'Ptr'), 'UInt', 0) <= resources + 2,
            'Repeated size feedback releases replaced windows and GDI resources')
        SizeOverlay.show(fixtureHwnd, 'Window sizes', {area:area,guard:(*)=>true})
        WinGetPos(&panelX, &panelY, , , SizeOverlay.ui.Hwnd)
        assert(panelX < 0 && panelY = 124, 'The panel follows monitors with negative coordinates')
        SizeOverlay.deadline := A_TickCount - 1, SizeOverlay.checkExpiry()
        assert(!SizeOverlay.ui, 'Size feedback expires and releases its window')
        SizeOverlay.show(fixtureHwnd, 'Window sizes', {guard:(*)=>true})
        SizeOverlay.guard := (*)=>false, SizeOverlay.checkExpiry()
        assert(!SizeOverlay.ui, 'Size feedback clears immediately after losing its target')
        SizeOverlay.show(fixtureHwnd, 'Previous feedback', {guard:(*)=>true})
        SizeOverlay.guard := renewSizeFeedback, SizeOverlay.checkExpiry()
        assert(SizeOverlay.ui && SizeOverlay.lastText = 'New feedback',
            'An obsolete expiry callback cannot hide newer size feedback')
        originalText := GridOverlay.GetOwnPropDesc('text')
        try {
            GridOverlay.DefineProp('text', {Call:cancelSizeFeedbackDuringText})
            shown := SizeOverlay.show(fixtureHwnd, 'Cancelled feedback', {guard:(*)=>true})
            assert(!shown && !SizeOverlay.ui, 'An interrupted size renderer cannot publish an orphaned panel')
        } finally {
            GridOverlay.DefineProp('text', originalText)
        }

        WindowSizePresets.select('window')
        WinMove(150, 150, 400, 300, fixtureHwnd)
        originalWorker := App.runAsAdmin.GetOwnPropDesc('ahkScript')
        App.runAsAdmin.DefineProp('ahkScript', {Call:captureSizeWorker})
        try {
            assert(DeniedSizeManager.windowAction('cycleTarget', fixtureHwnd, 1),
                'Denied size operations retain the one-time worker path')
            assert(InStr(capturedWorker, '"window"') && InStr(capturedWorker, '640x480, 800x600, 1280x800')
                && InStr(capturedWorker, ', false)'), 'The worker freezes mode and presets and leaves feedback to the normal parent')
            WindowSizePresets.select('screen')
            IniWrite('1920x1080', 'settings.ini', 'setting', 'window_sizes')
            workerPath := root '\frozen-size-worker.ahk'
            FileAppend(capturedWorker, workerPath, 'UTF-8-RAW')
            rc := RunWait('"' A_AhkPath '" /ErrorStdOut=UTF-8 "' workerPath '"')
            assert(rc > 1000, 'The generated frozen-preset worker compiles and executes a real native resize')
            WinGetPos(, , &aw, &ah, fixtureHwnd)
            assert((aw = 640 && ah = 480) || (aw = 800 && ah = 600) || (aw = 1280 && ah = 800),
                'Changing the selected mode or saved list cannot change an already captured worker request')
            IniWrite('640x480, 800x600, 1280x800', 'settings.ini', 'setting', 'window_sizes')
            WindowSizePresets.select('window')
            WinMove(150, 150, 800, 600, fixtureHwnd)
            assert(DeniedSizeManager.windowAction('cycleTarget', fixtureHwnd, 0),
                'Denied shrinking also captures the selected mode and original preset list')
            FileDelete(workerPath)
            FileAppend(capturedWorker, workerPath, 'UTF-8-RAW')
            rc := RunWait('"' A_AhkPath '" /ErrorStdOut=UTF-8 "' workerPath '"')
            WinGetPos(, , &aw, &ah, fixtureHwnd)
            assert(rc = 1001 && aw = 640 && ah = 480, 'The generated worker preserves Minus direction and reaches the previous preset')
        } finally {
            App.runAsAdmin.DefineProp('ahkScript', originalWorker)
        }
    } finally {
        GridSelector.DefineProp('foreground', originalProvider)
        SizeOverlay.hide(), fixture.Destroy()
    }

    WindowSizePresets.selected := ''
    App.settingGui.build()
    originalRegister := WindowManager.GetOwnPropDesc('registerNumpads')
    WindowManager.DefineProp('registerNumpads', {Call:(*)=>0})
    try {
        for module in App.settingGui.tabbedModules()
            for descriptor in module.settings.list
                if !descriptor.HasProp('hidden')
                    App.settingGui.ui[descriptor.name].Value := App.setting.%descriptor.name%
        WindowSizePresets.loadSettings(App.settingGui.ui)
        assert(App.settingGui.ui['sizeMode_window'].Text = 'Window sizes'
            && App.settingGui.ui['sizeMode_screen'].Text = 'Screen fractions', 'Both settings buttons use the agreed labels')
        before := FileRead('settings.ini', 'RAW')
        App.settingGui.ui['window_sizes'].Value := '700x500, 1280x800'
        App.settingGui.ui['screen_fractions'].Value := '30%, 60%'
        WindowSizePresets.chooseDraft(App.settingGui.ui, 'window')
        WindowSizePresets.chooseDraft(App.settingGui.ui, 'screen')
        assert(App.settingGui.ui['window_sizes'].Value = '700x500, 1280x800'
            && App.settingGui.ui['screen_fractions'].Value = '30%, 60%', 'Settings buttons preserve both independently edited lists')
        App.settingGui.ui['tabs'].Choose('Window Manager')
        App.settingGui.ui.Show('NA'), App.settingGui.ui.Show('NA')
        button := App.settingGui.ui['sizeMode_window']
        DllCall('SendMessageW', 'Ptr', button.Hwnd, 'UInt', 0xF5, 'UPtr', 0, 'Ptr', 0)
        Sleep(40)
        assert(App.settingGui.ui['dimension_mode'].Value = 'window', 'A native button-click notification reaches the draft mode selector')
        assert(DllCall('GetForegroundWindow', 'Ptr') = originalForeground,
            'The native settings-button check leaves the user foreground unchanged')
        WindowSizePresets.chooseDraft(App.settingGui.ui, 'screen')
        assert(sameFile(before) && WindowSizePresets.values().dimension_mode = 'window',
            'Settings mode selection remains a draft until Save settings')
        App.settingGui.ui['screen_fractions'].Value := 'nope'
        assert(!App.settingGui.save() && sameFile(before), 'An invalid preset list blocks all settings writes')
        App.settingGui.ui['screen_fractions'].Value := '30%, 60%'
        saved := App.settingGui.save()
        assert(saved, 'Valid preset lists pass the existing global save gate: ' App.settingGui.ui['validationError'].Text)
        assert(IniRead('settings.ini','setting','window_sizes') = '700x500, 1280x800'
            && IniRead('settings.ini','setting','screen_fractions') = '30%, 60%'
            && IniRead('settings.ini','setting','dimension_mode') = 'screen', 'Save persists both lists and the selected startup mode')
        assert(IniRead('settings.ini','setting','dimensions') = '800x600, 50%, 1280x80%'
            && IniRead('settings.ini','private','unknown') = 'preserve me', 'Saving preserves legacy presets and unknown private settings')
        WindowSizePresets.selected := ''
        assert(WindowSizePresets.values().dimension_mode = 'screen', 'A fresh session restores the saved size mode')
        Sleep(1100)
        for key in ['window_sizes', 'screen_fractions', 'dimension_mode']
            IniDelete('settings.ini', 'setting', key)
        IniWrite('50%', 'settings.ini', 'setting', 'dimensions')
        WindowSizePresets.loadSettings(App.settingGui.ui)
        App.settingGui.ui['window_sizes'].Value := WindowSizePresets.defaultWindows
        App.settingGui.ui['screen_fractions'].Value := WindowSizePresets.defaultFractions
        WindowSizePresets.chooseDraft(App.settingGui.ui, 'window')
        assert(App.settingGui.save(), 'Migration can explicitly save the default lists and Window sizes mode')
        assert(IniRead('settings.ini','setting','dimension_mode','missing') = 'window'
            && IniRead('settings.ini','setting','window_sizes','missing') = WindowSizePresets.defaultWindows
            && IniRead('settings.ini','setting','screen_fractions','missing') = WindowSizePresets.defaultFractions,
            'Explicit default choices are persisted even when descriptor defaults previously hid missing keys')
        WindowSizePresets.selected := ''
        assert(WindowSizePresets.values().dimension_mode = 'window'
            && WindowSizePresets.values().screen_fractions = '25%, 50%, 75%'
            && IniRead('settings.ini','setting','dimensions') = '50%',
            'Saved defaults take precedence over legacy values after a fresh reload without erasing the legacy key')
        Sleep(1100)
    } finally {
        WindowManager.DefineProp('registerNumpads', originalRegister)
        GridSettingsEditor.close()
        App.settingGui.ui.Destroy(), App.settingGui.ui := 0
    }
} catch Error as err {
    SizeOverlay.hide()
    FileAppend(err.Message ' at ' err.File ':' err.Line '`n', '**', 'UTF-8')
    ExitApp(1)
}
ExitApp(0)

class DeniedSizeManager extends WindowManager {
    static cycleTarget(*) {
        throw OSError(5)
    }
}
captureSizeWorker(this, source, *) {
    global capturedWorker
    capturedWorker := source
    return 1001
}
renewSizeFeedback(*) {
    global fixtureHwnd
    SizeOverlay.show(fixtureHwnd, 'New feedback', {guard:(*)=>true})
    return false
}
cancelSizeFeedbackDuringText(*) {
    SizeOverlay.hide()
}
