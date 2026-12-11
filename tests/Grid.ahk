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
sameRect(a, b) => a.left = b.left && a.top = b.top && a.right = b.right && a.bottom = b.bottom
; Read alpha from the DIB itself: GDI+'s HBITMAP conversion makes
; transparent pixels opaque and therefore cannot verify layered transparency.
bitmapPixel(bitmap, x, y) {
    info := Buffer(A_PtrSize = 8 ? 32 : 24, 0)
    if !DllCall('GetObjectW', 'Ptr', bitmap, 'Int', info.Size, 'Ptr', info)
        throw OSError()
    stride := NumGet(info, 12, 'Int')
    row := NumGet(info, 8, 'Int') - 1 - y
    bits := NumGet(info, A_PtrSize = 8 ? 24 : 20, 'Ptr')
    return NumGet(bits + row * stride + x * 4, 0, 'UInt')
}
hasPaint(bitmap, left, top, width, height) {
    info := Buffer(A_PtrSize = 8 ? 32 : 24, 0)
    if !DllCall('GetObjectW', 'Ptr', bitmap, 'Int', info.Size, 'Ptr', info)
        throw OSError()
    stride := NumGet(info, 12, 'Int'), rows := NumGet(info, 8, 'Int')
    bits := NumGet(info, A_PtrSize = 8 ? 24 : 20, 'Ptr')
    Loop height {
        row := rows - top - A_Index
        Loop width
            if NumGet(bits + row * stride + (left + A_Index - 1) * 4, 0, 'UInt') >> 24
                return true
    }
    return false
}
capture(hwnd, path) {
    WinGetPos(, , &w, &h, hwnd)
    bitmap := CreateDIBSection(w, h), dc := CreateCompatibleDC(), old := SelectObject(dc, bitmap)
    image := 0
    try {
        if !DllCall('PrintWindow', 'Ptr', hwnd, 'Ptr', dc, 'UInt', 2)
            throw Error('The owned settings window could not be rendered.')
        image := Gdip_CreateBitmapFromHBITMAP(bitmap)
        if Gdip_SaveBitmapToFile(image, path)
            throw Error('The settings preview could not be saved.')
    } finally {
        if image
            Gdip_DisposeImage(image)
        SelectObject(dc, old), DeleteObject(bitmap), DeleteDC(dc)
    }
}
try {
    root := A_Args[1] '\grid'
    DirCreate(root)
    SetWorkingDir(root)
    DetectHiddenWindows(true)
    SetWinDelay(-1)
    IniWrite('0', 'settings.ini', 'setting', 'admin_run_check')
    for matrix in ['3x3', '1x1', '2x3', '3x2']
        assert(GridLayout.parse(matrix).digits = 1, 'Compact grid retains single-digit controls: ' matrix)
    for matrix in ['5x4', '2x4', '4x2', '4x1', '1x4', '99x1', '1x99', '11x9']
        assert(GridLayout.parse(matrix).digits = 2, 'Either larger axis enables two-digit codes: ' matrix)
    for matrix in ['', '0x3', '3x0', '3X3', '03x3', '3 x 3', '-3x3', '10x10', '100x1', '999999999999999999999x1'] {
        rejected := false
        try GridLayout.parse(matrix)
        catch ValueError
            rejected := true
        assert(rejected, 'Invalid or oversized matrix is rejected: [' matrix ']')
    }
    area := {left: -1919, top: -1079, right: 2, bottom: 4}
    combinations := 0
    Loop 99 {
        columns := A_Index
        Loop 99 // columns {
            rows := A_Index
            layout := GridLayout.build(columns 'x' rows, area)
            areaSum := 0, geometryOK := true
            for id, cell in layout.info {
                column := Mod(id - 1, columns), row := (id - 1) // columns
                geometryOK &= cell.w >= 1 && cell.h >= 1
                    && cell.x >= area.left && cell.y >= area.top
                    && cell.x + cell.w <= area.right && cell.y + cell.h <= area.bottom
                if column < columns - 1
                    geometryOK &= cell.x + cell.w = layout.info[id + 1].x
                if row < rows - 1
                    geometryOK &= cell.y = layout.info[id + columns].y + layout.info[id + columns].h
                areaSum += cell.w * cell.h
            }
            geometryOK &= areaSum = (area.right - area.left) * (area.bottom - area.top)
            if !geometryOK
                throw Error('Rounded boundaries overlap or leave a gap: ' columns 'x' rows)
            combinations++
        }
    }
    assert(combinations = 473, 'All 473 supported matrices have integer, gap-free boundaries at negative coordinates')
    margins := {grid_margin_left: 7, grid_margin_right: 11, grid_margin_top: 13, grid_margin_bottom: 17}
    layout := GridLayout.build('5x4', area, margins)
    assert(layout.info[1].x = area.left + 7 && layout.info[1].y + layout.info[1].h = area.bottom - 17
        && layout.info[20].x + layout.info[20].w = area.right - 11 && layout.info[20].y = area.top + 13,
        '5x4 numbering runs left to right from the bottom row and respects every margin')
    assert(sameRect(GridLayout.span(layout, 1, 20), GridLayout.span(layout, 20, 1)), 'Reversed corners select the same rectangle')
    span := GridLayout.span(layout, 7, 7), cell := layout.info[7]
    assert(span.left = cell.x && span.top = cell.y && span.right = cell.x + cell.w && span.bottom = cell.y + cell.h,
        'Repeating the same cell selects exactly one cell')
    assert(GridLayout.label(7, 2) = '07' && GridLayout.label(7, 1) = '7'
        && GridLayout.label(7, 2, '[##]') = '[07]' && GridLayout.label(7, 2, 'Cell') = 'Cell 07',
        'Labels always contain the complete code with padding inside the pattern')
    invalidMargins := false
    try GridLayout.build('5x4', area, {grid_margin_left: 9999})
    catch ValueError
        invalidMargins := true
    assert(invalidMargins, 'Impossible margins fail before allocating a surface')
    compact := GridInput(9, 1, 'move')
    compact.digit('7')
    assert(compact.ready && compact.first = 7, '3x3 movement executes after one digit')
    compact := GridInput(9, 1, 'fit')
    compact.digit('1')
    assert(!compact.ready && compact.first = 1, '3x3 fitting waits after its first corner')
    compact.digit('9')
    assert(compact.ready && compact.last = 9, '3x3 fitting uses the original two keys')
    for action in ['move', 'fit'] {
        input := GridInput(20, 2, action)
        input.digit('0')
        assert(!input.ready && input.prefix = '0', action ': zero is retained as a valid prefix')
        input.digit('7')
        assert(input.first = 7 && input.ready = (action = 'move'), action ': first code is exactly two digits')
        if action = 'fit' {
            input.digit('2')
            assert(!input.ready && input.prefix = '2', 'A fourth digit is required for the second corner')
            input.digit('0')
            assert(input.ready && input.last = 20, 'Four digits complete a larger-grid fit without Enter')
        }
    }
    for invalid in ['00', '21', '99'] {
        input := GridInput(20, 2, 'fit')
        input.digit(SubStr(invalid, 1, 1)), input.digit(SubStr(invalid, 2, 1))
        assert(input.error && !input.ready && !input.digit('1'), 'Invalid complete code waits for correction: ' invalid)
        input.backspace()
        assert(!input.error && StrLen(input.buffer) = 1, 'Decimal removes one digit and clears the error: ' invalid)
    }
    input := GridInput(20, 2, 'fit')
    for digit in ['0', '1', '0', '0']
        input.digit(digit)
    assert(input.first = 1 && input.error && !input.ready, 'An invalid second code retains the first corner')
    input.backspace(), input.digit('5')
    assert(input.ready && input.last = 5, 'The second code can be corrected in place')
    input.backspace(), input.backspace(), input.backspace()
    assert(input.buffer = '0' && !input.first, 'Backspacing into the first code removes its anchor')

    ; A hidden native dialog exercises the actual core save gate without focus.
    App.settingGui.build()
    try {
        for module in App.settingGui.tabbedModules()
            for descriptor in module.settings.list
                if !descriptor.HasProp('hidden')
                    App.settingGui.ui[descriptor.name].Value := App.setting.%descriptor.name%
        before := FileRead('settings.ini', 'RAW')
        App.settingGui.ui['slice_matrix'].Value := '10x10'
        assert(!App.settingGui.save(), 'An oversized matrix blocks saving all settings tabs')
        after := FileRead('settings.ini', 'RAW')
        assert(before.Size = after.Size && DllCall('ntdll\RtlCompareMemory', 'Ptr', before, 'Ptr', after,
            'UPtr', before.Size, 'UPtr') = before.Size, 'Rejected settings leave the entire INI byte-for-byte unchanged')
        assert(App.settingGui.ui['validationError'].Text != '', 'The settings dialog displays the validation error')
        App.settingGui.ui['slice_matrix'].Value := '5x4'
        assert(App.settingGui.validate(App.settingGui.tabbedModules()), 'A supported rectangular grid passes the same save gate')
        activeBefore := WinActive('A')
        App.settingGui.updateDialog := false
        WindowManager.onSettingsLoaded()
        try {
            assert(GridSettingsEditor.columns.Value = 5 && GridSettingsEditor.rows.Value = 4
                && InStr(GridSettingsEditor.summary.Text, 'Two-digit'), 'The visual editor opens with the draft dimensions and two-digit guidance')
            assert(GridSettingsEditor.picture.Gui.Hwnd = App.settingGui.ui.Hwnd,
                'The live numbered preview is embedded in the existing settings window')
            GridSettingsEditor.picture.GetPos(&px, &py, &pw, &ph)
            GridSettingsEditor.columns.GetPos(&cx, &cy)
            GridSettingsEditor.rows.GetPos(&rx, &ry)
            assert(cx >= px + pw && rx >= px + pw && cy >= py && ry < py + ph,
                'Both dimension controls are immediately beside the preview')
            App.settingGui.ui['tabs'].Choose('Window Manager')
            App.settingGui.ui.Show('NA AutoSize')
            Sleep(80)
            capture(App.settingGui.ui.Hwnd, A_Args[1] '\..\grid-editor.png')
            assert(WinActive('A') = activeBefore, 'Embedded preview updates preserve the foreground window')
            GridSettingsEditor.columnSpinner.Value := 4
            GridSettingsEditor.rowSpinner.Value := 5
            GridSettingsEditor.update()
            assert(App.settingGui.ui['slice_matrix'].Value = '4x5'
                && GridSettingsEditor.columns.Value = 4 && GridSettingsEditor.rows.Value = 5,
                'Native spinner buddies update both axes of the settings draft')
            GridSettingsEditor.columns.Value := 10, GridSettingsEditor.rows.Value := 10
            GridSettingsEditor.update()
            assert(!GridSettingsEditor.bitmap && InStr(GridSettingsEditor.summary.Text, '99'),
                'The visual editor blocks oversized grids and releases the obsolete preview')
            GridSettingsEditor.reset()
            assert(GridSettingsEditor.columns.Value = 3 && GridSettingsEditor.rows.Value = 3,
                'The reset button changes both draft axes to 3x3')
            assert(GridSettingsEditor.bitmap && InStr(GridSettingsEditor.summary.Text, 'Single-digit'),
                'Returning to 3x3 restores the original numpad guidance')
            assert(App.settingGui.ui['slice_matrix'].Value = '3x3' && GridSettingsEditor.ui,
                'The embedded editor updates the draft without a second apply dialog')
            assert(IniRead('settings.ini', 'setting', 'slice_matrix', 'unset') = 'unset',
                'The visual editor does not save the INI implicitly')
            resources := DllCall('GetGuiResources', 'Ptr', DllCall('GetCurrentProcess', 'Ptr'), 'UInt', 0)
            Loop 30
                GridSettingsEditor.update()
            assert(DllCall('GetGuiResources', 'Ptr', DllCall('GetCurrentProcess', 'Ptr'), 'UInt', 0) <= resources + 2,
                'Repeated embedded previews release their replaced native bitmaps')
        } finally {
            GridSettingsEditor.close()
        }
    } finally {
        App.settingGui.ui.Destroy(), App.settingGui.ui := 0
    }
    IniWrite('100000x100000', 'settings.ini', 'setting', 'slice_matrix')
    values := GridSelector.options(), fallback := GridSelector.layout(values)
    assert(fallback.count = 9 && fallback.warning != '', 'An invalid saved grid falls back safely with a visible warning')
    assert(IniRead('settings.ini', 'setting', 'slice_matrix') = '100000x100000', 'The bounded fallback never rewrites user settings')
    IniWrite('5x4', 'settings.ini', 'setting', 'slice_matrix')
    window := Gui('-DPIScale +ToolWindow', 'AutoHotkey hidden grid regression fixture')
    window.Show('Hide x100 y100 w600 h400')
    try {
        hwnd := window.Hwnd, monitor := GridLayout.monitor(hwnd)
        layout := GridLayout.build('5x4', monitor)
        target := GridLayout.span(layout, 1, 20)
        assert(WindowManager.windowAction('gridFitTarget', hwnd, target.left, target.top, target.right, target.bottom),
            'The new backend fits a frozen visible rectangle')
        WindowManager.winGetPosEx(&coords, hwnd)
        assert(Abs(coords.visible.x - target.left) <= 2 && Abs(coords.visible.y - target.top) <= 2
            && Abs(coords.visible.w - (target.right - target.left)) <= 2
            && Abs(coords.visible.h - (target.bottom - target.top)) <= 2, 'The native visible frame matches the frozen bounds')
        WinMove(, , 600, 400, hwnd)
        WindowManager.winGetPosEx(&beforeCoords, hwnd)
        cell := GridLayout.span(layout, 13, 13)
        assert(WindowManager.windowAction('gridPositionTarget', hwnd, cell.left, cell.top, cell.right, cell.bottom,
            monitor.left, monitor.top, monitor.right, monitor.bottom), 'The new backend positions inside the captured monitor')
        WindowManager.winGetPosEx(&coords, hwnd)
        assert(coords.actual.w = beforeCoords.actual.w && coords.actual.h = beforeCoords.actual.h,
            'Two-digit positioning preserves both actual window dimensions')
        IniWrite('3x3', 'settings.ini', 'setting', 'slice_matrix')
        WindowManager.gridFitTarget(hwnd, cell.left, cell.top, cell.right, cell.bottom)
        WindowManager.winGetPosEx(&coords, hwnd)
        assert(Abs(coords.visible.x - cell.left) <= 2 && Abs(coords.visible.y - cell.top) <= 2,
            'A later grid setting cannot change an already captured rectangle')
        global capturedGridWorker := ''
        originalWorker := App.runAsAdmin.GetOwnPropDesc('ahkScript')
        App.runAsAdmin.DefineProp('ahkScript', {Call: gridWorker})
        try {
            assert(DeniedGridManager.windowAction('gridFitTarget', hwnd,
                cell.left, cell.top, cell.right, cell.bottom), 'A denied grid operation retries through the one-time worker')
            assert(InStr(capturedGridWorker, 'WindowManager.gridFitTarget(' hwnd ', ')
                && !InStr(capturedGridWorker, 'slice_matrix') && InStr(capturedGridWorker, 'WinGetPID(' hwnd ')'),
                'The grid worker receives frozen coordinates and retains the original process guard')
            path := root '\grid-worker.ahk'
            FileAppend(capturedGridWorker, path, 'UTF-8-RAW')
            assert(RunWait('"' A_AhkPath '" /ErrorStdOut=UTF-8 "' path '"') = 0,
                'The generated grid worker executes the captured rectangle on the owned fixture')
        } finally {
            App.runAsAdmin.DefineProp('ahkScript', originalWorker)
        }
        values := GridSelector.options()
        GridOverlay.prepare(monitor)
        assert((WinGetExStyle(GridOverlay.ui.Hwnd) & 0x08000020) = 0x08000020,
            'The overlay has both click-through and no-activate styles')
        activeBefore := WinActive('A')
        values.slice_matrix := '5x4'
        previewLayout := GridLayout.build('5x4', monitor)
        previewInput := GridInput(20, 2, 'fit')
        previewInput.digit('0'), previewInput.digit('7'), previewInput.digit('1')
        GridOverlay.render(previewLayout, previewInput, values)
        assert(DllCall('IsWindowVisible', 'Ptr', GridOverlay.ui.Hwnd) && WinActive('A') = activeBefore,
            'Rendering a partial selection shows the grid without activating it')
        resources := DllCall('GetGuiResources', 'Ptr', DllCall('GetCurrentProcess', 'Ptr'), 'UInt', 0)
        Loop 30
            GridOverlay.render(previewLayout, previewInput, values)
        assert(DllCall('GetGuiResources', 'Ptr', DllCall('GetCurrentProcess', 'Ptr'), 'UInt', 0) <= resources + 2,
            'Repeated overlay redraws do not accumulate native GDI handles')
        image := Gdip_CreateBitmapFromHBITMAP(GridOverlay.hbm)
        try Gdip_SaveBitmapToFile(image, A_Args[1] '\..\grid-overlay.png')
        finally Gdip_DisposeImage(image)
        compact := GridLayout.build('3x3', {left: 0, top: 0, right: 900, bottom: 600})
        selection := GridInput(9, 1, 'fit')
        selection.digit('5')
        GridOverlay.render(compact, selection, values)
        DllCall('gdiplus\GdipFlush', 'Ptr', GridOverlay.graphic, 'Int', 1)
        assert((bitmapPixel(GridOverlay.hbm, 50, 100) >> 24) = 0,
            'Input leaves the desktop fully transparent inside unselected cells')
        assert((bitmapPixel(GridOverlay.hbm, 350, 250) >> 24) = 0,
            'The selected cell also has no background tint')
        assert(bitmapPixel(GridOverlay.hbm, 300, 260) = 0xFFFFA500,
            'The first corner uses an orange selection frame')
        result := {left: 100, top: 100, right: 500, bottom: 400}
        GridOverlay.render(compact, selection, values, 'Window fitted', result)
        DllCall('gdiplus\GdipFlush', 'Ptr', GridOverlay.graphic, 'Int', 1)
        assert(bitmapPixel(GridOverlay.hbm, 100, 160) = 0xFF006400,
            'Completed Fit uses a dark-green frame at the actual bounds')
        assert((bitmapPixel(GridOverlay.hbm, 200, 200) >> 24) = 0
            && (bitmapPixel(GridOverlay.hbm, 450, 300) >> 24) = 0,
            'Completed Fit has no fill or leftover grid numbers')
        assert((bitmapPixel(GridOverlay.hbm, 30, 30) >> 24) = 0
            && (bitmapPixel(GridOverlay.hbm, 450, 570) >> 24) = 0,
            'Completed Fit contains no input or shortcut panels')
        ; Match the user's transparent grid lines and bracketed dark numbers.
        values.slice_border_color := '#ffffff00'
        values.slice_num_color := '#404040CC'
        values.slice_num_font := 'Verdana', values.slice_num_pattern := '[#]'
        moveInput := GridInput(9, 1, 'move'), moveInput.digit('7')
        moveResult := {left: 10, top: 10, right: 60, bottom: 60}
        GridOverlay.render(compact, moveInput, values, 'Window positioned', moveResult)
        DllCall('gdiplus\GdipFlush', 'Ptr', GridOverlay.graphic, 'Int', 1)
        allNumbers := true
        for id, cell in compact.info
            allNumbers := allNumbers && hasPaint(GridOverlay.hbm, cell.x + 75, cell.y + 50, 150, 100)
        assert(allNumbers, 'A completed single-digit Move displays every segment number')
        assert(bitmapPixel(GridOverlay.hbm, 10, 25) = 0xFF006400,
            'Move restores its grid while keeping the completed window frame dark green')
        assert((bitmapPixel(GridOverlay.hbm, 50, 100) >> 24) = 0
            && (bitmapPixel(GridOverlay.hbm, 0, 100) >> 24) = 0,
            'Completed Move adds neither background tint nor an orange selection frame')
        larger := GridLayout.build('5x4', {left: 0, top: 0, right: 1000, bottom: 600})
        largerMove := GridInput(20, 2, 'move'), largerMove.digit('0'), largerMove.digit('7')
        GridOverlay.render(larger, largerMove, values, 'Window positioned', moveResult)
        DllCall('gdiplus\GdipFlush', 'Ptr', GridOverlay.graphic, 'Int', 1)
        allNumbers := true
        for id, cell in larger.info
            allNumbers := allNumbers && hasPaint(GridOverlay.hbm, cell.x + 50, cell.y + 35, 100, 80)
        assert(allNumbers, 'Completed larger-grid Move also displays every numbered segment')
        GridOverlay.destroy()
        assert(!GridOverlay.ui && !GridOverlay.graphic, 'The overlay releases its native surface and window')
        HotIfWinActive('ahk_pid ' DllCall('GetCurrentProcessId'))
        GridSelector.register()
        HotIf()
        assert(GridSelector.registered, 'Native scan-code hotkeys and cancellation callbacks register successfully')
    } finally {
        window.Destroy(), GridOverlay.destroy()
    }
} catch Error as err {
    FileAppend(err.Message ' at ' err.File ':' err.Line '`n', '**', 'UTF-8')
    ExitApp(1)
}
ExitApp(0)

class DeniedGridManager extends WindowManager {
    static gridFitTarget(*) {
        throw OSError(5)
    }
}
gridWorker(this, source, *) {
    global capturedGridWorker
    capturedGridWorker := source
    return 0
}
