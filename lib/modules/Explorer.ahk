;================================================================================
;=== Explorer module => exposes some of the explorer COM interface methods to AHK
;================================================================================

#Requires AutoHotkey v2.0
#Include ExplorerLinkDialog.ahk
#Include ExplorerTabs.ahk

class Explorer {
    ; the settings this module owns, see App.settings for the shape.
    ; ofl_regex must never be empty: an empty pattern matches every entry and
    ; the first item of the context menu would be invoked, whatever that
    ; happens to be. the shell backgrounds are rgb triples for an OSC 4
    ; sequence, which uses the ANSI colour order (1 red, 4 blue).
    static settings => {
        tab: 'Explorer',
        list: [
            { name: 'search_all_explorers', label: 'Search all explorer windows', control: 'checkbox',
                verify: 'i)^(1|0)$', value: true },
            { name: 'selected_items_only', label: 'Work on selected explorer items only', control: 'checkbox',
                verify: 'i)^(1|0)$', value: true },
            { name: 'txt_file_name', label: 'Text file create name:`t', control: 'edit',
                verify: 'i)^[a-z0-9 _]+$', value: 'new' },
            { name: 'txt_file_number_padding', label: 'Text file name padding:`t', control: 'edit',
                verify: '^\d+$', value: 2 },
            { name: 'default_text_editor', label: 'Default text editor:`t', control: 'file',
                title: 'Select a default editor', filter: 'Application (*.exe)',
                verify: '', value: '' },
            ; ini only, the dialog never showed these
            { name: 'ofl_regex', control: 'edit', hidden: 1,
                verify: '', value: 'i)(open\s+file\s+location|dateipfad\s+öffnen|speicherort\s+öffnen)' },
            { name: 'shell_background', control: 'edit', hidden: 1,
                verify: '', value: '00/00/3c' },
            { name: 'admin_shell_background', control: 'edit', hidden: 1,
                verify: '', value: '3c/00/00' },
            { name: 'shell_prompt_mark', control: 'edit', hidden: 1,
                verify: '', value: '$' },
            { name: 'admin_shell_prompt_mark', control: 'edit', hidden: 1,
                verify: '', value: '#' },
        ]
    }
    ; define constants
    static SWC_DESKTOP => 8
    static SWFO_NEEDDISPATCH => 1
    static IID_IShellBrowser => "{000214E2-0000-0000-C000-000000000046}"
    static desktopClass => 'Progman|WorkerW'
    static nonDesktopClass => '(Cabinet|Explore)WClass'
    static explorerClass => this.desktopClass '|' this.nonDesktopClass
    static shellWindows => ComObject('Shell.Application')
    ; SVSI flags for SelectItem: SELECT | DESELECTOTHERS | ENSUREVISIBLE |
    ; FOCUSED | SELECTIONMARK. selection and focus are separate states in an
    ; explorer view: DESELECTOTHERS only clears the selection, so without
    ; FOCUSED the previously focused item keeps its focus rectangle and two
    ; files appear highlighted. SELECTIONMARK moves the anchor a following
    ; shift click extends from.
    static select_flag => 1 | 4 | 8 | 0x10 | 0x40
    static isWin11 => StrReplace(A_OSVersion, '.') >= 10022000
    static setting => App.setting
    ; returns an array [] of the available explorer window objects
    static getExplorers() {
        explorers := []
        windows := this.shellWindows.Windows
        For hwnd in WinGetList()
            If WinGetClass(hwnd) ~= this.desktopClass
                explorers.Push(windows.FindWindowSW(0, 0, this.SWC_DESKTOP, 0, this.SWFO_NEEDDISPATCH))
        For window in windows
            explorers.Push(window)
        Return explorers
    }
    ; returns the active explorer window object
    static getActiveExplorer(hwnd := WinActive('A')) {
        explorers := this.getExplorers()
        If WinGetClass(hwnd) ~= this.desktopClass || !this.isWin11 {
            For explorer in explorers
                If explorer.hwnd = hwnd
                    Return explorer
        } Else {
            activeTab := 0
            try activeTab := ControlGetHwnd("ShellTabWindowClass1", hwnd)
            For explorer in explorers {
                If explorer.hwnd != hwnd
                    Continue
                If activeTab && this.tabHandle(explorer) != activeTab
                    Continue
                Return explorer
            }
        }
        return false
    }
    static tabHandle(explorer) {
        browser := ComObjQuery(explorer, this.IID_IShellBrowser, this.IID_IShellBrowser)
        ComCall(3, browser, 'Ptr*', &tab := 0)
        return tab
    }
    ; returns the directory path of the active explorer window
    static getPath(explorer := this.getActiveExplorer()) {
        if !explorer
            return ''
        path := explorer.Document.Folder.Self.Path
        if path.startsWith('::') || path.endsWith('::')
            return ''
        return path
    }
    ; returns the items path (directory / file)
    static getItems() {
        hwnd := WinActive('A')
        if hwnd && !App.setting.search_all_explorers
            && !(WinGetClass(hwnd) ~= this.explorerClass) && this.hostsShellView(hwnd)
            return this.dialogItems(hwnd)
        explorers := App.setting.search_all_explorers ? this.getExplorers() : [this.getActiveExplorer()]
        result := []
        ; getActiveExplorer() answers false when nothing explorer like is in
        ; front, and [false] is a one element array and therefore true. the
        ; entries have to be checked, not the array, otherwise the loop below
        ; dereferences false and the hotkey ends in an error dialog instead
        ; of the intended "select some files first"
        For explorer in explorers {
            If !explorer
                Continue
            document := explorer.Document
            For item in App.setting.selected_items_only ? document.SelectedItems : document.Folder.Items
                If !item.Path.startsWith('::{')
                    result.Push(item.Path)
        }
        return result
    }
    ; file dialogs do not appear in Shell.Application.Windows. Ask their
    ; shell view to copy its selection, then accept file-drop paths only.
    ; This avoids guessing paths from localized labels or hidden extensions.
    static dialogItems(hwnd) {
        if !App.setting.selected_items_only
            throw Error('File dialogs support selected items only. Enable "Work on selected explorer items only".')
        deadline := A_TickCount + 2000
        for key in ['LWin', 'RWin', 'LShift', 'RShift', 'LControl', 'RControl', 'LAlt', 'RAlt']
            if !KeyWait(key, 'T' Max(0, deadline - A_TickCount) / 1000)
                throw Error('Release the shortcut keys before reading the file selection.')
        if !WinActive(hwnd)
            throw Error('The active window changed; the archive operation was cancelled.')
        originalFocus := ControlGetFocus(hwnd)
        view := ControlGetHwnd('SHELLDLL_DefView1', hwnd)
        if !this.focusInFileList(hwnd)
            ControlFocus(view, hwnd)
        if !this.focusInFileList(hwnd)
            throw Error('The file dialog does not expose a readable file list.')
        copyFocus := ControlGetFocus(hwnd)
        saved := ClipboardAll()
        try {
            A_Clipboard := ''
            SendInput('^c')
            ready := ClipWait(0.5, true)
            if !WinActive(hwnd) || ControlGetFocus(hwnd) != copyFocus
                throw Error('The file selection changed focus; the archive operation was cancelled.')
            if !ready
                return []
            if !DllCall('IsClipboardFormatAvailable', 'UInt', 15)
                throw Error('This file dialog did not provide filesystem paths for the selected items.')
            if !DllCall('OpenClipboard', 'Ptr', A_ScriptHwnd)
                throw OSError()
            try {
                drop := DllCall('GetClipboardData', 'UInt', 15, 'Ptr')
                if !drop
                    throw OSError()
                result := []
                count := DllCall('shell32\DragQueryFileW', 'Ptr', drop, 'UInt', 0xffffffff, 'Ptr', 0, 'UInt', 0, 'UInt')
                Loop count {
                    index := A_Index - 1
                    length := DllCall('shell32\DragQueryFileW', 'Ptr', drop, 'UInt', index, 'Ptr', 0, 'UInt', 0, 'UInt')
                    path := Buffer((length + 1) * 2, 0)
                    DllCall('shell32\DragQueryFileW', 'Ptr', drop, 'UInt', index, 'Ptr', path, 'UInt', length + 1)
                    value := StrGet(path, 'UTF-16')
                    if !FileExist(value)
                        throw Error('A selected item is unavailable or is not a filesystem item.')
                    result.Push(value)
                }
                return result
            } finally {
                DllCall('CloseClipboard')
            }
        } finally {
            A_Clipboard := saved
            if originalFocus && WinActive(hwnd) {
                try {
                    if ControlGetFocus(hwnd) = copyFocus
                        ControlFocus(originalFocus, hwnd)
                }
            }
        }
    }
    ; returns the items path (directory / file) in the current active explorer
    static activeGetItems() {
        result := []
        if !explorer := this.getActiveExplorer()
            return result
        document := explorer.Document
        For item in App.setting.selected_items_only ? document.SelectedItems : document.Folder.Items
            If !item.Path.startsWith('::{')
                result.Push(item.Path)
        return result
    }
    ; check if a list of paths belong to same folder
    static sameLocation(paths) {
        loc := ''
        for path in paths {
            SplitPath(path, , &dir)
            if !loc {
                loc := dir
                continue
            }
            if loc != dir
                return false
        }
        return true
    }
    ; the shell answers when it feels like it, and a dead network path never
    ; answers at all. every wait below therefore carries a deadline: giving
    ; up on selecting an item is bad, leaving the hotkey hung for good is
    ; worse, and the explorer can also vanish underneath us mid wait, which
    ; makes the COM call itself throw
    static waitTimeout => 10000
    static waitWhile(condition) {
        deadline := A_TickCount + this.waitTimeout
        Loop {
            try {
                if !condition()
                    return true
            } catch
                return false
            if A_TickCount > deadline
                return false
            Sleep 50
        }
    }
    ; navigates an explorer window and selects a file
    static navigateAndSelect(explorer, dir, name) {
        explorerClass := WinGetClass(explorer.Hwnd)
        if !(explorerClass ~= this.nonDesktopClass)
            return
        explorer.Navigate(dir)
        if !this.waitWhile(() => explorer.Busy || explorer.ReadyState != 4)
            return
        document := explorer.Document
        if !this.waitWhile(() => !document.Folder.Items.Count)
            return
        item := document.Folder.ParseName(name)
        document.SelectItem(item, this.select_flag)
    }
    ; opens an explorer window and select a file
    static openFolderAndSelect(path, selfilearr) {
        if !(FolderPidl := DllCall("shell32\ILCreateFromPath", "Str", path := Trim(path, "\")))
            return
        Loop (plist := Buffer(selfilearr.Length * A_PtrSize, 0), pidls := [], selfilearr.Length)
            if (!DllCall("shell32\SHParseDisplayName", "Str", InStr(selfilearr[A_Index], ":") ? selfilearr[A_Index] : path "\" selfilearr[A_Index], "Ptr", 0, "Ptr*", &ItemPidl := 0, "Uint", 0, "Uint*", 0))
                pidls.Push(ItemPidl), NumPut("ptr", ItemPidl, plist, (pidls.Length - 1) * A_PtrSize)
        DllCall("shell32\SHOpenFolderAndSelectItems", "Ptr", FolderPidl, "UInt", pidls.Length, "Ptr", plist, "Int", 0), pidls.Push(FolderPidl)
        Loop pidls.Length
            DllCall("ole32\CoTaskMemFree", "ptr", pidls[A_Index])
    }
    ; true when the window hosts a shell view, the pane that shows files and
    ; directories. only such a window can offer "open file location" in its
    ; context menu, so it is the only kind worth asking. every other window
    ; would just flash a menu that cannot help.
    static hostsShellView(hwnd) {
        try {
            For ctl in WinGetControls(hwnd)
                If InStr(ctl, 'SHELLDLL_DefView')
                    Return true
        }
        Return false
    }
    ; the hotkeys that reach these macros are Win + Alt combinations, and
    ; both keys are still held down while the code runs. SendInput would
    ; release them, send its own keys and press them again afterwards, which
    ; garbles the keys being sent and can leave a modifier down in whatever
    ; window is focused next. waiting for the user to let go avoids that.
    static waitForHotkeyRelease() {
        KeyWait('LWin', 'T1')
        KeyWait('RWin', 'T1')
        KeyWait('Alt', 'T1')
    }
    ; open file location based on the context menu.
    ; returns true when the entry was found and invoked, so the caller can
    ; fall back to something else when the window does not offer it
    static openFileLocationMacro() {
        ; Shift+F10 sent while Win and Alt are down becomes
        ; Win+Alt+Shift+F10 and no context menu appears at all
        this.waitForHotkeyRelease()
        SendInput('+{F10}')
        ; the assignment must stand on its own: "!hwnd := WinWait(...) ||
        ; !WinExist(hwnd)" evaluates WinExist(hwnd) before hwnd is assigned,
        ; so it throws as soon as WinWait runs into its timeout
        hwnd := WinWait('ahk_class #32768', , 5)
        if !hwnd || !WinExist(hwnd) {
            SendInput('{Esc}')
            Return false
        }
        if !hMenu := SendMessage(0x01E1, , , , hwnd) {
            SendInput('{Esc}')
            return false
        }
        count := DllCall("user32\GetMenuItemCount", 'Ptr', hMenu)
        found := false
        Loop count {
            index := A_Index - 1
            id := DllCall("user32\GetMenuItemID", 'Ptr', hMenu, 'Int', index, 'UInt')
            If !id || id = 0xFFFFFFFF
                Continue
            chars := DllCall("user32\GetMenuString", 'Ptr', hMenu, 'UInt', index, 'Ptr', 0, 'Int', 0, 'UInt', 0x400) + 1
            VarSetStrCapacity(&text, chars)
            DllCall("user32\GetMenuString", 'Ptr', hMenu, 'UInt', index, 'Str', text, 'Int', chars, 'UInt', 0x400)
            If StrReplace(text, '&') ~= App.setting.ofl_regex {
                PostMessage(0x1F1, index, 0, , hwnd)
                found := true
                Break
            }
        }
        if !found
            SendInput('{Esc}')
        return found
    }
    ; resolves a junction, a directory symbolic link or any other reparse
    ; point to the path it really points at. returns '' when the path does
    ; not redirect at all, which is the case for ordinary files and folders
    ; and also for cloud placeholders, whose reparse point is no redirection.
    static resolveLink(path) {
        static FILE_FLAG_BACKUP_SEMANTICS := 0x02000000
        handle := DllCall('CreateFileW', 'Str', path, 'UInt', 0, 'UInt', 7, 'Ptr', 0,
            'UInt', 3, 'UInt', FILE_FLAG_BACKUP_SEMANTICS, 'Ptr', 0, 'Ptr')
        If handle = -1
            Return ''
        ; the local must not be called "buffer": variable names are case
        ; insensitive in AHK, so it would shadow the built in Buffer class
        buf := Buffer(2048, 0)
        length := DllCall('GetFinalPathNameByHandleW', 'Ptr', handle, 'Ptr', buf,
            'UInt', 1024, 'UInt', 0, 'UInt')
        DllCall('CloseHandle', 'Ptr', handle)
        If !length
            Return ''
        final := RegExReplace(StrGet(buf, 'UTF-16'), '^\\\\\?\\')
        Return final = path ? '' : final
    }
    ; the path whose location should be shown for a selected item, or ''
    ; when there is nothing to do because the item already sits in the
    ; folder that is on screen
    static locationTarget(item, explorer) {
        ; a shortcut file points somewhere else.
        ; FileGetShortcut clears its output variable before it fails, so it
        ; has to be reset in the catch, not only before the call
        target := ''
        Try FileGetShortcut(item, &target)
        Catch
            target := ''
        If target != ''
            Return target
        ; a junction or a directory symbolic link resolves to its origin
        If resolved := this.resolveLink(item)
            Return resolved
        ; shown outside its own folder, for example a search result or an
        ; entry of shell:recent => go to the folder it really lives in
        SplitPath(item, , &dir)
        If !DirExist(dir)
            Return ''
        current := ''
        try current := explorer.Document.Folder.Self.Path
        Return (current != '' && current = dir) ? '' : item
    }
    ; the working directory of a running process, read out of its PEB.
    ; returns '' when it cannot be read.
    ; note: cmd.exe keeps this up to date while you cd around, powershell
    ; does not. its Set-Location only moves the session location, so what
    ; comes back there is the directory powershell was started in.
    static processWorkingDir(pid) {
        static PROCESS_QUERY_INFORMATION := 0x0400, PROCESS_VM_READ := 0x0010
        handle := DllCall('OpenProcess', 'UInt', PROCESS_QUERY_INFORMATION | PROCESS_VM_READ,
            'Int', 0, 'UInt', pid, 'Ptr')
        If !handle
            Return ''
        result := ''
        try {
            ; PROCESS_BASIC_INFORMATION, PebBaseAddress sits at offset 8
            info := Buffer(48, 0)
            If DllCall('ntdll\NtQueryInformationProcess', 'Ptr', handle, 'UInt', 0,
                'Ptr', info, 'UInt', 48, 'UInt*', 0) = 0 {
                    slot := Buffer(8, 0)
                    ; PEB.ProcessParameters
                    If DllCall('ReadProcessMemory', 'Ptr', handle, 'Ptr', NumGet(info, 8, 'Ptr') + 0x20,
                        'Ptr', slot, 'UPtr', 8, 'UPtr*', 0) {
                            ; RTL_USER_PROCESS_PARAMETERS.CurrentDirectory.DosPath,
                            ; a UNICODE_STRING: length at +0, buffer pointer at +8
                            name := Buffer(16, 0)
                            If DllCall('ReadProcessMemory', 'Ptr', handle, 'Ptr', NumGet(slot, 0, 'Ptr') + 0x38,
                                'Ptr', name, 'UPtr', 16, 'UPtr*', 0) {
                                    length := NumGet(name, 0, 'UShort')
                                    address := NumGet(name, 8, 'Ptr')
                                    If length && address {
                                        text := Buffer(length + 2, 0)
                                        If DllCall('ReadProcessMemory', 'Ptr', handle, 'Ptr', address,
                                            'Ptr', text, 'UPtr', length, 'UPtr*', 0)
                                            result := StrGet(text, length // 2, 'UTF-16')
                                    }
                            }
                    }
            }
        }
        DllCall('CloseHandle', 'Ptr', handle)
        Return result
    }
    ; opens the directory a console shell currently stands in.
    ; only cmd is handled: it keeps its process directory up to date while
    ; you cd around. powershell is left out on purpose, because its
    ; Set-Location moves the session location only and leaves the process
    ; directory at the folder it was started in, so the value read there
    ; would be wrong more often than right.
    static openConsoleLocation(hwnd) {
        path := ''
        try path := WinGetProcessPath(hwnd)
        SplitPath(path, &name)
        If !(name ~= 'i)^cmd\.exe$')
            Return false
        working := ''
        try working := RTrim(this.processWorkingDir(WinGetPID(hwnd)), '\')
        If working = '' || !DirExist(working)
            Return false
        Run(working)
        Return true
    }
    ; the text currently selected in the active window, '' when there is
    ; none. goes through the clipboard and puts the old content back.
    static selectedText() {
        this.waitForHotkeyRelease()
        saved := ClipboardAll()
        A_Clipboard := ''
        SendInput('^c')
        text := ClipWait(0.3) ? A_Clipboard : ''
        A_Clipboard := saved
        Return text
    }
    ; the path a piece of text points at, '' when it is not one.
    ; accepts drive paths such as C:\temp and UNC paths such as \\NAS\data,
    ; with or without quotes and surrounding whitespace. anything that does
    ; not exist is rejected, so ordinary prose never opens a window.
    static textAsPath(text) {
        text := Trim(Trim(text, ' `t`r`n'), '"')
        If text = '' || StrLen(text) > 520
            Return ''
        If !(text ~= 'i)^([a-z]:[\\/]|\\\\[^\\/]+\\)')
            Return ''
        Return (DirExist(text) || FileExist(text)) ? text : ''
    }
    ; opens the location a selected piece of text points at
    static openSelectedPath() {
        If !path := this.textAsPath(this.selectedText())
            Return false
        ; a directory is opened directly, a file is shown inside its folder
        If DirExist(path) {
            Run(path)
            Return true
        }
        SplitPath(path, &name, &dir)
        this.openFolderAndSelect(dir, [name])
        Return true
    }
    ; opens the folder the active window's application was started from
    static openApplicationLocation() {
        path := ''
        try path := WinGetProcessPath('A')
        If path = '' || !FileExist(path)
            Return
        SplitPath(path, &name, &dir)
        this.openFolderAndSelect(dir, [name])
    }
    ; open file location.
    ; a shortcut leads to its target, a junction or a directory symbolic
    ; link leads to the folder it really points at, and an item that is
    ; shown outside its own folder leads to where it actually lives.
    ; an item already shown in its own folder does nothing, and so does an
    ; explorer window without a selection. outside an explorer window the
    ; context menu is used, and when the window does not offer that entry
    ; the folder of the running application is opened instead.
    static openFileLocation() {
        explorer := this.getActiveExplorer()
        result := this.activeGetItems()
        If !result.Length {
            ; an explorer window with nothing selected does nothing
            If explorer
                Return
            hwnd := WinExist('A')
            ; a console shows where it currently stands. it comes first and
            ; deliberately without ^c: in a console Ctrl+C can abort a
            ; running command.
            If this.openConsoleLocation(hwnd)
                Return
            ; a dialog or an application that hosts a shell view can still
            ; offer the entry in its context menu, that path has to keep
            ; working. anything else never sees a context menu at all.
            If this.hostsShellView(hwnd) && this.openFileLocationMacro()
                Return
            ; selected text that spells out a path leads straight there
            If this.openSelectedPath()
                Return
            this.openApplicationLocation()
            Return
        }
        If !explorer
            Return
        ; only the first selected item is used, opening several locations at
        ; once would just make them fight over the same window
        If !target := this.locationTarget(result[1], explorer)
            Return
        SplitPath(target, &name, &dir)
        If WinGetClass(explorer.hwnd) ~= this.desktopClass {
            this.openFolderAndSelect(dir, [name])
        } Else this.navigateAndSelect(explorer, dir, name)
    }
    ; create new template text file
    static createNewTextFile() {
        index := 1
        if !dir := this.getPath(explorer := this.getActiveExplorer())
            return
        If !FileExist(dir '\' App.setting.txt_file_name '.txt')
            file := dir '\' App.setting.txt_file_name '.txt'
        Else While FileExist(file := dir '\' App.setting.txt_file_name ' [ ' Format('{:0' App.setting.txt_file_number_padding '}', index) ' ].txt')
            index += 1
        document := explorer.Document
        count := document.Folder.Items.Count
        try FileOpen(file, 'a').Close()
        catch
            App.runAsAdmin.ahkScript(
                'FileOpen("' file '", "a").Close()'
            )
        if !FileExist(file)
            return
        SplitPath(file, &name)
        ; the file exists either way, only the selection is given up on
        if !this.waitWhile(() => count = document.Folder.Items.Count)
            return
        item := document.Folder.ParseName(name)
        document.SelectItem(item, this.select_flag)
    }
    ; true when the focused control sits inside the dialog's shell view,
    ; which is the pane holding the files and directories
    static focusInFileList(hwnd) {
        focused := ControlGetFocus(hwnd)
        If !focused
            Return false
        defView := 0
        try defView := ControlGetHwnd('SHELLDLL_DefView1', hwnd)
        If !defView
            Return false
        Loop 12 {
            If focused = defView
                Return true
            If !(focused := DllCall('GetParent', 'Ptr', focused, 'Ptr'))
                Return false
        }
        Return false
    }
    ; moves the focus into the file and directory list of a file dialog, so
    ; it can be walked with the arrow keys or by typing.
    ; navigating is asynchronous: once the view has finished loading it puts
    ; the focus back on the address bar, and the address bar swallows Esc, so
    ; the dialog can no longer be closed with the keyboard. setting the focus
    ; a single time therefore loses the race against a slow folder such as
    ; shell:recent. keep setting it until it stays where it belongs.
    static focusFileList(hwnd) {
        ; a dialog without a shell view has no list to focus, leave at once
        ; instead of spinning through the whole loop
        defView := 0
        try defView := ControlGetHwnd('SHELLDLL_DefView1', hwnd)
        If !defView
            Return false
        stable := 0
        Loop 25 {
            Sleep(100)
            If this.focusInFileList(hwnd) {
                If ++stable >= 2                    ; survived a second check
                    Return true
                Continue
            }
            stable := 0
            try ControlFocus('SHELLDLL_DefView1', hwnd)
        }
        Return false
    }
    ; navigate to a custom on the save as dialog of class #32770
    static navigateFolder(path) {
        hwnd := WinActive('A')
        class := WinGetClass(hwnd)
        ; a real explorer window navigates through its own com object.
        ; it has to be asked before the shell view test below, because an
        ; explorer window hosts a shell view as well.
        If class ~= this.nonDesktopClass {
            explorer := this.getActiveExplorer(hwnd)
            explorer.Navigate(path)
            Return
        }
        ; the desktop hosts a shell view too, but there is nothing to
        ; navigate, so it simply opens a window
        If class ~= this.desktopClass {
            Run(path)
            Return
        }
        ; anything that hosts a shell view is a file dialog, whatever its
        ; window class happens to be. checking for '#32770' alone missed the
        ; dialogs of applications that do not use that class, thunderbird
        ; among them, and the hotkey silently opened a separate window.
        If class = '#32770' || this.hostsShellView(hwnd) {
            ; if the dialog closes before the physical Alt is released, the
            ; next window inherits an Alt that is never released: Esc then
            ; acts as Alt+Esc and cycles through the open applications
            this.waitForHotkeyRelease()
            SendInput("!d")
            SendInput(path "{Enter}")
            this.focusFileList(hwnd)
            Return
        }
        Run(path)
    }
    ; Read the active Explorer folder before the dialog receives focus.
    static openLinkDialog(fileSystem, key) {
        if ExplorerLinkDialog.active || !(hwnd := WinActive('A'))
            return
        KeyWait(key)
        this.waitForHotkeyRelease()
        KeyWait('Ctrl', 'T1')
        if !WinActive(hwnd) || ExplorerLinkDialog.active
            return
        folder := ''
        try folder := this.getPath(this.getActiveExplorer(hwnd))
        if WinActive(hwnd) && !ExplorerLinkDialog.active
            ExplorerLinkDialog(fileSystem, folder, hwnd).show()
    }
    ; select a default editor, tells whether one is set afterwards
    static selectDefaultTextEditor() {
        If !default_text_editor := FileSelect(, , 'Select a default editor', 'Application (*.exe)')
            Return false
        App.setting.default_text_editor := default_text_editor
        Return true
    }
    ; brings the editor's window to the front after it was started.
    ; a program that is already running often hands the request to its
    ; existing instance and exits again, and that instance may not raise
    ; itself: windows only grants the foreground to a process that received
    ; the last input, ForegroundLockTimeout being 200 seconds by default, so
    ; the request ends as a flashing taskbar button. this script did receive
    ; the keystroke, so it is allowed to do the raising on the editor's behalf
    static activateEditor() {
        SplitPath(App.setting.default_text_editor, &exe)
        ; already open windows answer at once, a cold start gets a few seconds
        If hwnd := WinWait('ahk_exe ' exe, , 5)
            WinActivate(hwnd)
        Return hwnd
    }
    ; open the predefined editor
    static openDefaultEditor() {
        ; a cancelled selection leaves no editor behind, running it anyway
        ; only produces an error dialog right after pressing cancel
        If !FileExist(App.setting.default_text_editor) && !this.selectDefaultTextEditor()
            Return
        Run(App.setting.default_text_editor)
        this.activateEditor()
    }
    ; open the selected file using a predefined editor
    static openFileInDefaultEditor() {
        result := this.activeGetItems()
        If !result.Length {
            Msgbox('Please make sure to select a file first!', 'Default editor', 0x30)
            Return
        }
        If !FileExist(App.setting.default_text_editor) && !this.selectDefaultTextEditor()
            Return
        For item in result
            Run('"' App.setting.default_text_editor '" "' item '"')
        ; once, after the last file, not per file
        this.activateEditor()
    }
    ; configure the default text editor for AutoHotkey
    static configureDefaultEditor() {
        static keyname := 'HKCR\AutoHotkeyScript\Shell\Edit\Command'
        If !FileExist(App.setting.default_text_editor)
            this.selectDefaultTextEditor()
        If !FileExist(App.setting.default_text_editor)
            return
        default_text_editor := '"' App.setting.default_text_editor '" "%1"'
        If RegRead(keyname, , '') != default_text_editor
            try RegWrite(default_text_editor, 'REG_SZ', keyname)
            catch {
                script := '
                    (LTrim
                        #Requires AutoHotkey v2
                        #SingleInstance Force
                        RegWrite('{}', 'REG_SZ', '{}')
                        ExitApp()
                    )'
                App.runAsAdmin.ahkScript(Format(script, default_text_editor, keyname))
            }
    }
    ; command line arguments that give a shell its background and prompt.
    ; a normal shell ends up dark blue with a $ prompt, an elevated one dark
    ; red with a #, following the usual unix convention.
    ; the palette is redefined through an OSC 4 sequence, because the stock
    ; console palette holds no really dark shades.
    ; watch the colour indices: OSC uses the ANSI order, where 1 is red and
    ; 4 is blue, while the windows palette has 1 blue and 4 red. ANSI 1
    ; therefore lands in the windows DarkRed slot and ANSI 4 in DarkBlue.
    static shellArgs(shell, admin) {
        quote := Chr(34), tick := Chr(39)
        rgb := admin ? App.setting.admin_shell_background : App.setting.shell_background
        ansi := admin ? 1 : 4                       ; ANSI red or ANSI blue
        attribute := admin ? '4F' : '1F'            ; windows slot 4 or slot 1
        mark := admin ? App.setting.admin_shell_prompt_mark : App.setting.shell_prompt_mark
        Switch shell {
            case 'cmd.exe':
                ; $E escape, $P path, $S space, a literal dollar is doubled
                palette := Format('$E]4;{};rgb:{}$E\', ansi, rgb)
                Return Format(' /K {1}prompt {2}$P$S{3}$S & color {4} & cls{1}',
                    quote, palette, StrReplace(mark, '$', '$$'), attribute)
            case 'pwsh.exe':
                background := admin ? 'DarkRed' : 'DarkBlue'
                command := '$e=[char]27; Write-Host -NoNewline ($e + ' tick ']4;' ansi ';rgb:' rgb tick ' + $e + ' tick '\' tick '); '
                command .= '$Host.UI.RawUI.BackgroundColor=' tick background tick '; Clear-Host; '
                command .= 'function prompt { $PWD.Path + ' tick ' ' mark ' ' tick ' }'
                Return ' -NoExit -Command ' quote command quote
        }
        Return ''
    }
    ; puts a freshly opened shell back where the last one stood.
    ; it does nothing without a complete stored position: an empty one used
    ; to produce "WinMove(,ahk_pid 123,{},{},"{}")", a script that was then
    ; even run elevated.
    ; an elevated window is skipped altogether. a normal script may not move
    ; one, and the elevated helper that would be needed costs a second UAC
    ; prompt just to place a window, which is not worth it.
    static restoreConsolePos(stored, pid, admin) {
        If admin || stored = ''
            Return
        coords := StrSplit(stored, ',')
        If coords.Length < 4
            Return
        For value in coords
            If !IsNumber(value)
                Return
        try WinMove(coords[1], coords[2], coords[3], coords[4], 'ahk_pid ' pid)
    }
    ; try restore to last shell settings
    static runFlex(executable, dir := '', admin := false) {
        static console := { cmd: [], pwsh: [] }
        SplitPath(executable, &shell)
        If !DirExist(dir) {
            Switch shell {
                case 'cmd.exe':
                    If dir := DirExist(App.state.cmd_last_wd) ? App.state.cmd_last_wd : dir
                        App.state.cmd_last_wd := dir
                case 'pwsh.exe':
                    If dir := DirExist(App.state.pwsh_last_wd) ? App.state.pwsh_last_wd : dir
                        App.state.pwsh_last_wd := dir
            }
        }

        shellcmd := (admin ? '*RunAs ' : '') '"' executable '"' this.shellArgs(shell, admin)
        Run(shellcmd, dir, , &pid)

        If !WinWait('ahk_pid ' pid, , 5)
            Return

        Switch shell {
            case 'cmd.exe':
                If DirExist(dir)
                    App.state.cmd_last_wd := dir
                this.restoreConsolePos(App.state.cmd_last_pos, pid, admin)
                WinGetPos(&x, &y, &w, &h, 'ahk_pid ' pid)
                console.cmd.Push({ pid: pid, pos: { x: x, y: y, w: w, h: h } })
                SetTimer(watchCMD)
            case 'pwsh.exe':
                If DirExist(dir)
                    App.state.pwsh_last_wd := dir
                this.restoreConsolePos(App.state.pwsh_last_pos, pid, admin)
                WinGetPos(&x, &y, &w, &h, 'ahk_pid ' pid)
                console.pwsh.Push({ pid: pid, pos: { x: x, y: y, w: w, h: h } })
                SetTimer(watchPwsh)
        }

        watchCMD() {
            lastIndex := console.cmd.Length

            If !lastIndex {
                SetTimer(watchCMD, 0)
                Return
            }

            cmd := console.cmd[lastIndex]

            If !WinExist('ahk_pid ' cmd.pid) {
                console.cmd.RemoveAt(lastIndex)
                Return
            }

            If state := WinGetMinMax('ahk_pid ' cmd.pid)
                Return

            WinGetPos(&x, &y, &w, &h, 'ahk_pid ' cmd.pid)

            If x != cmd.pos.x || y != cmd.pos.y || w != cmd.pos.w || h != cmd.pos.h
                App.state.cmd_last_pos := Format('{},{},{},{}', x, y, w, h)
        }

        watchPwsh() {
            lastIndex := console.pwsh.Length

            If !lastIndex {
                SetTimer(watchPwsh, 0)
                Return
            }

            pwsh := console.pwsh[lastIndex]

            If !WinExist('ahk_pid ' pwsh.pid) {
                console.pwsh.RemoveAt(lastIndex)
                Return
            }

            If state := WinGetMinMax('ahk_pid ' pwsh.pid)
                Return

            WinGetPos(&x, &y, &w, &h, 'ahk_pid ' pwsh.pid)

            If x != pwsh.pos.x || y != pwsh.pos.y || w != pwsh.pos.w || h != pwsh.pos.h
                App.state.pwsh_last_pos := Format('{},{},{},{}', x, y, w, h)
        }
    }
    ; launch cmd, in current explorer window if possible
    static runCMD(admin := 0) {
        dir := this.getPath()
        If !dir {
            this.runFlex('cmd.exe', , admin)
            Return
        }
        this.runFlex('cmd.exe', dir, admin)
    }
    ; launch powershell, in current explorer window if possible
    static runPowerShell(admin := 0) {
        try this.runFlex(App.powerShellExecutable(), this.getPath(), admin)
        catch Error as err
            MsgBox(err.Message, 'PowerShell', 'Icon!')
    }
}

; joins the module registry: the statement runs while the includes are being
; processed, so the module is known before any hotkey can fire
App.register(Explorer)
