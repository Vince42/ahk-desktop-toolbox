#Requires AutoHotkey v2.0
#Include TextCaseAccessibility.ahk

class TextCase {
    static wordChar => '[\pL\pM\pN]'
    static word => this.wordChar "+(?:['’]" this.wordChar "+)*"
    static initial => "(*UCP)(?<!" this.wordChar ")(?<!" this.wordChar "['’])"

    static next(text) {
        ; Keep German sharp s reversible when cycling through uppercase.
        lower := StrLower(StrReplace(text, 'ẞ', 'ß', true))
        upper := StrUpper(StrReplace(text, 'ß', 'ẞ', true))
        if lower == upper
            return text
        if text == upper
            return lower
        if text == lower {
            title := RegExReplace(text, this.initial 'ß', 'ẞ')
            title := RegExReplace(title, this.initial '\p{Ll}', '$U0')
            if title !== text
                return title
        }
        return upper
    }

    ; Edit offsets count UTF-16 code units and start at zero.
    static wordAt(text, caret) {
        pos := 1
        while pos <= caret + 1 && (found := RegExMatch(text, '(*UCP)' this.word, &word, pos)) {
            start := found - 1
            end := start + word.Len
            if start <= caret && caret <= end
                return [start, end]
            pos := end + 1
        }
        return [caret, caret]
    }

    static apply(target, hwnd) {
        if !this.canReplace(target, hwnd)
            return false
        try {
            ; Compose messages in classic Outlook use the Word editor.
            windowClass := WinGetClass(target)
            switch StrLower(WinGetProcessName(target)) {
                case 'winword.exe': office := windowClass = 'OpusApp'
                case 'powerpnt.exe': office := windowClass = 'PPTFrameClass'
                case 'outlook.exe': office := hwnd && WinGetClass(hwnd) = '_WwG'
                default: office := false
            }
            if office {
                SendInput('{Blind}{LShift down}{F3}{LShift up}')
                return true
            }
            if Macro.isEditControl(hwnd)
                return this.edit(target, hwnd)
            if Macro.isScintilla(hwnd)
                return this.scintilla(target, hwnd)
            return TextCaseAccessibility.apply(target, hwnd)
        } catch OSError {
            return false
        }
        return false
    }

    static canReplace(target, hwnd) => Macro.sameFocus(target, hwnd)
        && !Macro.modifiersDown() && !GetKeyState('CapsLock', 'P')

    static editSelection(hwnd) {
        start := Buffer(4, 0), end := Buffer(4, 0)
        SendMessage(0xB0, start, end, hwnd) ; EM_GETSEL
        return [NumGet(start, 'UInt'), NumGet(end, 'UInt')]
    }

    static edit(target, hwnd) {
        if WinGetStyle(hwnd) & 0x08000820 ; WS_DISABLED, ES_READONLY, ES_PASSWORD
            return false
        if !DllCall('IsWindowUnicode', 'Ptr', hwnd, 'Int')
            return false
        rich := WinGetClass(hwnd) != 'Edit'
        if rich && !(SendMessage(0x45A, 0, 0, hwnd) & 1) ; EM_GETTEXTMODE, TM_PLAINTEXT
            return false
        first := this.editSelection(hwnd)
        start := first[1], end := first[2]
        selected := start != end
        contents := ControlGetText(hwnd)
        ; Rich Edit offsets count a paragraph break as one character.
        if rich
            contents := StrReplace(contents, '`r`n', '`r')
        if end > StrLen(contents)
            return false
        if !selected {
            range := this.wordAt(contents, start)
            start := range[1], end := range[2]
        }
        text := SubStr(contents, start + 1, end - start)
        replacement := this.next(text)
        if text == replacement || !this.canReplace(target, hwnd)
            return false
        current := this.editSelection(hwnd)
        if current[1] != first[1] || current[2] != first[2]
            return false
        if !selected
            SendMessage(0xB1, start, end, hwnd) ; EM_SETSEL
        try EditPaste(replacement, hwnd)
        finally {
            end := this.editSelection(hwnd)[2]
            caret := Min(first[1], end)
            SendMessage(0xB1, selected ? start : caret, selected ? end : caret, hwnd)
        }
        return true
    }

    ; Numeric Scintilla messages use byte positions and work across processes.
    static scintilla(target, hwnd) {
        if SendMessage(2140, 0, 0, hwnd) ; SCI_GETREADONLY
            || SendMessage(2137, 0, 0, hwnd) != 65001 ; SCI_GETCODEPAGE
            || SendMessage(2570, 0, 0, hwnd) != 1 ; SCI_GETSELECTIONS
            || SendMessage(2423, 0, 0, hwnd) ; SCI_GETSELECTIONMODE, SC_SEL_STREAM
            || SendMessage(2581, 0, 0, hwnd) || SendMessage(2583, 0, 0, hwnd) ; virtual space
            return false
        anchor := SendMessage(2009, 0, 0, hwnd) ; SCI_GETANCHOR
        caret := SendMessage(2008, 0, 0, hwnd) ; SCI_GETCURRENTPOS
        selected := anchor != caret
        if selected {
            start := Min(anchor, caret), end := Max(anchor, caret)
        } else {
            start := SendMessage(2266, caret, 1, hwnd) ; SCI_WORDSTARTPOSITION
            end := SendMessage(2267, caret, 1, hwnd) ; SCI_WORDENDPOSITION
        }
        if end <= start
            return false
        saved := ClipboardAll()
        try {
            A_Clipboard := ''
            SendMessage(2419, start, end, hwnd) ; SCI_COPYRANGE
            if !ClipWait(Macro.clipTimeout)
                return false
            text := A_Clipboard
            if StrPut(text, 'UTF-8') - 1 != end - start
                return false
            replacement := this.next(text)
            if text == replacement
                return false
            A_Clipboard := replacement
            if A_Clipboard !== replacement || !this.canReplace(target, hwnd)
                || anchor != SendMessage(2009, 0, 0, hwnd)
                || caret != SendMessage(2008, 0, 0, hwnd)
                || !SendMessage(2173, 0, 0, hwnd) ; SCI_CANPASTE
                return false
            caretOffset := selected ? 0 : SendMessage(2715, start, caret, hwnd) ; SCI_COUNTCODEUNITS
            convertEol := SendMessage(2468, 0, 0, hwnd) ; SCI_GETPASTECONVERTENDINGS
            try {
                if convertEol
                    SendMessage(2467, 0, 0, hwnd) ; SCI_SETPASTECONVERTENDINGS
                if !selected
                    SendMessage(2160, start, end, hwnd) ; SCI_SETSEL
                SendMessage(2179, 0, 0, hwnd) ; SCI_PASTE
            } finally {
                if convertEol
                    SendMessage(2467, 1, 0, hwnd)
            }
            newEnd := SendMessage(2008, 0, 0, hwnd)
            if selected {
                SendMessage(2160, anchor > caret ? newEnd : start, anchor > caret ? start : newEnd, hwnd)
            } else {
                ; UTF-8 case changes can change the byte length before the caret.
                newCaret := Min(SendMessage(2716, start, caretOffset, hwnd), newEnd) ; SCI_POSITIONRELATIVECODEUNITS
                SendMessage(2160, newCaret, newCaret, hwnd)
            }
            return true
        } finally {
            A_Clipboard := saved
        }
    }
}
