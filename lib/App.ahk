#Include WindowsGraphics.ahk
class App {
    ; the modules that registered themselves, in registration order. a module
    ; file ends with App.register(TheModule): the statement runs while the
    ; includes are being processed, so every included module is on the list
    ; before any hotkey can fire, and commenting out a module's #Include
    ; removes its functionality, its settings and its settings tab in one
    ; stroke. the settings dialog is generated from this registry, which is
    ; why it is no longer built here: settingGui.show() builds it lazily,
    ; once every module had its chance to join
    static modules := []
    static __New() {
        ; enable the utils for later use
        App.utils.enable()
        ; the core's own settings live under the first tab
        App.register(App)
    }
    static register(module) => this.modules.Push(module)
    ; optional machine-local runtime root, separate from user settings.
    ; resolving beside the core also covers short-lived elevated workers.
    static runtimeDirectory {
        get {
            path := EnvGet('AUTOHOTKEY_RUNTIME_DIR')
            SplitPath(A_LineFile, , &coreDir)
            config := coreDir '\..\runtime.local'
            if path = '' && FileExist(config)
                path := Trim(FileRead(config, 'UTF-8'), ' `t`r`n')
            if path = ''
                path := A_Temp
            if !DirExist(path)
                DirCreate(path)
            return path
        }
    }
    static powerShellExecutable() {
        path := EnvGet('ProgramFiles') '\PowerShell\7\pwsh.exe'
        if !FileExist(path) {
            buffer := Buffer(65536, 0)
            if !DllCall('SearchPathW', 'Ptr', 0, 'Str', 'pwsh.exe', 'Ptr', 0,
                'UInt', 32768, 'Ptr', buffer, 'Ptr', 0)
                throw Error('PowerShell 7 or newer is required.')
            path := StrGet(buffer, 'UTF-16')
        }
        if VerCompare(FileGetVersion(path), '7.0') < 0
            throw Error('PowerShell 7 or newer is required.')
        return path
    }
    ; the settings that belong to the script itself instead of a module.
    ; every module follows this shape: a tab name and a list of descriptors,
    ; each carrying the ini name, the dialog label and control, the pattern a
    ; value must match and the default that steps in when it does not.
    ; control is one of: checkbox, edit, number, file (a read only path with
    ; a picker button, title and filter feed the FileSelect). a descriptor
    ; with preview: 1 feeds the module's settingsPreview() on every change,
    ; hidden: 1 keeps a setting out of the dialog (ini only), and
    ; newColumn: 1 starts the tab's second column at this descriptor.
    static settings => {
        tab: 'General',
        list: [
            { name: 'admin_run_check', label: 'Run as admin warning', control: 'checkbox',
                verify: 'i)^(1|0)$', value: true },
        ]
    }
    ; draw class => handles the gdip drawings in the screen
    class draw {
        ; define constants
        static timer := 0
        static timerFunc := ObjBindMethod(this, 'countdown')
        ; resolved faces, kept for the life of the process. a family stays valid
        ; only as long as the collection it came from, so both are held
        static fontCache := Map()
        ; resolves a font name and its style to a gdi+ family, without ever
        ; touching the installed font collection. asking
        ; GdipCreateFontFamilyFromName for a system font makes gdi+ enumerate
        ; every installed family, which can delay an overlay while the Windows
        ; font cache is cold.
        ; loading only the file the wanted cut really lives in, through a
        ; private collection, answers in milliseconds.
        ; the cut has to be chosen by file and not by style flag: a private
        ; collection does not merge several files into one styled family the way
        ; the installed one does, it simply keeps the face of the file it was
        ; given. measured with tahoma, where a family built from tahomabd.ttf
        ; answered with the bold metrics for every style asked of it.
        ; returns the family and the flags that are still left to apply
        static fontFace(name, flags) {
            key := StrLower(name) '|' flags
            if this.fontCache.Has(key)
                return this.fontCache[key]
            ; bold and italic live in their own file, underline and strikeout
            ; are drawn on top and stay flags
            fontFile := this.fontFile(name, flags & 3)
            family := collection := 0
            if fontFile {
                DllCall('gdiplus\GdipNewPrivateFontCollection', 'ptr*', &collection)
                DllCall('gdiplus\GdipPrivateAddFontFile', 'ptr', collection, 'wstr', fontFile)
                DllCall('gdiplus\GdipCreateFontFamilyFromName', 'wstr', name, 'ptr', collection, 'ptr*', &family)
            }
            ; no entry for that cut, or the file did not carry the family after
            ; all: fall back to the slow lookup, which is at least always right
            face := family
                ? { family: family, flags: flags & ~3, collection: collection }
                : { family: Gdip_FontFamilyCreate(name), flags: flags, collection: 0 }
            ; the fallback is cached under the name that was asked for, not only
            ; under arial. the settings dialog previews on every keystroke, so an
            ; unfinished name would otherwise walk the registry and build the
            ; installed collection again with every character typed
            if !face.family && StrLower(name) != 'arial'
                face := this.fontFace('arial', flags)
            this.fontCache[key] := face
            return face
        }
        ; the file one particular cut lives in, straight out of the registry
        static fontFile(name, face) {
            static roots := [
                'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts',
                'HKEY_CURRENT_USER\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
            ]
            wanted := name (face = 1 ? ' Bold' : face = 2 ? ' Italic' : face = 3 ? ' Bold Italic' : '')
            for root in roots {
                Loop Reg, root {
                    if A_LoopRegType = 'KEY'
                        continue
                    ; the entries read "Verdana Bold (TrueType)", and one file
                    ; carrying several families reads "Cambria & Cambria Math"
                    plain := RegExReplace(A_LoopRegName, '\s*\([^)]*\)$', '')
                    hit := false
                    for part in StrSplit(plain, ' & ')
                        if Trim(part) = wanted
                            hit := true
                    if !hit
                        continue
                    if !value := RegRead(root, A_LoopRegName, '')
                        continue
                    ; a bare file name lives in the windows font folder
                    path := InStr(value, '\') ? value : A_WinDir '\Fonts\' value
                    if FileExist(path)
                        return path
                }
            }
            return ''
        }
        ; the style flags gdi+ expects, the mapping Gdip_TextToGraphics uses
        static fontStyleFlags(style) {
            flags := 0
            for index, name in StrSplit('Regular|Bold|Italic|BoldItalic|Underline|Strikeout', '|')
                if RegExMatch(style, 'i)\b' name)
                    flags |= (name = 'Strikeout') ? 8 : (index - 1)
            return flags
        }
        ; prepare drawing objects
        static prepare(newLayer := 0) {
            if !newLayer && this.HasProp('layeredWnd')
                return
            this.layeredWnd := Gui("-Caption +E0x80000 +LastFound +AlwaysOnTop +ToolWindow +OwnDialogs")
            this.hbm := CreateDIBSection(A_ScreenWidth, A_ScreenHeight)
            this.hdc := CreateCompatibleDC()
            this.obm := SelectObject(this.hdc, this.hbm)
            this.graphic := Gdip_GraphicsFromHDC(this.hdc)
        }
        ; clear drawing
        static clear() {
            if this.HasProp('graphic') {
                Gdip_GraphicsClear(this.graphic)
                this.layeredWnd.Hide()
            }
        }
        ; show the drawing
        static show(options := {}) {
            UpdateLayeredWindow(this.layeredWnd.hwnd, this.hdc, 0, 0, A_ScreenWidth, A_ScreenHeight)
            this.layeredWnd.Show("NA x0 y0 w" A_ScreenWidth " h" A_ScreenHeight)
            this.timer := options.HasProp('timeout') ? options.timeout : 0
            if this.timer
                SetTimer(this.timerFunc, 10)
        }
        ; cowntdown to clear the drawing
        static countdown() {
            this.timer -= 10
            if this.timer <= 0 {
                SetTimer(this.timerFunc, 0)
                this.layeredWnd.Hide()
            }
        }
        ; draw text on the screen
        static text(options := {}) {
            this.prepare()
            if options.HasProp('clear') && options.clear
                this.clear()
            text := options.HasProp('text') ? options.text : Random(1, 100)
            x := options.HasProp('x') ? Round(options.x) : 0
            y := options.HasProp('y') ? Round(options.y) : 0
            w := options.HasProp('w') ? Round(options.w) : A_ScreenWidth - x
            h := options.HasProp('h') ? Round(options.h) : A_ScreenHeight - y

            color := options.HasProp('color') ? options.color : ''
            color := App.colors.examine(color)

            size := options.HasProp('size') ? options.size : 12
            style := options.HasProp('style') ? options.style : ''
            hCenter := options.HasProp('hCenter') && options.hCenter
            vCenter := options.HasProp('vCenter') && options.vCenter

            font := options.HasProp('font') ? options.font : 'arial'
            timeout := options.HasProp('timeout') ? options.timeout : 0

            ; drawn here instead of through Gdip_TextToGraphics, which resolves
            ; the font name itself and would drag in the whole installed font
            ; collection. the steps below are the ones it takes, only with a
            ; family that fontFamily() has already resolved cheaply
            face := this.fontFace(font, this.fontStyleFlags(style))
            hFamily := face.family
            hFont := Gdip_FontCreate(hFamily, size, face.flags)
            hFormat := Gdip_StringFormatCreate(0x4000)
            pBrush := Gdip_BrushCreateSolid('0x' color)
            if !(hFamily && hFont && hFormat && pBrush)
                return 0
            Gdip_SetStringFormatAlign(hFormat, hCenter ? 1 : 0)
            Gdip_SetTextRenderingHint(this.graphic, 4)
            rect := ''
            CreateRectF(&rect, x, y, w, h)
            if vCenter {
                measured := StrSplit(Gdip_MeasureString(this.graphic, '' . text, hFont, hFormat, &rect), '|')
                textHeight := Round(measured[4])
                CreateRectF(&rect, x, y + (h - textHeight) // 2, w, textHeight)
            }
            drawn := Gdip_DrawString(this.graphic, '' . text, hFont, hFormat, pBrush, &rect)
            Gdip_DeleteBrush(pBrush)
            Gdip_DeleteStringFormat(hFormat)
            Gdip_DeleteFont(hFont)
            return drawn
        }
        ; draw a line
        static line(options := {}) {
            this.prepare()
            if options.HasProp('clear') && options.clear
                this.clear()
            text := options.HasProp('text') ? options.text : Random(1, 100)

            x := options.HasProp('x') ? options.x : 0
            y := options.HasProp('y') ? options.y : 0
            w := options.HasProp('w') ? options.w : A_ScreenWidth
            h := options.HasProp('h') ? options.h : 2

            color := options.HasProp('color') ? options.color : ''
            color := App.colors.examine(color)

            brush := Gdip_BrushCreateSolid('0x' color)
            filled := Gdip_FillRectangle(this.graphic, brush, x, y, w, h)
            ; Gdip_FillRectangle does not take the brush over, and showGrid draws
            ; four of these per slice. without this the 3x3 grid leaked 36 native
            ; brushes per render
            Gdip_DeleteBrush(brush)
            return filled
        }
    }
    ; language class => manages the text displayed withing the dialogs (not yet implemented)
    class language {
    }
    ; setting class => helps with reading/writing of the default/local settings
    class setting {
        ; define constants
        static settingFileName => 'settings.ini'
        static settingFilePath => this.getPath()
        ; retain the modular branch's property names for existing callers
        static filename => this.settingFileName
        static filepath => this.settingFilePath
        static section => 'setting'
        ; the file path is part of the pattern, so it has to be anchored and the
        ; alternative must disappear when getPath() finds nothing. unanchored,
        ; an empty alternative matches every name, __Get then answers '' for
        ; every setting instead of falling back to its default, and the script
        ; dies while loading as soon as settings.ini is missing
        static ignoreProps => '^(defaultValues' (this.filepath ? '|\Q' this.filepath '\E' : '') ')$'
        ; every registered module's setting descriptors in one map, keyed by
        ; setting name. modules register while the script is still loading,
        ; so the catalog follows the registry instead of being built once:
        ; whenever a module has joined since the last lookup it is rebuilt
        ; from scratch.
        ; both live inside the method on purpose. as class properties they
        ; would travel through __Set and __Get like a setting does: the
        ; assignment in "static catalog := Map()" calls __Set, __Set asks
        ; __Get, __Get asks descriptorOf, and descriptorOf reads catalogued
        ; before its own initialiser has run, so the lookup recurses until the
        ; stack gives out. a static local is not a property and neither meta
        ; function ever sees it
        static descriptorOf(name) {
            static catalog := Map(), catalogued := -1
            if catalogued != App.modules.Length {
                catalog := Map()
                catalog.CaseSense := 'Off'
                for module in App.modules {
                    if !module.HasProp('settings')
                        continue
                    for descriptor in module.settings.list
                        catalog[descriptor.name] := descriptor
                }
                catalogued := App.modules.Length
            }
            return catalog.Get(name, 0)
        }
        ; looks for settings.ini (current directory / parent directory)
        static getPath() {
            if FileExist(this.filename)
                return this.filename
            if FileExist('..\' this.filename)
                return '..\' this.filename
            return this.settingFileName
        }
        ; returns a setting value
        static __Get(name, *) {
            if name ~= this.ignoreProps
                return ''
            userValue := IniRead(this.filepath, this.section, name, '')
            if !descriptor := this.descriptorOf(name)
                return userValue
            ; the verify pattern guarded the dialog only, so anything hand
            ; edited into settings.ini reached the calculations unchecked and a
            ; typo could stop the script from starting. a value that does not
            ; hold up falls back to the default, exactly like an absent one
            if userValue = '' || (descriptor.verify != '' && !(userValue ~= descriptor.verify))
                return descriptor.value
            return userValue
        }
        ; writes a setting value
        static __Set(name, params, value) {
            if name ~= this.ignoreProps
                return
            descriptor := this.descriptorOf(name)
            persistMissingDefault := descriptor && descriptor.HasProp('persistDefault') && descriptor.persistDefault
                && IniRead(this.filepath, this.section, name, '') = ''
            if this.__Get(name) != value || persistMissingDefault {
                try IniWrite(Trim(value), this.settingFilePath, this.section, name)
                catch OSError as err {
                    ; elevate access failures only, preserving literal values
                    if err.Number != 5
                        throw err
                    script := 'SetWorkingDir(' App.runAsAdmin.literal(A_WorkingDir) ')`n'
                        . 'IniWrite(' App.runAsAdmin.literal(Trim(value)) ', '
                        . App.runAsAdmin.literal(this.settingFilePath) ', '
                        . App.runAsAdmin.literal(this.section) ', '
                        . App.runAsAdmin.literal(name) ')'
                    App.runAsAdmin.ahkScript(script)
                }
            }
        }
        ; check if setting typed correctly
        static parse(ctrl) {
            value := ctrl.Value
            descriptor := this.descriptorOf(ctrl.Name)

            if !descriptor || descriptor.verify = ''
                return value

            if !(value ~= descriptor.verify) {
                ctrl.opt('BackgroundFF8080')
                ctrl.Redraw()
                return descriptor.value
            }

            ctrl.opt('Backgroundffffff')
            ctrl.Redraw()
            return value
        }
    }
    ; state class => short lived runtime values such as the last working
    ; directory or the last window position of a shell.
    ; these are session state and not configuration, so they live in environment
    ; variables of the running process and are never written to settings.ini.
    ; consequence: they are gone when the script is restarted or reloaded, which
    ; is intended. child processes inherit them, nothing else sees them.
    class state {
        ; keeps the variables apart from anything else in the environment
        static prefix => 'AHK_APP_'
        static __Get(name, *) => EnvGet(this.prefix name)
        static __Set(name, params, value) => EnvSet(this.prefix name, value)
    }
    ; setting Gui => generated from the module registry: one tab per module
    ; that declares settings, one row per descriptor, the control coming from
    ; the descriptor. adding a setting to a module's list is all it takes for
    ; the dialog, the loading and the saving to pick it up.
    class settingGui {
        static ui := 0
        static updateDialog := true
        ; the registered modules that bring settings, in registration order
        static tabbedModules() {
            modules := []
            for module in App.modules
                if module.HasProp('settings') && module.settings.list.Length
                    modules.Push(module)
            return modules
        }
        ; build the setting dialog from the module registry
        static build() {
            if this.ui
                return
            this.ui := Gui(, 'Settings')
            this.ui.MarginX := this.ui.MarginY := 10
            names := []
            for module in this.tabbedModules()
                names.Push(module.settings.tab)
            tabs := this.ui.AddTab3('vtabs', names)
            for module in this.tabbedModules() {
                tabs.UseTab(module.settings.tab)
                this.buildTab(module)
            }
            tabs.UseTab(0)
            tabs.GetPos(, , &w)
            this.ui.AddText('xm w' w ' h32 cRed vvalidationError')
            this.ui.AddButton('w' w ' vsaveSetting', 'Save settings (Ctrl + S)')
            this.ui['saveSetting'].OnEvent('Click', (*) => this.save())
            HotIfWinactive('ahk_id ' this.ui.Hwnd)
            Hotkey('^s', (*) => this.save())
            HotIfWinactive()
        }
        ; one tab, laid out exactly like the hand written dialog was: the
        ; first control falls into place below the tab bar on its own, every
        ; following row sits 30 below the one before, and a descriptor with
        ; newColumn starts the second column where it always stood
        static buildTab(module) {
            if module.HasMethod('buildSettingsTab') {
                module.buildSettingsTab(this)
                return
            }
            x := y := firstY := 0, previous := 0, chained := false
            for descriptor in module.settings.list {
                if descriptor.HasProp('hidden')
                    continue
                ; the hand written dialog only chained a row 30 below the one
                ; before once the flow had been broken by an edit sitting
                ; beside a label. a row following a lone checkbox fell into
                ; place on its own, 23 lower, and reproducing that is the
                ; difference between the same rhythm and a drifting one.
                ; the second column is anchored to the tab's own first row
                ; rather than to ym: this dialog is built once every module
                ; has registered, later than the hand written one was, and by
                ; then ym resolves against the window instead of the tab's
                ; display area, which put the whole column 17 pixels too high
                position := !previous ? ''
                    : descriptor.HasProp('newColumn') ? Format('xm+330 y{}', firstY + 25)
                    : (!chained && previous.control = 'checkbox') ? ''
                    : Format('x{} y{}', x, y + 30)
                ; once a row has been positioned by hand the flow is broken for
                ; good, so every later row chains, a checkbox row included.
                ; the hand written dialog behaved exactly like that: it let the
                ; leading checkboxes fall into place and never returned to the
                ; flow afterwards
                if position != ''
                    chained := true
                previous := descriptor
                lead := this.addRow(module, descriptor, position)
                ; a row that was placed by the flow has to be measured. one
                ; that was given a position is already known, and reading it
                ; back would round through the dpi scaling a second time: over
                ; a column of a dozen rows that creep added up to six pixels
                if position = ''
                    lead.GetPos(&x, &y)
                else if descriptor.HasProp('newColumn')
                    lead.GetPos(&x), y := firstY + 25
                else
                    y += 30
                if !firstY
                    firstY := y
            }
        }
        ; one label and control row, answers the leading control so the next
        ; row can chain off its position. the labels carry their own tab
        ; padding and the edits keep their default width, exactly as the hand
        ; written rows did
        static addRow(module, descriptor, position) {
            name := descriptor.name
            preview := descriptor.HasProp('preview') && descriptor.preview
            switch descriptor.control, 0 {
                case 'checkbox':
                    lead := this.ui.AddCheckbox(position ' v' name, descriptor.label)
                    if preview
                        lead.OnEvent('Click', (*) => this.preview(module))
                case 'file':
                    lead := this.ui.AddText(position, descriptor.label)
                    this.ui.AddEdit('x+5 Center v' name ' ReadOnly')
                    button := this.ui.AddButton('x+5', 'Choose')
                    button.OnEvent('Click', ObjBindMethod(this, 'pickFile', descriptor))
                case 'grid':
                    lead := this.ui.AddText(position, descriptor.label)
                    ctrl := this.ui.AddEdit('x+5 w65 Center v' name)
                    ctrl.OnEvent('Change', (*) => this.preview(module))
                    this.ui.AddButton('x+5 w55', 'Edit...').OnEvent('Click',
                        (*) => module.editGridSettings(this.ui, ctrl))
                default:                                ; edit and number
                    lead := this.ui.AddText(position, descriptor.label)
                    ctrl := this.ui.AddEdit('x+5 Center v' name (descriptor.control = 'number' ? ' Number' : ''))
                    if preview
                        ctrl.OnEvent('Change', (*) => this.preview(module))
            }
            return lead
        }
        ; the file picker behind a 'file' descriptor. a cancelled selection
        ; keeps the value that was there
        static pickFile(descriptor, *) {
            if path := FileSelect(, , descriptor.title, descriptor.filter)
                this.ui[descriptor.name].Value := path
        }
        ; live preview: hands the module every value currently on its tab
        static preview(module) {
            if this.updateDialog || !module.HasMethod('settingsPreview')
                return
            if !this.validate([module]) {
                if module.HasMethod('cancelSettingsPreview')
                    module.cancelSettingsPreview()
                return
            }
            module.settingsPreview(this.values(module))
        }
        static rawValues(module) {
            values := {}
            for descriptor in module.settings.list
                if !descriptor.HasProp('hidden')
                    values.%descriptor.name% := this.ui[descriptor.name].Value
            return values
        }
        ; Run every validator before writing any module's settings. Raw edit
        ; text must not be silently replaced by a descriptor's parsed default.
        static validate(modules) {
            messages := []
            for module in modules {
                if !module.HasMethod('validateSettings')
                    continue
                errors := module.validateSettings(this.rawValues(module))
                for descriptor in module.settings.list
                    if !descriptor.HasProp('hidden')
                        this.ui[descriptor.name].Opt(errors.Has(descriptor.name) ? 'cRed' : 'cDefault')
                for name, message in errors
                    messages.Push(message)
            }
            this.ui['validationError'].Text := messages.Length ? messages[1] : ''
            return !messages.Length
        }
        ; the current dialog values of one module's tab, parsed like save would
        static values(module) {
            values := {}
            for descriptor in module.settings.list
                if !descriptor.HasProp('hidden')
                    values.%descriptor.name% := this.ui[descriptor.name].parsedValue
            return values
        }
        ; shows the setting's dialog
        static show() {
            this.updateDialog := true
            this.build()
            for module in this.tabbedModules()
                for descriptor in module.settings.list
                    if !descriptor.HasProp('hidden')
                        this.ui[descriptor.name].Value := App.setting.%descriptor.name%
            this.ui.Show()
            this.updateDialog := false
            for module in this.tabbedModules()
                if module.HasMethod('onSettingsLoaded')
                    module.onSettingsLoaded()
        }
        ; Do not transfer held Windows modifiers into the settings window.
        ; A user focus change while waiting cancels this shortcut.
        static openShortcut() {
            hwnd := DllCall('GetForegroundWindow', 'Ptr')
            while GetKeyState('LWin', 'P') || GetKeyState('RWin', 'P') {
                if DllCall('GetForegroundWindow', 'Ptr') != hwnd
                    return
                Sleep(10)
            }
            if DllCall('GetForegroundWindow', 'Ptr') = hwnd
                this.show()
        }
        ; saves the settings. every tab is written, not only the one in
        ; front: the button looks global and the dialog keeps the edits of
        ; all tabs, so saving after switching tabs used to drop everything
        ; edited on the others
        static save(*) {
            if !this.validate(this.tabbedModules())
                return false
            for module in this.tabbedModules() {
                for descriptor in module.settings.list
                    if !descriptor.HasProp('hidden')
                        App.setting.%descriptor.name% := this.ui[descriptor.name].parsedValue
                ; a module that depends on its settings rebuilds itself here,
                ; after every one of its values is written
                if module.HasMethod('onSettingsSaved')
                    module.onSettingsSaved()
            }
            this.ui['saveSetting'].Text := 'Settings are saved !'
            this.ui['saveSetting'].Enabled := false
            SetTimer(
                (*) => (
                    this.ui['saveSetting'].Text := 'Save settings (Ctrl + S)',
                    this.ui['saveSetting'].Enabled := true
                ), -1000)
            return true
        }
    }
    ; colors class => examines the coloring settings
    class colors {
        ; define constants
        static mediumvioletred => 'FFC71585'
        static deeppink => 'FFFF1493'
        static palevioletred => 'FFDB7093'
        static hotpink => 'FFFF69B4'
        static lightpink => 'FFFFB6C1'
        static pink => 'FFFFC0CB'
        static darkred => 'FF8B0000'
        static red => 'FFFF0000'
        static firebrick => 'FFB22222'
        static crimson => 'FFDC143C'
        static indianred => 'FFCD5C5C'
        static lightcoral => 'FFF08080'
        static salmon => 'FFFA8072'
        static darksalmon => 'FFE9967A'
        static lightsalmon => 'FFFFA07A'
        static orangered => 'FFFF4500'
        static tomato => 'FFFF6347'
        static darkorange => 'FFFF8C00'
        static coral => 'FFFF7F50'
        static orange => 'FFFFA500'
        static darkkhaki => 'FFBDB76B'
        static gold => 'FFFFD700'
        static khaki => 'FFF0E68C'
        static peachpuff => 'FFFFDAB9'
        static yellow => 'FFFFFF00'
        static palegoldenrod => 'FFEEE8AA'
        static moccasin => 'FFFFE4B5'
        static papayawhip => 'FFFFEFD5'
        static lightgoldenrodyellow => 'FFFAFAD2'
        static lemonchiffon => 'FFFFFACD'
        static lightyellow => 'FFFFFFE0'
        static maroon => 'FF800000'
        static brown => 'FFA52A2A'
        static saddlebrown => 'FF8B4513'
        static sienna => 'FFA0522D'
        static chocolate => 'FFD2691E'
        static darkgoldenrod => 'FFB8860B'
        static peru => 'FFCD853F'
        static rosybrown => 'FFBC8F8F'
        static goldenrod => 'FFDAA520'
        static sandybrown => 'FFF4A460'
        static tan => 'FFD2B48C'
        static burlywood => 'FFDEB887'
        static wheat => 'FFF5DEB3'
        static navajowhite => 'FFFFDEAD'
        static bisque => 'FFFFE4C4'
        static blanchedalmond => 'FFFFEBCD'
        static cornsilk => 'FFFFF8DC'
        static darkgreen => 'FF006400'
        static green => 'FF008000'
        static darkolivegreen => 'FF556B2F'
        static forestgreen => 'FF228B22'
        static seagreen => 'FF2E8B57'
        static olive => 'FF808000'
        static olivedrab => 'FF6B8E23'
        static mediumseagreen => 'FF3CB371'
        static limegreen => 'FF32CD32'
        static lime => 'FF00FF00'
        static springgreen => 'FF00FF7F'
        static mediumspringgreen => 'FF00FA9A'
        static darkseagreen => 'FF8FBC8F'
        static mediumaquamarine => 'FF66CDAA'
        static yellowgreen => 'FF9ACD32'
        static lawngreen => 'FF7CFC00'
        static chartreuse => 'FF7FFF00'
        static lightgreen => 'FF90EE90'
        static greenyellow => 'FFADFF2F'
        static palegreen => 'FF98FB98'
        static mistyrose => 'FFFFE4E1'
        static antiquewhite => 'FFFAEBD7'
        static linen => 'FFFAF0E6'
        static beige => 'FFF5F5DC'
        static whitesmoke => 'FFF5F5F5'
        static lavenderblush => 'FFFFF0F5'
        static oldlace => 'FFFDF5E6'
        static aliceblue => 'FFF0F8FF'
        static seashell => 'FFFFF5EE'
        static ghostwhite => 'FFF8F8FF'
        static honeydew => 'FFF0FFF0'
        static floralwhite => 'FFFFFAF0'
        static azure => 'FFF0FFFF'
        static mintcream => 'FFF5FFFA'
        static snow => 'FFFFFAFA'
        static ivory => 'FFFFFFF0'
        static white => 'FFFFFFFF'
        static black => 'FF000000'
        static darkslategray => 'FF2F4F4F'
        static dimgray => 'FF696969'
        static slategray => 'FF708090'
        static gray => 'FF808080'
        static lightslategray => 'FF778899'
        static darkgray => 'FFA9A9A9'
        static silver => 'FFC0C0C0'
        static lightgray => 'FFD3D3D3'
        static gainsboro => 'FFDCDCDC'
        static indigo => 'FF4B0082'
        static purple => 'FF800080'
        static darkmagenta => 'FF8B008B'
        static darkviolet => 'FF9400D3'
        static darkslateblue => 'FF483D8B'
        static blueviolet => 'FF8A2BE2'
        static darkorchid => 'FF9932CC'
        static fuchsia => 'FFFF00FF'
        static magenta => 'FFFF00FF'
        static slateblue => 'FF6A5ACD'
        static mediumslateblue => 'FF7B68EE'
        static mediumorchid => 'FFBA55D3'
        static mediumpurple => 'FF9370DB'
        static orchid => 'FFDA70D6'
        static violet => 'FFEE82EE'
        static plum => 'FFDDA0DD'
        static thistle => 'FFD8BFD8'
        static lavender => 'FFE6E6FA'
        static midnightblue => 'FF191970'
        static navy => 'FF000080'
        static darkblue => 'FF00008B'
        static mediumblue => 'FF0000CD'
        static blue => 'FF0000FF'
        static royalblue => 'FF4169E1'
        static steelblue => 'FF4682B4'
        static dodgerblue => 'FF1E90FF'
        static deepskyblue => 'FF00BFFF'
        static cornflowerblue => 'FF6495ED'
        static skyblue => 'FF87CEEB'
        static lightskyblue => 'FF87CEFA'
        static lightsteelblue => 'FFB0C4DE'
        static lightblue => 'FFADD8E6'
        static powderblue => 'FFB0E0E6'
        static teal => 'FF008080'
        static darkcyan => 'FF008B8B'
        static lightseagreen => 'FF20B2AA'
        static cadetblue => 'FF5F9EA0'
        static darkturquoise => 'FF00CED1'
        static mediumturquoise => 'FF48D1CC'
        static turquoise => 'FF40E0D0'
        static aqua => 'FF00FFFF'
        static cyan => 'FF00FFFF'
        static aquamarine => 'FF7FFFD4'
        static paleturquoise => 'FFAFEEEE'
        static lightcyan => 'FFE0FFFF'

        ; examine a color input setting
        static examine(color := '', default := 'FFFFFFFF') {
            color := Trim(color, "# ")

            color := StrLower(color)
            If this.HasProp(color)
                Return this.%color%

            if !(color ~= 'i)\b[0-9a-f]+\b')
                return default

            len := StrLen(color)

            switch len {
                case 3:
                    ; RGB format F00)
                    r := SubStr(color, 1, 1)
                    g := SubStr(color, 2, 1)
                    b := SubStr(color, 3, 1)
                    return "ff" r r g g b b
                case 4:
                    ; RGBA format (F00F)
                    r := SubStr(color, 1, 1)
                    g := SubStr(color, 2, 1)
                    b := SubStr(color, 3, 1)
                    a := SubStr(color, 4, 1)
                    return a a r r g g b b
                case 6:
                    ; RGB format (FF0000)
                    return "ff" color
                case 8:
                    ; RGBA format (FF0000FF)
                    r := SubStr(color, 1, 2)
                    g := SubStr(color, 3, 2)
                    b := SubStr(color, 5, 2)
                    a := SubStr(color, 7, 2)
                    return a r g b
                default: return default
            }
        }
    }
    ; utils class => adds few custom methods besides the AHK built in's ones
    class utils {
        ; enables few methods for AHK
        static enable() {
            Array.Prototype.DefineProp('exist', { call: exist })
            ; checks if value exists in an array []
            exist(arr, value) {
                For i, thisval in arr
                    If thisval = value
                        Return i
                Return false
            }
            Array.Prototype.DefineProp('replace', { call: replace })
            ; replaces a value in an array []
            replace(arr, value, replaceValue) {
                For i, thisValue in arr
                    If thisValue = value
                        arr[i] := replaceValue
                return arr
            }
            Array.Prototype.DefineProp('remove', { call: remove })
            ; removes a value from an array []
            remove(arr, valueToRemove) {
                carr := []
                For value in arr {
                    If value = valueToRemove
                        continue
                    carr.Push(value)
                }
                return carr
            }
            Array.Prototype.DefineProp('join', { call: join })
            ; joins an array [] values
            join(arr, delimiter := ', ', quote := '"', trimchars := ' `t') {
                str := ''
                for val in arr
                    str .= (str != '' ? delimiter : '') quote Trim(val, trimchars) quote
                return str
            }
            DefProp := {}.DefineProp
            ; checks if a string starts with a certain value
            DefProp("".base, "startsWith", { call: (str, needle) => InStr(str, needle) = 1 })
            ; checks if a string ends with a certain value
            DefProp("".base, "endsWith", { call: (str, needle) => SubStr(str, -StrLen(needle)) = needle })
            ; for custom number formatting
            DefProp("".base, "numFormat", { call: numFormat })
            ; parse an edit control based on a regex value
            Gui.Control.Prototype.DefineProp('parsedValue', {
                Get: (ctrl) => App.setting.parse(ctrl)
            })
            Gui.Prototype.DefineProp('Has', {
                Call: hasControl
            })
            ; check if a gui has a control
            hasControl(obj, name) {
                try {
                    obj[name]
                    return true
                } catch
                    return false
            }
            ; number format string
            numFormat(str, num, char := '#') {
                StrReplace(str, char, , , &count)
                paddedNum := StrSplit(Format('{:0' count '}', num))
                rStr := ''
                Loop Parse, str {
                    field := SubStr(str, -A_Index, 1)
                    rStr := (field = char ? paddedNum.RemoveAt(paddedNum.Length) : field) rStr
                }
                Loop paddedNum.Length
                    rStr := paddedNum.RemoveAt(paddedNum.Length) rStr
                return rStr
            }

            Gdip_Startup()
        }
    }
    ; runAsAdmin class => makes executing as admin operations easier
    class runAsAdmin {
        ; quote data as an AHK expression, never as executable source
        static literal(value) => '"' StrReplace(StrReplace(StrReplace(StrReplace(
            value, '``', '````'), '"', '``"'), '`r', '``r'), '`n', '``n') '"'
        ; run a script as admin
        ; the file name is unpredictable and the file is removed again right
        ; afterwards. a fixed name in the temp folder is writable by everything
        ; running under this account, and it sits there readable for the whole
        ; length of the UAC prompt, so its content could be exchanged for the
        ; one that is then executed with administrator rights. a second hotkey
        ; during that prompt did the same thing by accident
        static ahkScript(script, tempScript := '') {
            if tempScript = ''
                tempScript := Format('{}\app_run_as_admin_{}_{}_{}.ahk',
                    App.runtimeDirectory, DllCall('GetCurrentProcessId'), A_TickCount, Random(100000, 999999))
            wmobj := FileOpen(tempScript, 'w')
            wmobj.Write(script)
            wmobj.Close()
            try return RunWait(Format('*RunAs "{}" "{}"', A_AhkPath, tempScript), A_WorkingDir)
            finally FileDelete(tempScript)
        }
    }
    ; upstream placeholder; the command list itself is not implemented yet
    class commandsGui {
        static on := 0
        static toggle() {
            ToolTip this.on := !this.on
        }
    }
}
