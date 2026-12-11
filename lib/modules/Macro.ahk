;================================================================================
;=== Macro module => sends keystrokes
;================================================================================

#Requires AutoHotkey v2.0
#Include TextCase.ahk

class Macro {
    ; the backtick character. Chr(96) keeps the source readable and avoids
    ; AHK's own escaping of the ` character.
    ; IMPORTANT: ` is a dead key on the German layout. SendInput('`') only
    ; arms the accent, emits nothing and leaks the character into whatever
    ; is typed next, even in another application. Text mode writes the
    ; character directly, without arming the dead key.
    static stick => Chr(96)
    ; time to wait for the clipboard to be filled by the target app
    static clipTimeout => 0.3
    ; time to wait after pasting, before the clipboard is restored
    static pasteDelay => 150
    ; blocks a second run while one is still in progress
    static busy := false
    ; scintilla messages that return a plain number, so they need no buffer
    ; in the target process
    static SCI_GETSELECTIONSTART => 2143
    static SCI_GETSELECTIONEND => 2145
    ; repeats the backtick
    static sticks(count) {
        out := ''
        Loop count
            out .= this.stick
        Return out
    }
    ; longest run of consecutive backticks inside the text
    static longestStickRun(text) {
        run := 0, longest := 0
        Loop Parse text {
            If A_LoopField != this.stick {
                run := 0
                Continue
            }
            run += 1
            longest := run > longest ? run : longest
        }
        Return longest
    }
    ; builds the replacement. the delimiter always outgrows the longest
    ; backtick run inside the selection, so nested code survives intact.
    ; line breaks at the boundaries are moved outside the markers instead of
    ; being dropped: a selected paragraph usually carries its trailing CRLF,
    ; and swallowing it would eat the empty line behind the paragraph.
    ; indentation and inner spacing are kept untouched.
    static wrapText(selection, block) {
        lead := '', tail := '', core := selection
        While core != '' && InStr('`r`n', SubStr(core, 1, 1)) {
            lead .= SubStr(core, 1, 1)
            core := SubStr(core, 2)
        }
        While core != '' && InStr('`r`n', SubStr(core, -1)) {
            tail := SubStr(core, -1) tail
            core := SubStr(core, 1, -1)
        }
        If block {
            fence := this.sticks(Max(3, this.longestStickRun(core) + 1))
            Return lead fence '`r`n' core '`r`n' fence tail
        }
        delimiter := this.sticks(this.longestStickRun(core) + 1)
        Return lead delimiter core delimiter tail
    }
    ; true when the focused control exposes the win32 edit selection api
    static isEditControl(hwnd) => hwnd && WinGetClass(hwnd) ~= 'i)^(Edit|RichEdit.*)$'
    ; notepad++ and other scintilla editors
    static isScintilla(hwnd) => hwnd && WinGetClass(hwnd) = 'Scintilla'
    ; scintilla reports the selection range without touching the clipboard
    static scintillaHasSelection(hwnd) =>
        SendMessage(this.SCI_GETSELECTIONEND, 0, 0, hwnd)
        > SendMessage(this.SCI_GETSELECTIONSTART, 0, 0, hwnd)
    ; wraps the selected text, or types the marker alone when nothing is
    ; selected. block => the marker sits on a line of its own.
    static embed(block := false) => this.withStableFocus((*) => this.embedRun(block))
    static rotateCase() => this.withStableFocus(
        (target, focus) => TextCase.apply(target, focus), 'CapsLock')
    static withStableFocus(action, triggerKey := '') {
        If this.busy                                    ; no re entrancy
            Return false
        this.busy := true
        target := WinExist('A')
        focus := 0
        try focus := ControlGetFocus(target)
        try {
            ; wait before Send can restore a modifier released during copying
            if !this.waitForModifiers(target, focus, triggerKey)
                return false
            this.releaseStaleWindowsKeys()
            return action(target, focus)
        } catch TargetError {
            ; the original window or control disappeared during the gesture
            return false
        } finally {
            try this.releaseStaleWindowsKeys()
            finally this.busy := false
        }
    }
    static sameFocus(target, focus) {
        if !target || !WinActive(target)
            return false
        if !focus
            return true
        try return ControlGetFocus(target) = focus
        catch
            return false
    }
    static waitForModifiers(target, focus, triggerKey := '') {
        while this.sameFocus(target, focus) {
            if !this.modifiersDown() && (!triggerKey || !GetKeyState(triggerKey, 'P'))
                return true
            Sleep(20)
        }
        return false
    }
    static modifiersDown() {
        for key in ['LWin', 'RWin', 'LShift', 'RShift', 'LControl', 'RControl', 'LAlt', 'RAlt']
            if GetKeyState(key, 'P')
                return true
        return false
    }
    static releaseStaleWindowsKeys() {
        for key in ['LWin', 'RWin']
            if !GetKeyState(key, 'P') && GetKeyState(key)
                SendEvent('{Blind}{' key ' up}')
    }
    static sendMarker(marker) => SendInput('{Blind}{Text}' marker)
    static embedRun(block) {
        marker := block ? this.sticks(3) : this.stick
        activeWin := WinExist('A')
        hwnd := 0
        try hwnd := ControlGetFocus('A')
        ; backend 1 => plain edit / richedit controls, no clipboard at all
        If this.isEditControl(hwnd) {
            selection := ''
            try selection := EditGetSelectedText(hwnd)
            If selection = '' {
                this.sendMarker(marker)
                Return true
            }
            EditPaste(this.wrapText(selection, block), hwnd)
            Return true
        }
        ; scintilla can say whether anything is selected, which ^c alone
        ; cannot: notepad++ copies the whole line when nothing is selected
        If this.isScintilla(hwnd) && !this.scintillaHasSelection(hwnd) {
            this.sendMarker(marker)
            Return true
        }
        ; backend 2 => clipboard, the universal fallback. pasting keeps line
        ; breaks intact and never interprets {}, ^, !, + or # in the selection
        saved := ClipboardAll()
        try {
            A_Clipboard := ''
            ; physical modifiers are released. Explicit balanced Ctrl events
            ; avoid Send restoring an outdated Win/Ctrl state between calls.
            SendInput('{Blind}{LCtrl down}c{LCtrl up}')
            selection := ClipWait(this.clipTimeout) ? A_Clipboard : ''
            if !WinActive(activeWin) || (hwnd && ControlGetFocus(activeWin) != hwnd)
                return false
            if this.modifiersDown()
                return false
            if selection = '' {
                this.sendMarker(marker)
                return true
            }
            replacement := this.wrapText(selection, block)
            A_Clipboard := replacement
            ; verify readable text, not just the advertised clipboard format
            if ClipWait(this.clipTimeout) && A_Clipboard == replacement {
                SendInput('{Blind}{LCtrl down}v{LCtrl up}')
                Sleep(this.pasteDelay)
                return true
            }
            return false
        } finally {
            A_Clipboard := saved
        }
    }
    ; embed one stick  => `selection`  /  `
    static embedOneStick() => this.embed(false)
    ; embed 3 sticks   => ```\nselection\n```  /  ```
    static embedThreeStick() => this.embed(true)
}

; joins the module registry: the statement runs while the includes are being
; processed, so the module is known before any hotkey can fire
App.register(Macro)
