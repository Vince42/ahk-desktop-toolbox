#Requires AutoHotkey v2.0

; Independent preset lists. Legacy dimensions are read without being rewritten;
; only the settings dialog saves the new lists and startup mode.
class WindowSizePresets {
    static selected := ''
    static defaultWindows => '640x480, 640x800, 800x600, 800x1000, 1024x768, 1024x1280, '
        . '1280x720, 1280x960, 1600x900, 1600x1200, 1920x1080, 1920x1440'
    static defaultFractions => '25%, 50%, 75%'
    static configuration() {
        path := App.setting.filepath, section := App.setting.section
        legacy := IniRead(path, section, 'dimensions', '')
        pixels := fractions := ''
        for entry in StrSplit(legacy, ',') {
            entry := Trim(entry, ' `t')
            if entry = ''
                continue
            if InStr(entry, '%')
                fractions .= (fractions = '' ? '' : ', ') entry
            else
                pixels .= (pixels = '' ? '' : ', ') entry
        }
        return {window_sizes: IniRead(path, section, 'window_sizes', pixels != '' ? pixels : this.defaultWindows),
            screen_fractions: IniRead(path, section, 'screen_fractions', fractions != '' ? fractions : this.defaultFractions),
            dimension_mode: IniRead(path, section, 'dimension_mode', pixels = '' && fractions != '' ? 'screen' : 'window')}
    }
    static values() {
        values := this.configuration()
        if this.selected != ''
            values.dimension_mode := this.selected
        if !(values.dimension_mode ~= '^(window|screen)$')
            values.dimension_mode := 'window'
        return values
    }
    static entries(values) => values.dimension_mode = 'screen' ? values.screen_fractions : values.window_sizes
    static modeName(mode) => mode = 'screen' ? 'Screen fractions' : 'Window sizes'
    static signature(mode, entries, area) => mode '|' entries '|' (area.right - area.left) 'x' (area.bottom - area.top)
    static select(mode) {
        if !(mode ~= '^(window|screen)$')
            throw ValueError('Unknown window size mode.')
        this.selected := mode
        WindowManager.cycleState.Clear()
        return this.modeName(mode)
    }
    static toggle() {
        GridSelector.cancel()
        mode := this.values().dimension_mode = 'window' ? 'screen' : 'window'
        this.select(mode)
        if App.settingGui.ui && DllCall('IsWindowVisible', 'Ptr', App.settingGui.ui.Hwnd)
            this.chooseDraft(App.settingGui.ui, mode)
        SizeOverlay.show(GridSelector.foreground(), this.modeName(mode))
        return mode
    }
    static toggleShortcut(*) {
        this.toggle()
        KeyWait('NumpadDiv')
    }
    static loadSettings(ui) {
        values := this.values()
        ui['window_sizes'].Value := values.window_sizes
        ui['screen_fractions'].Value := values.screen_fractions
        this.chooseDraft(ui, values.dimension_mode)
    }
    static chooseDraft(ui, mode, *) {
        ui['dimension_mode'].Value := mode
        ui['sizeMode_window'].Value := mode = 'window'
        ui['sizeMode_screen'].Value := mode = 'screen'
    }
    static validList(entries, mode) {
        if Trim(entries) = ''
            return false
        for entry in StrSplit(entries, ',') {
            entry := Trim(entry, ' `t')
            if mode = 'window' {
                if !RegExMatch(entry, '^([1-9]\d*)\s*x\s*([1-9]\d*)$')
                    return false
            } else {
                if !InStr(entry, '%') || !RegExMatch(entry,
                    '^([1-9]\d*\s*%|[1-9]\d*\s*%?\s*x\s*[1-9]\d*\s*%?)$')
                    return false
            }
        }
        return true
    }
    static pixelLabel(w, h) {
        ; Exact dimension matches only; never infer a name from aspect ratio.
        ; Display names: dell.com/support/kbdoc/en-us/000134729
        ; WXGA variants: files.support.epson.com/docid/cpd4/cpd40425.pdf and
        ; vesa.org/wp-content/uploads/2010/12/DisplayPort-DevCon-Presentation-DP-1.2-Dec-2010-rev-2b.pdf
        static names := Map('640x480', 'VGA', '800x600', 'SVGA', '1024x768', 'XGA',
            '1280x768', 'WXGA', '1280x800', 'WXGA', '1280x1024', 'SXGA',
            '1400x1050', 'SXGA+', '1440x900', 'WXGA+', '1600x1200', 'UXGA',
            '1680x1050', 'WSXGA+', '1920x1080', 'Full HD', '1920x1200', 'WUXGA')
        key := w 'x' h
        return w ' × ' h (names.Has(key) ? ' (' names[key] ')' : '')
    }
    static resultLabel(preset, mode, actualWidth, actualHeight) {
        label := mode = 'screen' ? preset.label ' · ' preset.w ' × ' preset.h : this.pixelLabel(preset.w, preset.h)
        if Abs(actualWidth - preset.w) > WindowManager.dimensionTolerance
            || Abs(actualHeight - preset.h) > WindowManager.dimensionTolerance
            label .= ' · Actual: ' actualWidth ' × ' actualHeight
        return label
    }
}

; A small, non-activating panel on the target monitor. Every draw owns its
; resources so an interrupted older draw cannot overwrite newer feedback.
class SizeOverlay {
    static ui := 0
    static generation := 0
    static deadline := 0
    static guard := 0
    static lastText := ''
    static expiry := ObjBindMethod(this, 'checkExpiry')
    static hide(*) {
        this.generation++
        SetTimer(this.expiry, 0)
        this.guard := 0
        if this.ui
            this.ui.Destroy(), this.ui := 0
    }
    static show(hwnd, text, options := {}) {
        this.generation++
        ticket := this.generation
        timeout := options.HasProp('timeout') ? options.timeout : App.setting.cycle_dim_timeout
        if timeout <= 0 {
            this.hide()
            return false
        }
        area := options.HasProp('area') ? options.area : WindowManager.windowWorkArea(hwnd)
        size := Max(1, App.setting.cycle_dim_size)
        w := Round(Max(1, Min(area.right - area.left - 24, 1200, Max(360, StrLen(text) * size * 0.65 + 40))))
        size := Min(size, w / Max(1, StrLen(text)) * 1.7)
        h := Ceil(size * 1.8 + 24)
        x := Round(area.left + (area.right - area.left - w) / 2), y := area.top + 24
        guard := options.HasProp('guard') ? options.guard
            : (*) => WinExist(hwnd) && GridSelector.foreground() = hwnd
        if !guard.Call()
            return false
        ui := Gui('-Caption +AlwaysOnTop +ToolWindow +E0x80000 +E0x20 +E0x08000000 -DPIScale')
        bitmap := CreateDIBSection(w, h), dc := CreateCompatibleDC(), old := SelectObject(dc, bitmap)
        graphic := Gdip_GraphicsFromHDC(dc)
        try {
            Gdip_GraphicsClear(graphic)
            GridOverlay.fill(graphic, {x: 0, y: 0, w: w, h: h}, '#15202BEF')
            GridOverlay.text(graphic, text, {x: 12, y: 0, w: w - 24, h: h},
                App.setting.cycle_dim_color, size, App.setting.cycle_dim_font, App.setting.cycle_dim_style)
            if ticket != this.generation || !guard.Call()
                return false
            UpdateLayeredWindow(ui.Hwnd, dc, x, y, w, h)
            previousCritical := Critical('On')
            try {
                if ticket != this.generation || !guard.Call()
                    return false
                previous := this.ui
                this.ui := ui, ui := 0
                this.guard := guard, this.deadline := A_TickCount + timeout
                this.lastText := text
                this.ui.Show('NA x' x ' y' y ' w' w ' h' h)
                if previous
                    previous.Destroy()
                SetTimer(this.expiry, 25)
            } finally {
                Critical(previousCritical)
            }
            return true
        } finally {
            Gdip_DeleteGraphics(graphic), SelectObject(dc, old), DeleteDC(dc), DeleteObject(bitmap)
            if ui
                ui.Destroy()
        }
    }
    static checkExpiry() {
        ticket := this.generation
        try expired := A_TickCount >= this.deadline || !IsObject(this.guard) || !this.guard.Call()
        catch
            expired := true
        if expired {
            previousCritical := Critical('On')
            try {
                if ticket = this.generation
                    this.hide()
            } finally {
                Critical(previousCritical)
            }
        }
    }
}
