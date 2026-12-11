#Requires AutoHotkey v2.0

class TextCaseAccessibility {
    static apply(target, hwnd) {
        automation := this.client()
        editor := this.interfaceResult(8, automation) ; IUIAutomation::GetFocusedElement
        if !editor || this.property(editor, 30002) != WinGetPID(target)
            || this.property(editor, 30003) != 50004 ; UIA_EditControlTypeId
            || this.property(editor, 30008) != 1 ; UIA_HasKeyboardFocusPropertyId
            || this.property(editor, 30010) != 1 ; UIA_IsEnabledPropertyId
            || this.property(editor, 30019) != 0 ; UIA_IsPasswordPropertyId
            || this.property(editor, 30046) = 1 ; UIA_ValueIsReadOnlyPropertyId
            return false
        unknown := this.interfaceResult(16, editor, 'Int', 10014) ; UIA_TextPatternId
        if !unknown
            return false
        pattern := ComObjQuery(unknown, '{32EBA289-3583-42C9-9C59-3B6D9A1E9B6A}')
        selection := this.selection(pattern)
        if !selection
            return false
        document := this.interfaceResult(7, pattern) ; IUIAutomationTextPattern::DocumentRange
        if !document
            return false
        contents := this.text(document)
        prefix := this.clone(document)
        this.moveEndpoint(prefix, 1, selection, 0)
        caret := StrLen(this.text(prefix))
        original := this.text(selection)
        selected := original != ''
        if caret > StrLen(contents) || (selected && SubStr(contents, caret + 1, StrLen(original)) !== original)
            return false

        start := caret, end := caret + StrLen(original)
        span := selection
        if !selected {
            word := TextCase.wordAt(contents, caret)
            start := word[1], end := word[2]
            if start = end
                return false
            original := SubStr(contents, start + 1, end - start)
            span := this.rangeAt(document, start, end)
            if !span || this.text(span) !== original
                return false
        }
        replacement := TextCase.next(original)
        if replacement == original || InStr(original, Chr(0xFFFC))
            || this.scalar(9, span, 'Int', 40015) != 0 ; UIA_IsReadOnlyAttributeId
            return false

        saved := ClipboardAll()
        clipboardSequence := 0
        temporarySelection := false
        pasteSent := false
        focused := (*) => TextCase.canReplace(target, hwnd) && this.sameEditor(automation, editor)
        try {
            A_Clipboard := replacement
            clipboardSequence := DllCall('GetClipboardSequenceNumber', 'UInt')
            if !focused() || !this.sameRange(selection, this.selection(pattern))
                || this.text(this.interfaceResult(7, pattern)) !== contents
                return false
            if !selected {
                ComCall(16, span) ; IUIAutomationTextRange::Select
                temporarySelection := true
            }
            deadline := A_TickCount + 180
            while focused() && !this.sameRange(span, this.selection(pattern)) {
                if A_TickCount >= deadline
                    return false
                Sleep(10)
            }
            if !focused() || A_Clipboard !== replacement
                return false
            SendInput('{Blind}{LControl down}v{LControl up}')
            pasteSent := true

            newEnd := start + StrLen(replacement)
            expected := SubStr(contents, 1, start) replacement SubStr(contents, end + 1)
            deadline := A_TickCount + 450
            while focused() {
                updated := this.interfaceResult(7, pattern)
                actual := this.text(updated)
                if actual == expected {
                    caret := Min(caret, newEnd)
                    restored := this.rangeAt(updated, selected ? start : caret, selected ? newEnd : caret)
                    if !restored || !focused()
                        return false
                    ComCall(16, restored) ; IUIAutomationTextRange::Select
                    return true
                }
                if actual !== contents || A_TickCount >= deadline
                    return false
                Sleep(10)
            }
            return false
        } finally {
            if clipboardSequence && DllCall('GetClipboardSequenceNumber', 'UInt') = clipboardSequence
                A_Clipboard := saved
            if temporarySelection && !pasteSent && focused() && this.sameRange(span, this.selection(pattern))
                ComCall(16, selection)
        }
    }

    static client() {
        static automation := ComObject('{FF48DBA4-60EF-4201-AA87-54103EEF594E}',
            '{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}')
        return automation
    }

    static property(editor, id) => this.scalar(11, editor, 'Int', id, 'Int', true)

    static scalar(slot, object, args*) {
        value := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
        args.Push('Ptr', value)
        ComCall(slot, object, args*)
        try {
            switch NumGet(value, 'UShort') {
                case 3: return NumGet(value, 8, 'Int') ; VT_I4
                case 11: return NumGet(value, 8, 'Short') != 0 ; VT_BOOL
            }
            return ''
        } finally {
            DllCall('OleAut32\VariantClear', 'Ptr', value)
        }
    }

    static interfaceResult(slot, object, args*) {
        address := 0
        args.Push('Ptr*', &address)
        ComCall(slot, object, args*)
        return address ? ComValue(13, address, 1) : 0 ; Owned IUnknown reference.
    }

    static sameEditor(automation, editor) {
        current := this.interfaceResult(8, automation)
        if !current
            return false
        ComCall(3, automation, 'Ptr', ComObjValue(current), 'Ptr', ComObjValue(editor), 'Int*', &same := 0)
        return same != 0
    }

    static selection(pattern) {
        ranges := this.interfaceResult(5, pattern) ; IUIAutomationTextPattern::GetSelection
        if !ranges
            return 0
        ComCall(3, ranges, 'Int*', &count := 0)
        return count = 1 ? this.interfaceResult(4, ranges, 'Int', 0) : 0
    }

    static sameRange(range, other) {
        if !other
            return false
        ComCall(4, range, 'Ptr', ComObjValue(other), 'Int*', &same := 0)
        return same != 0
    }

    static text(range) {
        ComCall(12, range, 'Int', -1, 'Ptr*', &bstr := 0) ; IUIAutomationTextRange::GetText
        try return bstr ? StrGet(bstr, 'UTF-16') : ''
        finally DllCall('OleAut32\SysFreeString', 'Ptr', bstr)
    }

    static clone(range) => this.interfaceResult(3, range)

    static moveEndpoint(range, endpoint, other, otherEndpoint) {
        ComCall(15, range, 'Int', endpoint, 'Ptr', ComObjValue(other), 'Int', otherEndpoint)
    }

    static rangeAt(document, start, end) {
        span := this.prefixAt(document, start)
        if !span
            return 0
        this.moveEndpoint(span, 0, span, 1)
        if end != start {
            prefix := this.prefixAt(document, end)
            if !prefix
                return 0
            this.moveEndpoint(span, 1, prefix, 1)
        }
        return span
    }

    static prefixAt(document, offset) {
        ; A provider can count a multi-unit Unicode character as a single UI Automation unit.
        low := 0, high := offset, units := offset
        while low <= high {
            prefix := this.clone(document)
            this.moveEndpoint(prefix, 1, prefix, 0)
            ComCall(14, prefix, 'Int', 1, 'Int', 0, 'Int', units, 'Int*', &moved := 0)
            length := StrLen(this.text(prefix))
            if length = offset
                return prefix
            if length < offset
                low := units + 1
            else
                high := units - 1
            units := (low + high) // 2
        }
        return 0
    }
}
