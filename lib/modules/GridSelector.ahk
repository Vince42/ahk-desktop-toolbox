#Requires AutoHotkey v2.0

; Geometry and input are independent of hooks, windows and the overlay.
class GridLayout {
    static parse(matrix) {
        if !RegExMatch(matrix, '^([1-9]\d?)x([1-9]\d?)$', &parts)
            throw ValueError('Use columns x rows, for example 3x3 or 5x4.')
        columns := Integer(parts[1]), rows := Integer(parts[2])
        if columns * rows > 99
            throw ValueError('A grid can contain at most 99 cells.')
        return {columns: columns, rows: rows, count: columns * rows,
            digits: columns > 3 || rows > 3 ? 2 : 1}
    }
    static build(matrix, area, margins := {}) {
        size := this.parse(matrix)
        left := area.left + (margins.HasProp('grid_margin_left') ? margins.grid_margin_left : 0)
        top := area.top + (margins.HasProp('grid_margin_top') ? margins.grid_margin_top : 0)
        right := area.right - (margins.HasProp('grid_margin_right') ? margins.grid_margin_right : 0)
        bottom := area.bottom - (margins.HasProp('grid_margin_bottom') ? margins.grid_margin_bottom : 0)
        if right - left < size.columns || bottom - top < size.rows
            throw ValueError('The margins leave less than one pixel per cell.')
        cells := Map()
        Loop size.rows {
            row := A_Index
            y1 := top + Round((size.rows - row) * (bottom - top) / size.rows)
            y2 := top + Round((size.rows - row + 1) * (bottom - top) / size.rows)
            Loop size.columns {
                column := A_Index
                x1 := left + Round((column - 1) * (right - left) / size.columns)
                x2 := left + Round(column * (right - left) / size.columns)
                cells[(row - 1) * size.columns + column] := {x: x1, y: y1, w: x2 - x1, h: y2 - y1}
            }
        }
        return {info: cells, workArea: {left: left, top: top, right: right, bottom: bottom},
            monitorArea: area, dimension: {h: size.columns, v: size.rows}, digits: size.digits,
            count: size.count, matrix: matrix, warning: ''}
    }
    static span(layout, first, last) {
        a := layout.info[first], b := layout.info[last]
        return {left: Min(a.x, b.x), top: Min(a.y, b.y),
            right: Max(a.x + a.w, b.x + b.w), bottom: Max(a.y + a.h, b.y + b.h)}
    }
    static label(id, digits, pattern := '#') {
        code := Format('{:0' digits '}', id)
        return InStr(pattern, '#') ? RegExReplace(pattern, '#+', code) : pattern ' ' code
    }
    static monitor(hwnd := 0) {
        if hwnd && WindowManager.getActualWindowRect(&x1, &y1, &x2, &y2, hwnd) {
            ; A one-pixel rectangle at the window centre, nearest monitor fallback.
            x := (x1 + x2) // 2, y := (y1 + y2) // 2
            rect := Buffer(16, 0)
            NumPut('Int', x, 'Int', y, 'Int', x + 1, 'Int', y + 1, rect)
            monitor := DllCall('MonitorFromRect', 'Ptr', rect, 'UInt', 2, 'Ptr')
            info := Buffer(40, 0), NumPut('UInt', 40, info)
            if DllCall('GetMonitorInfoW', 'Ptr', monitor, 'Ptr', info)
                return {left: NumGet(info, 20, 'Int'), top: NumGet(info, 24, 'Int'),
                    right: NumGet(info, 28, 'Int'), bottom: NumGet(info, 32, 'Int')}
        }
        MonitorGetWorkArea(, &left, &top, &right, &bottom)
        return {left: left, top: top, right: right, bottom: bottom}
    }
    static displaySignature() {
        signature := MonitorGetCount() ':' MonitorGetPrimary()
        Loop MonitorGetCount() {
            MonitorGet(A_Index, &l, &t, &r, &b)
            signature .= ':' l ',' t ',' r ',' b
            MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
            signature .= ':' l ',' t ',' r ',' b
        }
        return signature
    }
}

class GridInput {
    __New(count, digits, action := 'move') {
        this.count := count, this.digits := digits, this.action := action
        this.buffer := '', this.error := '', this.first := 0
    }
    limit => this.digits * (this.action = 'fit' ? 2 : 1)
    ready => !this.error && StrLen(this.buffer) = this.limit
    prefix => SubStr(this.buffer, this.action = 'fit' && this.first
        && StrLen(this.buffer) >= this.digits ? this.digits + 1 : 1)
    digit(value) {
        if !(value ~= '^\d$') || this.error || StrLen(this.buffer) >= this.limit
            return false
        this.buffer .= value
        this.examine()
        return true
    }
    backspace() {
        this.buffer := SubStr(this.buffer, 1, Max(0, StrLen(this.buffer) - 1))
        this.examine()
    }
    examine() {
        this.error := '', this.first := 0
        Loop StrLen(this.buffer) // this.digits {
            id := Integer(SubStr(this.buffer, (A_Index - 1) * this.digits + 1, this.digits))
            if id < 1 || id > this.count {
                this.error := 'No such cell. Use NumpadDecimal to correct the code.'
                return
            }
            if A_Index = 1
                this.first := id
        }
    }
    last => Integer(SubStr(this.buffer, StrLen(this.buffer) - this.digits + 1))
    status {
        get {
            if this.error
                return this.buffer '  |  ' this.error
            pending := this.buffer
            Loop this.limit - StrLen(this.buffer)
                pending .= '_'
            if this.action = 'fit'
                pending := SubStr(pending, 1, this.digits) '  ' SubStr(pending, this.digits + 1)
            return (this.action = 'fit' ? 'Fit: ' : 'Move: ') pending
                . '  |  Hold Win' (this.action = 'fit' ? ' + Ctrl' : '')
                . '  |  Decimal: undo  |  Esc: cancel'
        }
    }
}

class GridSelector {
    static active := 0
    static registered := false
    static revision := 0
    static pending := 0
    static painting := false
    static optionsCache := 0
    static down := Map()
    static scanDigits := Map(0x052, 0, 0x04F, 1, 0x050, 2, 0x051, 3, 0x04B, 4,
        0x04C, 5, 0x04D, 6, 0x047, 7, 0x048, 8, 0x049, 9)
    static handlers {
        get {
            if !this.HasOwnProp('_handlers')
                this._handlers := {watch: ObjBindMethod(this, 'watch'), paint: ObjBindMethod(this, 'paint')}
            return this._handlers
        }
    }
    static register() {
        if this.registered
            return
        this.options() ; Warm the INI cache before the first physical gesture.
        this.registered := true
        for sc, digit in this.scanDigits {
            key := Format('sc{:03X}', sc)
            Hotkey('$#' key, ObjBindMethod(this, 'digit', 'move', digit, sc, true))
            Hotkey('$^#' key, ObjBindMethod(this, 'digit', 'fit', digit, sc, true))
            Hotkey('~*' key ' up', ObjBindMethod(this, 'release', sc))
        }
        Hotkey('$#sc037', ObjBindMethod(this, 'toggle', 'move'))
        Hotkey('$^#sc037', ObjBindMethod(this, 'toggle', 'fit'))
        Hotkey('~*sc037 up', ObjBindMethod(this, 'release', 0x037))
        HotIf((*) => !!this.active)
        Hotkey('$*Esc', (*) => this.cancel())
        Hotkey('$*sc053', (*) => this.undo())
        for key in ['LButton', 'RButton', 'MButton', 'XButton1', 'XButton2', 'WheelUp', 'WheelDown', 'WheelLeft', 'WheelRight']
            Hotkey('~*' key, (*) => this.cancel())
        HotIf()
        OnError((*) => (this.cancel(), 0))
        OnExit((*) => GridOverlay.destroy())
    }
    static settingsStamp() {
        path := App.setting.filepath
        data := Buffer(36, 0)
        ; FILETIME retains sub-second changes, including same-length INI edits.
        return A_WorkingDir '|' path '|'
            . (DllCall('GetFileAttributesExW', 'Str', path, 'Int', 0, 'Ptr', data)
                ? NumGet(data, 20, 'Int64') ':' NumGet(data, 28, 'UInt') ':' NumGet(data, 32, 'UInt')
                : 'missing')
    }
    static invalidateSettings() => this.optionsCache := 0
    static options() {
        stamp := this.settingsStamp()
        if !this.optionsCache || this.optionsCache.stamp != stamp {
            values := {}
            for descriptor in WindowManager.settings.list
                values.%descriptor.name% := App.setting.%descriptor.name%
            values.slice_matrix := IniRead(App.setting.filepath, App.setting.section, 'slice_matrix', '3x3')
            this.optionsCache := {stamp: stamp, values: values}
        }
        ; Preview overrides must never mutate the cached configuration.
        return this.optionsCache.values.Clone()
    }
    static signature(values) {
        signature := ''
        for descriptor in WindowManager.settings.list
            if descriptor.HasProp('preview')
                signature .= '|' values.%descriptor.name%
        return signature
    }
    static layout(values, hwnd := 0) {
        warning := ''
        try GridLayout.parse(values.slice_matrix)
        catch ValueError
            warning := 'Invalid saved grid. Using 3x3; settings have not been changed.'
        layout := GridLayout.build(warning ? '3x3' : values.slice_matrix, GridLayout.monitor(hwnd), values)
        layout.warning := warning
        return layout
    }
    static foreground() {
        hwnd := DllCall('GetForegroundWindow', 'Ptr')
        return hwnd ? DllCall('GetAncestor', 'Ptr', hwnd, 'UInt', 2, 'Ptr') : 0
    }
    static validModifiers(action) {
        return (GetKeyState('LWin', 'P') || GetKeyState('RWin', 'P'))
            && !!GetKeyState('Ctrl', 'P') = (action = 'fit')
            && !GetKeyState('Alt', 'P') && !GetKeyState('Shift', 'P')
    }
    static current(session) => IsObject(session) && IsObject(this.active) && this.active.id = session.id
    static begin(action, show := true, dispatched := false) {
        released := !this.validModifiers(action)
        if WindowManager.actionBusy || (released && (!dispatched || action != 'move'))
            return false
        hwnd := this.foreground()
        if !hwnd
            return false
        try {
            if WinGetClass(hwnd) ~= '^(Progman|WorkerW|Shell_TrayWnd|Shell_SecondaryTrayWnd)$'
                return false
            this.cancel()
            values := this.options(), layout := this.layout(values, hwnd)
            if released && layout.digits != 1
                return false
            session := {id: this.revision, hwnd: hwnd, pid: WinGetPID(hwnd), className: WinGetClass(hwnd),
                values: values, layout: layout, configStamp: this.settingsStamp(),
                displays: GridLayout.displaySignature(), nextLayoutCheck: A_TickCount + 250,
                input: GridInput(layout.count, layout.digits, action),
                completedMoveChord: dispatched && action = 'move' && layout.digits = 1}
            this.active := session
            observer := InputHook('L0 V I1')
            observer.KeyOpt('{All}', 'N')
            observer.OnKeyDown := ObjBindMethod(this, 'otherKey')
            observer.OnKeyUp := ObjBindMethod(this, 'keyUp')
            session.observer := observer
            observer.Start()
            SetTimer(this.handlers.watch, 25)
            if show
                this.schedule(session)
            return this.current(session)
        } catch Error as err {
            this.cancel()
            this.feedback(err)
            return false
        }
    }
    static digit(action, digit, sc, dispatched := false, *) {
        if this.down.Has(sc)
            return
        this.down[sc] := true
        try {
            if this.active && this.active.input.action != action
                this.cancel()
            if !this.active && !this.begin(action, false, dispatched)
                return
            session := this.active
            completed := dispatched && action = 'move' && session.input.digits = 1
            if !this.validSession(true, session, completed) {
                this.cancel()
                return
            }
            session.input.digit(digit '')
            if completed
                session.completedMoveChord := true
            if !this.current(session)
                return
            ; The native action precedes all GDI work, including the first frame.
            if session.input.ready
                this.commit(session)
            else
                this.schedule(session)
        } catch Error as err {
            this.cancel()
            this.feedback(err)
        }
    }
    static feedback(err) {
        ToolTip(err.Message)
        SetTimer((*) => ToolTip(), -3000)
    }
    static release(sc, *) {
        if this.down.Has(sc)
            this.down.Delete(sc)
    }
    static toggle(action, *) {
        if this.down.Has(0x037)
            return
        this.down[0x037] := true
        if this.active
            this.cancel()
        else
            this.begin(action)
    }
    static undo() {
        session := this.active
        if this.current(session) {
            session.input.backspace()
            this.schedule(session)
        }
    }
    static ownsObserver(observer, session := 0) {
        if !IsObject(session)
            session := this.active
        return this.current(session) && session.HasProp('observer')
            && ObjPtr(session.observer) = ObjPtr(observer)
    }
    static otherKey(observer, vk, sc) {
        session := this.active
        if !this.ownsObserver(observer, session) || this.scanDigits.Has(sc) || sc = 0x037 || sc = 0x053 || vk = 0x1B
            return
        if (vk = 0x5B || vk = 0x5C || vk = 0xA2 || vk = 0xA3)
            && this.validModifiers(session.input.action)
            return
        if this.current(session)
            this.cancel()
    }
    static keyUp(observer, vk, sc) {
        ; Global scan-code up hotkeys own debounce. A stopped observer must
        ; neither release a newer key press nor cancel the next gesture.
        session := this.active
        if this.ownsObserver(observer, session) && !this.validModifiers(session.input.action) && this.current(session)
            this.cancel()
    }
    static validSession(checkLayout := true, session := 0, completed := false) {
        if !IsObject(session)
            session := this.active
        if !this.current(session) || (!completed && !this.validModifiers(session.input.action))
            || this.foreground() != session.hwnd
            return false
        try {
            if WinGetPID(session.hwnd) != session.pid || WinGetClass(session.hwnd) != session.className
                return false
            if checkLayout {
                session.nextLayoutCheck := A_TickCount + 250
                return this.settingsStamp() = session.configStamp
                    && GridLayout.displaySignature() = session.displays
            }
            return true
        } catch TargetError {
            return false
        }
    }
    static watch() {
        session := this.active
        try {
            if !IsObject(session) || !this.validSession(A_TickCount >= session.nextLayoutCheck, session)
                this.cancel()
        } catch Error as err {
            this.cancel()
            this.feedback(err)
        }
    }
    static cancel(hide := true) {
        session := this.active
        this.active := 0
        this.revision++
        this.pending := 0
        SetTimer(this.handlers.watch, 0)
        SetTimer(this.handlers.paint, 0)
        try {
            if IsObject(session) && session.HasProp('observer')
                session.observer.Stop()
        } finally {
            if hide
                GridOverlay.hide()
        }
    }
    static schedule(session, kind := 'input', message := '', target := 0) {
        if kind = 'input' && !this.current(session)
            return
        this.revision++
        frame := {token: this.revision, session: session, kind: kind, input: session.input.Clone(),
            message: message, target: target,
            deadline: kind = 'input' ? 0 : A_TickCount + Max(0, session.values.slice_show_timeout)}
        this.pending := frame
        SetTimer(this.handlers.paint, -1)
    }
    static frameAlive(frame) {
        if frame.token != this.revision || this.foreground() != frame.session.hwnd
            return false
        if frame.kind = 'input'
            return this.current(frame.session) && this.validModifiers(frame.session.input.action)
        return !this.active && A_TickCount < frame.deadline && WinExist(frame.session.hwnd)
    }
    static paint() {
        if this.painting
            return
        frame := this.pending
        this.pending := 0
        if !IsObject(frame)
            return
        this.painting := true
        try {
            if this.frameAlive(frame)
                this.render(frame)
        } catch Error as err {
            if frame.token = this.revision
                this.cancel()
            this.feedback(err)
        } finally {
            this.painting := false
            if this.pending
                SetTimer(this.handlers.paint, -1)
        }
    }
    static render(frame) {
        lease := {guard: ObjBindMethod(this, 'frameAlive', frame), deadline: frame.deadline,
            target: frame.session.hwnd}
        GridOverlay.render(frame.session.layout, frame.input, frame.session.values,
            frame.message, frame.target, lease)
    }
    static commit(session := 0) {
        if !IsObject(session)
            session := this.active
        completed := IsObject(session) && session.HasProp('completedMoveChord') && session.completedMoveChord
        if !this.validSession(true, session, completed) || !session.input.ready {
            this.cancel()
            return
        }
        rect := GridLayout.span(session.layout, session.input.first, session.input.last)
        area := session.layout.workArea
        this.cancel()
        ticket := this.revision
        if session.input.action = 'move'
            succeeded := WindowManager.windowAction('gridPositionTarget', session.hwnd,
                rect.left, rect.top, rect.right, rect.bottom, area.left, area.top, area.right, area.bottom)
        else
            succeeded := WindowManager.windowAction('gridFitTarget', session.hwnd, rect.left, rect.top, rect.right, rect.bottom)
        if ticket != this.revision || !succeeded || this.foreground() != session.hwnd
            return
        if !WindowManager.winGetPosEx(&coords, session.hwnd)
            return
        actual := {left: coords.visible.x, top: coords.visible.y,
            right: coords.visible.x + coords.visible.w, bottom: coords.visible.y + coords.visible.h}
        message := session.input.action = 'move' ? 'Window positioned' : 'Window fitted'
        if session.input.action = 'fit' && (Abs(actual.left - rect.left) > 2 || Abs(actual.top - rect.top) > 2
            || Abs(actual.right - rect.right) > 2 || Abs(actual.bottom - rect.bottom) > 2)
            message := 'The application limits the window size; showing the actual result'
        this.schedule(session, 'result', message, actual)
    }
    static preview(values) {
        this.cancel()
        hwnd := this.foreground()
        layout := this.layout(values, hwnd)
        session := {hwnd: hwnd, layout: layout, values: values, input: GridInput(layout.count, layout.digits)}
        this.schedule(session, 'preview', 'Grid preview')
    }
}

; A separate, click-through surface follows the selected monitor, including
; negative coordinates. It never activates a window or releases modifiers.
class GridOverlay {
    static selectionColor := 'orange'
    static resultColor := 'darkgreen'
    static ui := 0
    static hdc := 0
    static graphic := 0
    static generation := 0
    static lease := 0
    static expiry := ObjBindMethod(this, 'checkExpiry')
    static hide() {
        this.generation++
        this.lease := 0
        SetTimer(this.expiry, 0)
        if this.ui
            this.ui.Hide()
    }
    static destroy(*) {
        this.hide()
        if this.graphic {
            Gdip_DeleteGraphics(this.graphic)
            SelectObject(this.hdc, this.obm)
            DeleteObject(this.hbm)
            DeleteDC(this.hdc)
            this.graphic := this.hdc := 0
        }
        if this.ui
            this.ui.Destroy(), this.ui := 0
    }
    static prepare(area) {
        w := area.right - area.left, h := area.bottom - area.top
        if this.ui && (this.w != w || this.h != h)
            this.destroy()
        if !this.ui {
            this.ui := Gui('-Caption +AlwaysOnTop +ToolWindow +E0x80000 +E0x20 +E0x08000000 -DPIScale')
            this.w := w, this.h := h
            this.hbm := CreateDIBSection(w, h), this.hdc := CreateCompatibleDC()
            this.obm := SelectObject(this.hdc, this.hbm)
            this.graphic := Gdip_GraphicsFromHDC(this.hdc)
        }
        Gdip_GraphicsClear(this.graphic)
    }
    static fill(graphic, rect, color) {
        brush := Gdip_BrushCreateSolid('0x' App.colors.examine(color))
        try Gdip_FillRectangle(graphic, brush, rect.x, rect.y, rect.w, rect.h)
        finally Gdip_DeleteBrush(brush)
    }
    static outline(graphic, rect, color, width := 2) {
        width := Max(1, Min(width, rect.w, rect.h))
        this.fill(graphic, {x: rect.x, y: rect.y, w: rect.w, h: width}, color)
        this.fill(graphic, {x: rect.x, y: rect.y + rect.h - width, w: rect.w, h: width}, color)
        this.fill(graphic, {x: rect.x, y: rect.y, w: width, h: rect.h}, color)
        this.fill(graphic, {x: rect.x + rect.w - width, y: rect.y, w: width, h: rect.h}, color)
    }
    static text(graphic, value, rect, color, size, font := 'arial', style := 'Bold') {
        face := App.draw.fontFace(font, App.draw.fontStyleFlags(style))
        if !face.family
            face := App.draw.fontFace('arial', App.draw.fontStyleFlags(style))
        size := Max(1, size)
        hFont := Gdip_FontCreate(face.family, size, face.flags)
        format := Gdip_StringFormatCreate(0x4000)
        brush := Gdip_BrushCreateSolid('0x' App.colors.examine(color))
        try {
            Gdip_SetStringFormatAlign(format, 1)
            Gdip_SetTextRenderingHint(graphic, 4)
            box := ''
            CreateRectF(&box, rect.x, rect.y + Max(0, (rect.h - size * 1.5) / 2), rect.w, rect.h)
            Gdip_DrawString(graphic, value '', hFont, format, brush, &box)
        } finally {
            Gdip_DeleteBrush(brush), Gdip_DeleteStringFormat(format), Gdip_DeleteFont(hFont)
        }
    }
    ; Both the desktop and the embedded preview use these exact cell labels
    ; and line styles. No cell or selected rectangle has a background fill.
    static drawGrid(graphic, layout, input, values, guard := 0, scale := 1) {
        area := layout.monitorArea
        for id, cell in layout.info {
            if IsObject(guard) && !guard.Call()
                return false
            rect := {x: cell.x - area.left, y: cell.y - area.top, w: cell.w, h: cell.h}
            code := GridLayout.label(id, layout.digits)
            matches := input.prefix = '' || SubStr(code, 1, StrLen(input.prefix)) = input.prefix
            if values.show_slice_border
                this.outline(graphic, rect, values.slice_border_color, Max(1, values.slice_border_width))
            if (input.action = 'fit' && input.first = id) || (input.prefix != '' && matches)
                this.outline(graphic, rect, this.selectionColor, Max(1, 4 * scale))
            label := GridLayout.label(id, layout.digits, values.slice_num_pattern)
            size := Min(values.slice_num_size, cell.h / 3, cell.w / Max(2, StrLen(label)))
            this.text(graphic, label, rect, matches ? values.slice_num_color : '#AAAAAA80',
                size, values.slice_num_font, values.slice_num_style)
        }
        return true
    }
    static render(layout, input, values, status := '', target := 0, lease := 0) {
        area := layout.monitorArea
        this.prepare(area)
        generation := this.generation
        guard := (*) => generation = this.generation && (!IsObject(lease) || lease.guard.Call())
        if !guard.Call()
            return false
        ; A one-digit Move completes before its first input frame. Keep the
        ; numbered grid in Move feedback so it is visible even for a quick tap.
        ; Clear the input prefix to avoid orange selection marks after success.
        if target && input.action = 'move'
            if !this.drawGrid(this.graphic, layout, GridInput(layout.count, layout.digits), values, guard)
                return false
        if target {
            this.outline(this.graphic, {x: target.left - area.left, y: target.top - area.top,
                w: target.right - target.left, h: target.bottom - target.top}, this.resultColor, 4)
        } else {
            if !this.drawGrid(this.graphic, layout, input, values, guard)
                return false
            message := layout.warning ? layout.warning : (status ? status : input.status)
            panel := {x: 8, y: 8, w: Min(this.w - 16, 1000), h: 44}
            this.fill(this.graphic, panel, '#15202BEF')
            this.text(this.graphic, message, panel, 'white', Min(18, panel.w / Max(1, StrLen(message)) * 1.6))
            footer := {x: Max(8, (this.w - 620) / 2), y: this.h - 52, w: Min(this.w - 16, 620), h: 40}
            this.fill(this.graphic, footer, '#15202BEF')
            this.text(this.graphic, 'Win + ScrollLock: Settings', footer, 'white', 18)
        }
        if generation != this.generation || (IsObject(lease) && !lease.guard.Call())
            return false
        UpdateLayeredWindow(this.ui.Hwnd, this.hdc, area.left, area.top, this.w, this.h)
        ; Only publication is atomic. Pixel drawing remains interruptible so
        ; another numpad gesture can move its window before this frame ends.
        previousCritical := Critical('On')
        try {
            if generation != this.generation || (IsObject(lease) && !lease.guard.Call())
                return false
            this.lease := lease
            this.generation++
            if IsObject(lease) {
                this.deadline := lease.deadline, this.target := lease.target
                SetTimer(this.expiry, 25)
            }
            this.ui.Show('NA x' area.left ' y' area.top ' w' this.w ' h' this.h)
            return true
        } finally {
            Critical(previousCritical)
        }
    }
    static expire(timeout, hwnd) {
        this.lease := 0
        this.deadline := A_TickCount + Max(0, timeout), this.target := hwnd
        if timeout <= 0
            this.hide()
        else
            SetTimer(this.expiry, 25)
    }
    static checkExpiry() {
        generation := this.generation
        lease := this.lease
        try {
            if IsObject(lease)
                expired := !lease.guard.Call() || (lease.deadline && A_TickCount >= lease.deadline)
            else
                expired := A_TickCount >= this.deadline || !WinActive(this.target)
        } catch {
            expired := true
        }
        if expired {
            previousCritical := Critical('On')
            try {
                if generation = this.generation
                    this.hide()
            } finally {
                Critical(previousCritical)
            }
        }
    }
}

; The embedded editor changes only the settings draft. It uses the desktop
; renderer for cell numbers and frames, including configured margins/fonts.
class GridSettingsEditor {
    static ui := 0
    static bitmap := 0
    static syncing := false
    static width := 440
    static height := 204
    static build(owner) {
        this.close()
        this.ui := owner
        this.picture := owner.AddPicture('w' this.width ' h' this.height ' vgridPreview')
        this.picture.GetPos(&x, &y)
        this.x := x, this.y := y
        side := x + this.width + 20
        owner.AddText('x' side ' y' y ' w100 h22 +0x200', 'Columns')
        this.columns := owner.AddEdit('x' (side + 112) ' y' y ' w80 h22 Number vgridColumns')
        this.columnSpinner := owner.AddUpDown('Range1-99', 3)
        owner.AddText('x' side ' y' (y + 32) ' w100 h22 +0x200', 'Rows')
        this.rows := owner.AddEdit('x' (side + 112) ' y' (y + 32) ' w80 h22 Number vgridRows')
        this.rowSpinner := owner.AddUpDown('Range1-99', 3)
        this.destination := owner.AddEdit('x' side ' y' (y + 68) ' w80 h24 ReadOnly Center vslice_matrix')
        owner.AddButton('x' (side + 94) ' y' (y + 68) ' w130 h24', 'Reset to 3x3')
            .OnEvent('Click', (*) => this.reset())
        this.summary := owner.AddText('x' side ' y' (y + 108) ' w280 h46')
        owner.AddText('x' side ' y' (y + 162) ' w280 h18 cFFA500', 'Orange: selection frame')
        owner.AddText('x' side ' y' (y + 184) ' w280 h18 c006400', 'Dark green: completed window')
        this.help := owner.AddText('x' x ' y' (y + 214) ' w740 h28')
        this.columns.OnEvent('Change', (*) => this.update())
        this.rows.OnEvent('Change', (*) => this.update())
    }
    static load(values) {
        this.syncing := true
        try {
            if RegExMatch(values.slice_matrix, '^([1-9]\d?)x([1-9]\d?)$', &axes)
                this.columns.Value := axes[1], this.rows.Value := axes[2]
            else
                this.columns.Value := 3, this.rows.Value := 3
        } finally {
            this.syncing := false
        }
        App.settingGui.preview(WindowManager)
    }
    static update() {
        if this.syncing || App.settingGui.updateDialog || !this.ui
            return
        this.destination.Value := this.columns.Value 'x' this.rows.Value
        App.settingGui.preview(WindowManager)
    }
    static invalidate(message := '') {
        if !this.ui
            return
        if message = '' {
            try GridLayout.parse(this.destination.Value)
            catch ValueError as err
                message := err.Message
        }
        this.summary.Text := message
        this.help.Text := ''
        this.picture.Value := ''
        if this.bitmap
            DeleteObject(this.bitmap), this.bitmap := 0
    }
    static refresh(values) {
        if !this.ui
            return
        size := GridLayout.parse(values.slice_matrix)
        this.summary.Text := size.columns ' columns × ' size.rows ' rows = ' size.count ' cells.`n'
            . (size.digits = 1 ? 'Single-digit numpad controls.' : 'Two-digit cell codes.')
        this.help.Text := 'Move: Win + ' GridLayout.label(1, size.digits) '.  Fit: Win + Ctrl + '
            . GridLayout.label(1, size.digits) ' ' GridLayout.label(size.count, size.digits) ' to fit the whole grid.'
            . '  All digits on the numpad; hold the modifiers.'
        area := GridLayout.monitor()
        scale := Min((this.width - 8) / (area.right - area.left), (this.height - 8) / (area.bottom - area.top))
        dx := (this.width - (area.right - area.left) * scale) / 2
        dy := (this.height - (area.bottom - area.top) * scale) / 2
        margins := {grid_margin_left: dx + values.grid_margin_left * scale,
            grid_margin_right: dx + values.grid_margin_right * scale,
            grid_margin_top: dy + values.grid_margin_top * scale,
            grid_margin_bottom: dy + values.grid_margin_bottom * scale}
        try layout := GridLayout.build(values.slice_matrix,
            {left: 0, top: 0, right: this.width, bottom: this.height}, margins)
        catch ValueError as err {
            this.invalidate(err.Message)
            return
        }
        scaled := values.Clone()
        scaled.slice_num_size := Max(12, values.slice_num_size * scale)
        scaled.slice_border_width := Max(1, values.slice_border_width * scale)
        input := GridInput(size.count, size.digits, 'fit')
        for digit in StrSplit(GridLayout.label(1, size.digits))
            input.digit(digit)
        bitmap := CreateDIBSection(this.width, this.height), dc := CreateCompatibleDC(), old := SelectObject(dc, bitmap)
        graphic := Gdip_GraphicsFromHDC(dc)
        try {
            try {
                GridOverlay.fill(graphic, {x: 0, y: 0, w: this.width, h: this.height}, '#F4F4F4')
                GridOverlay.drawGrid(graphic, layout, input, scaled, 0, Max(0.5, scale))
                if size.count > 1
                    GridOverlay.outline(graphic, layout.info[size.count], GridOverlay.resultColor, 2)
            } finally {
                Gdip_DeleteGraphics(graphic), SelectObject(dc, old), DeleteDC(dc)
            }
            this.picture.Value := 'HBITMAP:*' bitmap
            previous := this.bitmap
            this.bitmap := bitmap, bitmap := 0
            if previous
                DeleteObject(previous)
        } finally {
            if bitmap
                DeleteObject(bitmap)
        }
    }
    static reset() {
        this.syncing := true
        try this.columns.Value := 3, this.rows.Value := 3
        finally this.syncing := false
        this.update()
    }
    static close() {
        this.ui := 0
        if this.bitmap
            DeleteObject(this.bitmap), this.bitmap := 0
    }
}
