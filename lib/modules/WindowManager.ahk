;================================================================================
;=== WindowManager module => manages the windows position/size operations
;================================================================================

#Requires AutoHotkey v2.0

; virtual desktop control. windows only exposes MoveWindowToDesktop for windows
; of the calling process, everything else needs the undocumented
; IVirtualDesktopManagerInternal, whose IID changes with the windows build.
; VD.ah2 carries that build table, vendored unmodified from the v2_port branch
; of https://github.com/FuPeiJiang/VD.ahk (MIT)
#Include ..\VD.ah2
#Include GridSelector.ahk
#Include WindowSizes.ahk

class WindowManager {
    ; the settings this module owns, see App.settings for the shape.
    ; notes carried over from the old central list: slice_matrix must have no
    ; zero on either side, screenSlices() divides by both, and a saved 0x0
    ; killed every following start before the hotkeys existed. dimensions is
    ; pixels, percentages of the monitor's work area or a mix of both, see
    ; sortedDimensions() for the accepted forms.
    static settings => {
        tab: 'Window Manager',
        list: [
            { name: 'show_slice_border', label: 'Show grid lines', control: 'checkbox',
                verify: '^\d+$', value: true, preview: 1 },
            { name: 'slice_matrix', label: 'Grid (columns x rows):`t', control: 'grid',
                verify: '^[1-9]\d*x[1-9]\d*$', value: '3x3', preview: 1 },
            { name: 'slice_show_timeout', label: 'Result duration (ms):', control: 'number',
                verify: '^\d+$', value: 2000, preview: 1 },
            { name: 'slice_border_width', label: 'Grid line width:', control: 'edit',
                verify: '^\d+$', value: 2, preview: 1 },
            { name: 'slice_border_color', label: 'Grid line color:', control: 'edit',
                verify: '', value: '#ffffff00', preview: 1 },
            { name: 'slice_num_color', label: 'Number color:', control: 'edit',
                verify: '', value: 'yellow', preview: 1 },
            { name: 'slice_num_pattern', label: 'Number pattern:', control: 'edit',
                verify: '', value: '#', preview: 1 },
            { name: 'slice_num_font', label: 'Number font:', control: 'edit',
                verify: '', value: 'arial', preview: 1 },
            { name: 'slice_num_style', label: 'Number style:', control: 'edit',
                verify: '', value: 'Bold', preview: 1 },
            { name: 'slice_num_size', label: 'Number size:', control: 'number',
                verify: '^\d+$', value: 50, preview: 1 },
            { name: 'grid_margin_top', label: 'Top margin:', control: 'number',
                verify: '^\d+$', value: 0, preview: 1, newColumn: 1 },
            { name: 'grid_margin_bottom', label: 'Bottom margin:', control: 'number',
                verify: '^\d+$', value: 0, preview: 1 },
            { name: 'grid_margin_right', label: 'Right margin:', control: 'number',
                verify: '^\d+$', value: 0, preview: 1 },
            { name: 'grid_margin_left', label: 'Left margin:', control: 'number',
                verify: '^\d+$', value: 0, preview: 1 },
            { name: 'dimensions', label: 'Legacy sizes:', control: 'edit',
                verify: '', value: '25%, 50%, 75%', hidden: 1 },
            { name: 'window_sizes', label: 'Window sizes', control: 'size_list',
                verify: '', value: WindowSizePresets.defaultWindows, persistDefault: 1 },
            { name: 'screen_fractions', label: 'Screen fractions', control: 'size_list',
                verify: '', value: WindowSizePresets.defaultFractions, persistDefault: 1 },
            { name: 'dimension_mode', label: 'Size mode:', control: 'edit', internal: 1,
                verify: '^(window|screen)$', value: 'window', persistDefault: 1 },
            { name: 'resize_hotkey_timeout', label: 'Resize 2nd hotkey timeout :`t', control: 'number',
                verify: '^\d+$', value: 5000, hidden: 1 },
            { name: 'cycle_dim_show', label: 'Show resized dimensions', control: 'checkbox',
                verify: 'i)^(1|0)$', value: true },
            { name: 'cycle_dim_timeout', label: 'Dimension duration (ms):', control: 'number',
                verify: '^\d+$', value: 2000 },
            { name: 'cycle_dim_color', label: 'Dimension color:', control: 'edit',
                verify: '', value: 'orange' },
            { name: 'cycle_dim_font', label: 'Dimension font:', control: 'edit',
                verify: '', value: 'arial' },
            { name: 'cycle_dim_style', label: 'Dimension style:', control: 'edit',
                verify: '', value: 'Bold' },
            { name: 'cycle_dim_size', label: 'Dimension size:', control: 'edit',
                verify: '^\d+$', value: 50 },
        ]
    }
    ; the grid is rebuilt after every value is written, the margins included.
    ; rebuilding it right behind slice_matrix used to leave positioning on
    ; the old margins until the next save
    static onSettingsSaved() {
        GridSelector.cancel()
        WindowSizePresets.select(App.setting.dimension_mode)
        GridSelector.invalidateSettings()
        this.slicesInfo := this.screenSlices()
        this.registerNumpads()
    }
    static validateSettings(values) {
        errors := Map()
        try GridLayout.parse(values.slice_matrix)
        catch ValueError as err
            errors['slice_matrix'] := err.Message
        for mode, name in Map('window', 'window_sizes', 'screen', 'screen_fractions')
            if values.HasProp(name) && !WindowSizePresets.validList(values.%name%, mode)
                errors[name] := mode = 'window' ? 'Use positive pixel sizes, for example 1280x800.'
                    : 'Use positive percentages, for example 25%, 50%, 75% or 50%x80%.'
        if values.HasProp('dimension_mode') && !(values.dimension_mode ~= '^(window|screen)$')
            errors['dimension_mode'] := 'Select Window sizes or Screen fractions.'
        return errors
    }
    ; The preview stays inside the settings tab and never covers the desktop.
    static settingsPreview(values) => GridSettingsEditor.refresh(values)
    static onSettingsLoaded() {
        WindowSizePresets.loadSettings(App.settingGui.ui)
        GridSettingsEditor.load(App.settingGui.rawValues(this))
    }
    static cancelSettingsPreview() => GridSettingsEditor.invalidate()
    static buildSettingsTab(dialog) {
        GridSettingsEditor.build(dialog.ui)
        dialog.ui.AddEdit('Hidden vdimension_mode')
        x := GridSettingsEditor.x, y := GridSettingsEditor.y + 248, row := 0
        for descriptor in this.settings.list {
            if descriptor.HasProp('hidden') || descriptor.HasProp('internal') || descriptor.name = 'slice_matrix'
                continue
            if descriptor.HasProp('newColumn')
                x += 386, row := 0
            position := 'x' x ' y' (y + row * 26)
            name := descriptor.name
            if descriptor.control = 'size_list' {
                mode := name = 'window_sizes' ? 'window' : 'screen'
                button := dialog.ui.AddRadio(position ' w166 h22 +0x1000 '
                    . (mode = 'window' ? 'Group ' : '') 'vsizeMode_' mode, descriptor.label)
                button.OnEvent('Click', ObjBindMethod(WindowSizePresets, 'chooseDraft', dialog.ui, mode))
                dialog.ui.AddEdit('x' (x + 174) ' y' (y + row * 26) ' w180 h22 v' name)
            } else if descriptor.control = 'checkbox' {
                ctrl := dialog.ui.AddCheckbox(position ' w354 h22 v' name, descriptor.label)
                if descriptor.HasProp('preview')
                    ctrl.OnEvent('Click', (*) => dialog.preview(this))
            } else {
                dialog.ui.AddText(position ' w166 h22 +0x200', descriptor.label)
                ctrl := dialog.ui.AddEdit('x' (x + 174) ' y' (y + row * 26) ' w180 h22 Center v' name
                    . (descriptor.control = 'number' ? ' Number' : ''))
                if descriptor.HasProp('preview')
                    ctrl.OnEvent('Change', (*) => dialog.preview(this))
            }
            row++
        }
    }
    ; define constants
    static hotkeyCallbacks := {
        positionate: (h) => this.posWindow(h)
    }
    ; the grid is carved up lazily: computing it at class initialisation
    ; would read the grid settings before the module registry knows this
    ; module, and therefore before the defaults of those settings exist
    static _slicesInfo := 0
    static slicesInfo {
        get {
            if !this._slicesInfo
                this._slicesInfo := this.screenSlices()
            return this._slicesInfo
        }
        set => this._slicesInfo := value
    }

    ; register the numpad hotkeys
    static registerNumpads() {
        GridSelector.register()
        if !this.HasOwnProp('sizeOverlayRegistered') {
            OnExit(ObjBindMethod(SizeOverlay, 'hide'))
            this.sizeOverlayRegistered := true
        }
        ; Retain the separately configured legacy main-row aliases.
        Loop 9 {
            key := A_Index
            Hotkey('^!#' key, this.hotkeyCallbacks.positionate, 'Off')
        }
        For key in this.slicesInfo.info {
            If key <= 9 {
                Hotkey('^!#' key, this.hotkeyCallbacks.positionate, 'On')         ; Ctrl + Alt + Win + Numpad[0-9] : Move windows
            }
        }
    }
    ; Shared integer boundaries keep adjacent cells gap-free on every monitor.
    static screenSlices(options := {}, area := 0) {
        values := GridSelector.options()
        for name, value in options.OwnProps()
            values.%name% := value
        if !area
            area := GridLayout.monitor()
        try GridLayout.parse(values.slice_matrix)
        catch ValueError
            values.slice_matrix := '3x3'
        return GridLayout.build(values.slice_matrix, area, values)
    }
    static showGrid(options := {}) {
        values := GridSelector.options()
        for name, value in options.OwnProps()
            values.%name% := value
        GridSelector.preview(values)
    }
    ; more reliable wingetpos function
    static winGetPosEx(&coords, hwnd) {
        ; both helpers leave their output variables untouched when they fail,
        ; and an output variable is cleared on the way in, so reading one
        ; afterwards throws. DWM can fail while a window is being destroyed.
        ; coords is filled either way, with zero margins in the bad case, so
        ; a caller keeps working on the plain slice rectangle. the return
        ; value tells whether the measurement is real
        If !ok := this.getActualWindowRect(&X, &Y, &W, &H, hwnd)
            X := Y := W := H := 0
        If !this.getVisibleWindowRect(&vX, &vY, &vW, &vH, hwnd)
            vX := X, vY := Y, vW := W, vH := H
        coords := {
            actual: { x: X, y: Y, w: W - X, h: H - Y },
            visible: { x: vX, y: vY, w: vW - vX, h: vH - vY },
            margin: { x: vX - X, y: vY - Y, w: W - vW, h: H - vH },
        }
        Return ok
    }
    ; get the visible frame rectangle (excluding shadows)
    static getVisibleWindowRect(&x, &y, &w, &h, hwnd) {
        static DWMWA_EXTENDED_FRAME_BOUNDS := 9
        hr := DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", DWMWA_EXTENDED_FRAME_BOUNDS, "Ptr", rect := Buffer(16, 0), "UInt", 16)
        if (hr != 0)
            return 0
        x := NumGet(rect, 0, "Int")
        y := NumGet(rect, 4, "Int")
        w := NumGet(rect, 8, "Int")
        h := NumGet(rect, 12, "Int")
        return 1
    }
    ; get the actual window rectangle (including shadows/invisible borders)
    static getActualWindowRect(&x, &y, &w, &h, hwnd) {
        if !DllCall("User32.dll\GetWindowRect", "Ptr", hwnd, "Ptr", rect := Buffer(16))
            return 0
        x := NumGet(rect, 0, "Int")
        y := NumGet(rect, 4, "Int")
        w := NumGet(rect, 8, "Int")
        h := NumGet(rect, 12, "Int")
        return 1
    }
    ; canculate how to stretch the window
    static stretchCoords(slice1, slice2, hwnd) {
        this.winGetPosEx(&coords, hwnd)
        obj := {
            x: slice1.x < slice2.x ? slice1.x : slice2.x,
            y: slice1.y < slice2.y ? slice1.y : slice2.y,
            w: slice1.x > slice2.x ? (slice1.x + slice1.w) - slice2.x : (slice2.x + slice2.w) - slice1.x,
            h: slice1.y > slice2.y ? (slice1.y + slice1.h) - slice2.y : (slice2.y + slice2.h) - slice1.y
        }
        obj.x -= coords.margin.x
        obj.y -= coords.margin.y
        obj.w += coords.margin.x + coords.margin.w
        obj.h += coords.margin.y + coords.margin.h
        Return obj
    }
    ; canculate how to positionate the window
    static posCoords(sliceNum, windID) {
        obj := this.slicesInfo

        workArea := obj.workArea
        dimension := obj.dimension

        slice := obj.info[sliceNum + 0]

        this.winGetPosEx(&coords, windID)

        x := coords.visible.x
        y := coords.visible.y
        w := coords.visible.w
        h := coords.visible.h

        ; general centering
        cx := slice.x + slice.w / 2
        cy := slice.y + slice.h / 2

        x := cx - w / 2 - coords.margin.x
        y := cy - h / 2 - coords.margin.y

        ; special cases
        If x < workArea.left {
            x := workArea.left - coords.margin.x
        }
        If x + w > workArea.right {
            x := workArea.right - w - coords.margin.x
        }
        If y < workArea.top {
            y := workArea.top - coords.margin.y
        }
        If y + h > workArea.bottom {
            y := workArea.bottom - h - coords.margin.y
        }
        If slice.w > w {
            If x < slice.w - coords.margin.x {
                x := workArea.left - coords.margin.x
            }
            If workArea.right - x < slice.w {
                x := workArea.right - w - coords.margin.x
            }
        }
        If slice.h > h {
            If y < slice.h - coords.margin.y {
                y := workArea.top - coords.margin.y
            }
            If workArea.bottom - y < slice.h {
                y := workArea.bottom - h - coords.margin.y
            }
        }
        Return { x: x, y: y, w: w, h: h }
    }
    ; The complete gesture is owned by GridSelector, without a second-key timer.
    ; positionate a window based on the grid
    static posWindow(hotkeyName) {
        GridSelector.cancel()
        if !(windID := WinActive('A')) || WinGetClass(windID) ~= '^(Progman|WorkerW)$'
            Return
        hotkeyName := StrReplace(hotkeyName, '#Numpad')
        hotkeyNum := StrReplace(hotkeyName, '^!#')
        ; draw the grid first: moving a window may fall back to an
        ; elevated helper, which blocks until that process ends
        If App.setting.show_slice_border
            this.showGrid()
        this.windowAction('positionTarget', windID, hotkeyNum + 0)
    }
    static positionTarget(hwnd, cell) {
        if WinGetMinMax(hwnd) = 1
            WinRestore(hwnd)
        pos := this.posCoords(cell, hwnd)
        WinMove(pos.x, pos.y, , , hwnd)
    }
    static stretchTarget(hwnd, first, last) {
        if WinGetMinMax(hwnd) = 1
            WinRestore(hwnd)
        pos := this.stretchCoords(this.slicesInfo.info[first], this.slicesInfo.info[last], hwnd)
        WinMove(pos.x, pos.y, pos.w, pos.h, hwnd)
    }
    ; Numeric visible bounds are frozen by the selector. The elevated worker
    ; uses these same bounds, even if settings change while consent is pending.
    static gridPositionTarget(hwnd, left, top, right, bottom, areaLeft, areaTop, areaRight, areaBottom) {
        if WinGetMinMax(hwnd) = 1
            WinRestore(hwnd)
        if !this.winGetPosEx(&coords, hwnd)
            throw TargetError('The original window can no longer be measured.')
        x := Round((left + right - coords.visible.w) / 2)
        y := Round((top + bottom - coords.visible.h) / 2)
        ; Keep the familiar outer-edge placement for windows smaller than a cell.
        if right - left > coords.visible.w {
            if left = areaLeft
                x := areaLeft
            else if right = areaRight
                x := areaRight - coords.visible.w
        }
        if bottom - top > coords.visible.h {
            if top = areaTop
                y := areaTop
            else if bottom = areaBottom
                y := areaBottom - coords.visible.h
        }
        x := Max(areaLeft, Min(x, areaRight - coords.visible.w))
        y := Max(areaTop, Min(y, areaBottom - coords.visible.h))
        delay := A_WinDelay
        SetWinDelay(-1)
        try WinMove(x - coords.margin.x, y - coords.margin.y, , , hwnd)
        finally SetWinDelay(delay)
    }
    static gridFitTarget(hwnd, left, top, right, bottom) {
        if WinGetMinMax(hwnd) = 1
            WinRestore(hwnd)
        if !this.winGetPosEx(&coords, hwnd)
            throw TargetError('The original window can no longer be measured.')
        delay := A_WinDelay
        SetWinDelay(-1)
        try WinMove(left - coords.margin.x, top - coords.margin.y,
            right - left + coords.margin.x + coords.margin.w,
            bottom - top + coords.margin.y + coords.margin.h, hwnd)
        finally SetWinDelay(delay)
        if this.cycleState.Has(hwnd)
            this.cycleState.Delete(hwnd)
    }
    ; retry only a denied window operation in a short-lived elevated worker.
    ; restore and measurement belong in the same permission boundary as moving.
    static actionBusy := false
    static windowAction(action, hwnd, args*) {
        if this.actionBusy || !hwnd || !WinExist(hwnd)
            return false
        if !(action ~= '^(positionTarget|stretchTarget|gridPositionTarget|gridFitTarget|cycleTarget|swapTarget)$')
            throw ValueError('Unknown window operation', , action)
        this.actionBusy := true
        try {
            if action = 'cycleTarget' && args.Length = 1 {
                sizes := WindowSizePresets.values()
                args.Push(sizes.dimension_mode, WindowSizePresets.entries(sizes))
            }
            className := WinGetClass(hwnd)
            if className ~= '^(Progman|WorkerW)$'
                return false
            pid := WinGetPID(hwnd)
            wasActive := !!WinActive(hwnd)
            try {
                this.%action%(hwnd, args*)
                return true
            } catch OSError as err {
                if err.Number != 5 || A_IsAdmin
                    throw err
            }
            if action ~= '^(gridPositionTarget|gridFitTarget|cycleTarget|swapTarget)$' {
                ; Native consent starts only after the user releases physical
                ; modifiers. A pending consent dialog has no artificial expiry.
                while GetKeyState('LWin', 'P') || GetKeyState('RWin', 'P') || GetKeyState('Ctrl', 'P') {
                    if !WinExist(hwnd) || (wasActive && !WinActive(hwnd))
                        return false
                    Sleep(10)
                }
                if wasActive && !WinActive(hwnd)
                    return false
            }
            SplitPath(A_LineFile, , &moduleDir)
            quote := ObjBindMethod(App.runAsAdmin, 'literal')
            script := '#Requires AutoHotkey v2.0`n#NoTrayIcon`n'
                . 'global AHK_WINDOW_ACTION_WORKER := true`n'
                . 'DetectHiddenWindows(true)`n'
                . 'SetWorkingDir(' quote(A_WorkingDir) ')`n'
                . '#Include ' moduleDir '\..\App.ahk`n'
                . '#Include ' A_LineFile '`n'
                . 'try {`nif !WinExist(' hwnd ') || WinGetPID(' hwnd ') != ' pid
                . ' || WinGetClass(' hwnd ') != ' quote(className)
                . (wasActive ? ' || !WinActive(' hwnd ')' : '') '`nExitApp(2)`n'
            if action = 'cycleTarget' && this.cycleState.Has(hwnd) {
                state := this.cycleState[hwnd]
                script .= 'WindowManager.cycleState[' hwnd '] := {index:' state.index
                    . ', w:' state.w ', h:' state.h ', signature:' quote(state.signature) '}`n'
            }
            argumentList := ''
            for value in args
                argumentList .= ', ' quote(value)
            script .= 'result := WindowManager.' action '(' hwnd argumentList
                . (action = 'cycleTarget' ? ', false' : '') ')`n'
                . (action = 'cycleTarget' ? 'ExitApp(result ? 1000 + result : 0)' : 'ExitApp(0)')
                . '`n} catch {`nExitApp(1)`n}'
            try rc := App.runAsAdmin.ahkScript(script)
            catch OSError as err {
                if err.Number = 1223 ; the user declined elevation
                    return false
                throw err
            }
            if action = 'cycleTarget' && rc > 1000 {
                index := rc - 1000
                if this.getActualWindowRect(&left, &top, &right, &bottom, hwnd)
                    this.cycleState[hwnd] := {index: index, w: right - left, h: bottom - top,
                        signature: WindowSizePresets.signature(args[2], args[3], this.windowWorkArea(hwnd))}
                list := this.sortedDimensions(this.windowWorkArea(hwnd), args[3])
                if index <= list.Length
                    this.showPreset(hwnd, args[1], list[index], args[2])
                rc := 0
            }
            if rc = 2 ; the original target closed while consent was pending
                return false
            if rc != 0
                throw Error('The elevated window operation failed (exit ' rc ').')
            if action = 'swapTarget' && this.cycleState.Has(hwnd)
                this.cycleState.Delete(hwnd)
            return true
        } catch TargetError {
            return false
        } catch Error as err {
            MsgBox('The window could not be moved or resized.`n`n' err.Message,
                'Window operation', 0x30)
            return false
        } finally {
            this.actionBusy := false
        }
    }
    ; a window rarely matches a setting to the pixel, dpi scaling and the
    ; window's own size steps get in the way
    static dimensionTolerance => 2
    ; the entry each window was last set to, keyed by its hwnd.
    ; a window cannot always take the size it is given: windows caps it at
    ; SM_CXMAXTRACK / SM_CYMAXTRACK, and applications impose their own
    ; minimum or snap to a grid. the measured size would then point back at a
    ; smaller entry, so every press would apply the same step again and walk
    ; the window across the screen. remembering the entry stops that.
    static cycleState := Map()
    ; the work area of the monitor the window's centre sits on, the primary
    ; one when no window is given or the window cannot be measured.
    ; percentages have to resolve against the screen the window actually
    ; lives on, otherwise 80% on the laptop display would mean 80% of the
    ; external monitor
    static windowWorkArea(hwnd := 0) {
        If hwnd {
            Try {
                WinGetPos(&x, &y, &w, &h, hwnd)
                cx := x + w / 2, cy := y + h / 2
                Loop MonitorGetCount() {
                    MonitorGet(A_Index, &left, &top, &right, &bottom)
                    If cx >= left && cx < right && cy >= top && cy < bottom {
                        MonitorGetWorkArea(A_Index, &left, &top, &right, &bottom)
                        Return { left: left, top: top, right: right, bottom: bottom }
                    }
                }
            }
        }
        MonitorGetWorkArea(, &left, &top, &right, &bottom)
        Return { left: left, top: top, right: right, bottom: bottom }
    }
    ; one side of a dimension entry: a pixel count taken as it stands, or a
    ; percentage resolved against the given work area span. '' when it is
    ; neither.
    static sideLength(side, span) {
        If RegExMatch(side, '^(\d+)\s*%$', &percent)
            Return Round(span * percent[1] / 100)
        Return IsInteger(side) ? Integer(side) : ''
    }
    ; the configured dimensions ordered by width first and by height within
    ; each width, so the cycle walks every height of one width before it
    ; moves on to the next width. the covered area deliberately plays no
    ; role: 800x1200 is followed by 1000x500 even though it is larger.
    ; an entry is absolute pixels (800x600), a percentage pair of the work
    ; area (50%x80%), a mix of both (1280x80%) or a lone percentage that
    ; applies to width and height alike (80%). percentages resolve here,
    ; at call time and against the work area handed in, so the same list
    ; means the right thing on every monitor and after every resolution
    ; change.
    static sortedDimensions(area := 0, entries := unset) {
        If !area
            area := this.windowWorkArea()
        areaWidth := area.right - area.left
        areaHeight := area.bottom - area.top
        list := [], seen := Map()
        if !IsSet(entries)
            entries := WindowSizePresets.entries(WindowSizePresets.values())
        For entry in StrSplit(entries, ',') {
            entry := Trim(entry, ' `t')
            If RegExMatch(entry, '^(\d+)\s*%$', &percent) {
                w := Round(areaWidth * percent[1] / 100)
                h := Round(areaHeight * percent[1] / 100)
            } Else {
                parts := StrSplit(entry, 'x')
                If parts.Length < 2
                    Continue
                ; an absolute size is used as it stands. it is deliberately
                ; not capped to the screen: a size larger than the display
                ; is a valid choice, and capping silently turned distinct
                ; entries into duplicates that then dropped out of the
                ; cycle. a percentage may exceed 100 for the same reason.
                w := this.sideLength(Trim(parts[1], ' `t'), areaWidth)
                h := this.sideLength(Trim(parts[2], ' `t'), areaHeight)
                If w = '' || h = ''
                    Continue
            }
            key := w 'x' h
            If w < 1 || h < 1 || seen.Has(key)
                Continue
            seen[key] := 1
            ; the entry text is kept for the size overlay when it carries a
            ; percentage: the resolved pixels alone would not tell a
            ; fraction hit from a pixel hit
            list.Push({ w: w, h: h, label: InStr(entry, '%') ? RegExReplace(entry, '\s+')
                : WindowSizePresets.pixelLabel(w, h) })
        }
        Loop list.Length {                          ; bubble sort, the list is tiny
            swapped := false
            Loop list.Length - 1 {
                i := A_Index
                If list[i].w > list[i + 1].w
                    || (list[i].w = list[i + 1].w && list[i].h > list[i + 1].h) {
                        carry := list[i]
                        list[i] := list[i + 1]
                        list[i + 1] := carry
                        swapped := true
                }
            }
            If !swapped
                Break
        }
        Return list
    }
    ; position of the current window size in the list, 0 when it matches none
    static dimensionIndex(list, width, height) {
        For i, dim in list
            If Abs(dim.w - width) <= this.dimensionTolerance
                && Abs(dim.h - height) <= this.dimensionTolerance
                Return i
        Return 0
    }
    ; the entry a freely resized window has grown out of: the last one that
    ; still fits inside the current size in both directions. shrinking jumps
    ; onto it, growing continues from it. 1100x1100 anchors on 1000x1000, so
    ; minus gives 1000x1000 and plus gives 1000x2000. 0 when the window is
    ; smaller than every setting.
    static anchorDimension(list, width, height) {
        anchor := 0
        For i, dim in list
            If dim.w <= width && dim.h <= height
                anchor := i
        Return anchor
    }
    ; shows the resulting size on screen. the label names the entry that
    ; was applied when the pixels alone would not, a percentage for example
    static showDimension(hwnd, prefix, label := '', mode := '') {
        WinGetPos(&x, &y, &w, &h, hwnd)
        text := prefix ' ' (label != '' ? label : WindowSizePresets.pixelLabel(w, h))
        if mode != ''
            text := WindowSizePresets.modeName(mode) ' · ' text
        SizeOverlay.show(hwnd, text)
    }
    static showPreset(hwnd, direct, preset, mode) {
        if !App.setting.cycle_dim_show
            return
        WinGetPos(, , &w, &h, hwnd)
        this.showDimension(hwnd, direct ? '↑' : '↓', WindowSizePresets.resultLabel(preset, mode, w, h), mode)
    }
    ; resize window based on a list of resoltions
    static resizeCycle(direct := 1) {
        GridSelector.cancel()
        return this.windowAction('cycleTarget', WinActive('A'), direct)
    }
    static cycleTarget(windID, direct, mode := '', entries := unset, feedback := true) {
        ; percentages and bounds follow the monitor the window sits on
        area := this.windowWorkArea(windID)
        if !IsSet(entries) || mode = '' {
            sizes := WindowSizePresets.values()
            mode := sizes.dimension_mode, entries := WindowSizePresets.entries(sizes)
        }
        signature := WindowSizePresets.signature(mode, entries, area)
        list := this.sortedDimensions(area, entries)
        If !list.Length
            Return
        ; a maximised window must be restored first, otherwise the measured
        ; size is the screen and not the size the window will return to
        If WinGetMinMax(windID) = 1
            WinRestore(windID)
        ; measure the rectangle WinMove actually writes. the visible frame
        ; DWM reports is about 16x8 px smaller because of the invisible
        ; resize border, so a window never matched the setting it had just
        ; been given and the cycle got stuck on a single size.
        this.winGetPosEx(&coords, windID)
        width := coords.actual.w, height := coords.actual.h
        current := this.dimensionIndex(list, width, height)
        ; a size the window was given but could not take exactly still counts
        ; as that entry, as long as nothing has resized the window since
        If !current && this.cycleState.Has(windID) {
            state := this.cycleState[windID]
            If state.signature = signature && state.index <= list.Length
                && Abs(state.w - width) <= this.dimensionTolerance
                && Abs(state.h - height) <= this.dimensionTolerance
                current := state.index
        }
        If current
            ; on a known size => simply step to the neighbour in the list
            target := direct ? current + 1 : current - 1
        Else {
            ; between two settings => shrink onto the anchor, grow past it
            anchor := this.anchorDimension(list, width, height)
            target := direct ? anchor + 1 : anchor
        }
        ; hard boundaries: the smallest and the biggest entry are the ends of
        ; the cycle. they do not wrap round to the opposite extreme.
        If target < 1 || target > list.Length
            Return
        ; resize around the middle of the window, so its centre stays put
        x := coords.actual.x + Round((width - list[target].w) / 2)
        y := coords.actual.y + Round((height - list[target].h) / 2)
        ; out of bounds guard: the upper and the left edge are barriers, only
        ; the lower and the right part may wander off screen, so the title bar
        ; always stays reachable. the invisible resize border is compensated,
        ; so the visible frame sits flush against the work area.
        x := Max(x, area.left - coords.margin.x)
        y := Max(y, area.top - coords.margin.y)
        WinMove(x, y, list[target].w, list[target].h, windID)
        ; store what the window really became, not what it was asked for.
        ; if it cannot be measured any more, remembering nothing is better
        ; than reading output variables the helper never assigned
        If this.getActualWindowRect(&left, &top, &right, &bottom, windID) {
            If this.cycleState.Count > 64           ; never grow without bound
                this.cycleState.Clear()
            this.cycleState[windID] := { index: target, w: right - left, h: bottom - top, signature: signature }
        }
        if feedback
            this.showPreset(windID, direct, list[target], mode)
        return target
    }
    ; swaps the active window's width and height around its centre, so a
    ; landscape window turns portrait and back. a swapped size that does
    ; not fit its monitor's work area is scaled down uniformly until it
    ; does: the swapped aspect ratio survives, only the size gives way.
    ; the swap works on the visible frame, not on the actual rectangle:
    ; the invisible resize border is wider at the sides than at the top,
    ; so swapping the actual rectangle would bake that difference into
    ; the window size a little more with every press
    static swapOrientation() {
        GridSelector.cancel()
        return this.windowAction('swapTarget', WinActive('A'))
    }
    static swapTarget(windID) {
        ; a maximised window must be restored first, otherwise the measured
        ; size is the screen and not the size the window will return to
        If WinGetMinMax(windID) = 1
            WinRestore(windID)
        this.winGetPosEx(&coords, windID)
        w := coords.visible.h, h := coords.visible.w
        If w < 1 || h < 1
            Return
        area := this.windowWorkArea(windID)
        scale := Min(1, (area.right - area.left) / w, (area.bottom - area.top) / h)
        w := Round(w * scale), h := Round(h * scale)
        ; the centre of the visible frame stays put, and because the scaled
        ; size fits, the frame can be clamped on all four edges
        x := Round(coords.visible.x + (coords.visible.w - w) / 2)
        y := Round(coords.visible.y + (coords.visible.h - h) / 2)
        x := Min(Max(x, area.left), area.right - w)
        y := Min(Max(y, area.top), area.bottom - h)
        ; back to the rectangle WinMove writes, borders included
        WinMove(x - coords.margin.x, y - coords.margin.y,
            w + coords.margin.x + coords.margin.w,
            h + coords.margin.y + coords.margin.h, windID)
        ; the window no longer matches the cycle entry it may have sat on,
        ; a stale entry would make the next cycle step misjudge its anchor
        If this.cycleState.Has(windID)
            this.cycleState.Delete(windID)
        If App.setting.cycle_dim_show
            this.showDimension(windID, '⇄')
    }
    static openSnapLayouts() {
        hwnd := WinActive('A')
        if !hwnd
            return
        ; Send the native chord after release, while the original target is active.
        while GetKeyState('PgUp', 'P') || GetKeyState('LWin', 'P') || GetKeyState('RWin', 'P')
            || GetKeyState('Alt', 'P') || GetKeyState('Ctrl', 'P') || GetKeyState('Shift', 'P') {
            if !WinActive(hwnd)
                return
            Sleep(10)
        }
        if WinActive(hwnd) {
            ; The archive hotkey's hook ignores this level-zero input.
            SendLevel(0)
            SendEvent('#{z}')
        }
    }
    ; moves the active window one virtual desktop over and follows it there
    static moveToNeighbourDesktop(direct := 1) {
        GridSelector.cancel()
        ; -1 means there is nothing movable in front, the desktop itself for
        ; instance. the hotkey then has to stay a no-op
        anchor := VD.getDesktopNumOfWindow('A')
        If anchor = -1
            Return
        target := anchor + (direct ? 1 : -1)
        ; hard boundaries like in resizeCycle: the first and the last desktop
        ; are the ends. VD.getRelativeDesktopNum() would wrap round instead,
        ; which is why the target is worked out here
        If target < 1 || target > VD.getCount()
            Return
        VD.MoveWindowToDesktopNum('A', target).follow()
    }
}

; joins the module registry: the statement runs while the includes are being
; processed, so the module is known before any hotkey can fire. the numpad
; hotkeys come right behind: they depend on the grid settings, which resolve
; only once the module is registered
App.register(WindowManager)
if !IsSet(AHK_WINDOW_ACTION_WORKER)
    WindowManager.registerNumpads()
