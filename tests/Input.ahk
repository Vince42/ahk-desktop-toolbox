#Requires AutoHotkey v2.0
#Warn VarUnset, StdOut
#Warn Unreachable, StdOut
#NoTrayIcon
#Include ..\lib\App.ahk
#Include ..\lib\modules\Macro.ahk
failed(err, *) {
    FileAppend(err.Message ' at ' err.File ':' err.Line '`n', '**', 'UTF-8')
    ExitApp(1)
}
assert(condition, message) {
    if !condition
        throw Error(message)
    FileAppend('PASS ' message '`n', '*', 'UTF-8')
}
InstallKeybdHook()
try {
root := A_Args[1]
SetWorkingDir(root)
IniWrite('0', 'settings.ini', 'setting', 'admin_run_check')
saved := ClipboardAll()
originalEditBackend := Macro.GetOwnPropDesc('isEditControl')
global physicalInputDetected := false
inputGuard := InputHook('V I2')
inputGuard.KeyOpt('{All}', 'N')
inputGuard.OnKeyDown := detectPhysicalInput
inputGuard.Start()
fixture := InputFixture(root, A_Args[2])
editor := 0
try {
    editor := InputEditor(fixture.EditorHwnd, fixture.pid)
    Sleep(150)
    assert(WinActive(fixture.Hwnd), 'The announced input fixture has focus')
    verifyCaseShortcut(editor, fixture.Hwnd)
    Loop 40 {
        if physicalInputDetected
            throw Error('Physical keyboard input detected; the automated input test stopped.')
        if !WinActive(fixture.Hwnd)
            throw Error('Foreground changed; input test stopped without reactivating the fixture.')
        editor.Value := 'Selected Äß text'
        SendMessage(2013, 0, 0, editor.Hwnd) ; SCI_SELECTALL
        block := Mod(A_Index, 2) = 0
        ; exercise the real Scintilla clipboard backend in an isolated editor
        A_Clipboard := 'Clipboard sentinel Äß'
        completed := Macro.embed(block)
        if !completed
            throw Error('The macro cancelled after a focus change or unavailable input; no fixture was reactivated.')
        expected := Macro.wrapText('Selected Äß text', block)
        matched := waitForText(editor, expected, fixture.Hwnd)
        actual := editor.Value
        if physicalInputDetected
            throw Error('Physical keyboard input detected during the macro; the test stopped.')
        if actual != expected {
            FileAppend('Actual: ' StrReplace(StrReplace(actual, '`r', '<CR>'), '`n', '<LF>')
                . '`nExpected: ' StrReplace(StrReplace(expected, '`r', '<CR>'), '`n', '<LF>') '`n', '**', 'UTF-8')
        }
        assert(matched, 'Selected text wraps correctly, case ' A_Index)
        assert(A_Clipboard == 'Clipboard sentinel Äß', 'Clipboard survives, case ' A_Index)
        assert(!GetKeyState('LWin') && !GetKeyState('RWin'), 'Windows modifiers remain released, case ' A_Index)
    }
    editor.Value := ''
    Macro.DefineProp('isEditControl', originalEditBackend)
    Macro.embed(false)
    assert(waitForText(editor, Chr(96), fixture.Hwnd), 'An empty selection inserts a literal backtick')
    editor.Value := ''
    Macro.DefineProp('isEditControl', {Call: (*) => false})
    Macro.embed(true)
    assert(waitForText(editor, Macro.sticks(3), fixture.Hwnd), 'An empty Scintilla selection inserts a triple marker')
    editor.Value := 'Do not change'
    before := editor.Value
    assert(!Macro.waitForModifiers(0, 0), 'A changed target cancels before sending keys')
    assert(editor.Value = before, 'Cancellation leaves the document unchanged')
    assert(!Macro.busy, 'The macro lock is released after every case')
    global slowStarted := A_TickCount
    assert(SlowMacro.waitForModifiers(fixture.Hwnd, editor.Hwnd) && A_TickCount - slowStarted >= 2200,
        'Holding a modifier longer than two seconds does not cancel the gesture')
    for key in ['LWin', 'RWin'] {
        if GetKeyState(key, 'P')
            throw Error('A Windows key is physically held; synthetic modifier testing stopped.')
        SendEvent('{Blind}{' key ' down}{vkE8}')
        assert(GetKeyState(key), 'A stale logical Windows modifier can be simulated: ' key)
        Macro.releaseStaleWindowsKeys()
        assert(!GetKeyState(key), 'Only the released physical Windows modifier is repaired: ' key)
    }
} finally {
    inputGuard.Stop()
    Macro.DefineProp('isEditControl', originalEditBackend)
    Macro.releaseStaleWindowsKeys()
    A_Clipboard := saved
    if editor
        editor.Close()
    fixture.Destroy()
}
} catch Error as err {
    failed(err)
}
ExitApp(0)
class SlowMacro extends Macro {
    static modifiersDown() {
        global slowStarted
        return A_TickCount - slowStarted < 2200
    }
}
waitForText(editor, expected, target) {
    global physicalInputDetected
    deadline := A_TickCount + 1000
    loop {
        if physicalInputDetected
            throw Error('Physical keyboard input detected while awaiting the result; the test stopped.')
        if !WinActive(target) {
            foreground := WinExist('A')
            description := 'no active window'
            if foreground
                try description := WinGetProcessName(foreground) ' / ' WinGetClass(foreground)
            throw Error('Foreground changed to ' description ' while waiting for input.')
        }
        if editor.Value == expected
            return true
        if A_TickCount > deadline
            return false
        Sleep(10)
    }
}
detectPhysicalInput(input, vk, sc) {
    global physicalInputDetected
    if GetKeyState(Format('vk{:X}', vk), 'P')
        physicalInputDetected := true
}
verifyCaseShortcut(editor, target) {
    hwnd := editor.Hwnd
    shortcut := '$#CapsLock'
    beforeCaps := GetKeyState('CapsLock', 'T')
    storeCaps := A_StoreCapsLockMode
    HotIf((*) => WinActive(target))
    Hotkey(shortcut, (*) => Macro.rotateCase(), 'On')
    CoordMode('Mouse', 'Screen')
    MouseGetPos(&mouseX, &mouseY)
    SetStoreCapsLockMode(false)
    try {
        editor.Value := 'tür, straße!'
        caret := StrPut('tür, straß', 'UTF-8') - 1
        SendMessage(2160, caret, caret, hwnd)
        sendCaseShortcut(target, mouseX, mouseY)
        assert(waitForText(editor, 'tür, Straße!', target), 'Win + Caps Lock changes only the word at the caret')
        sendCaseShortcut(target, mouseX, mouseY)
        expectedCaret := StrPut('tür, STRAẞ', 'UTF-8') - 1
        assert(waitForText(editor, 'tür, STRAẞE!', target) && SendMessage(2008, 0, 0, hwnd) = expectedCaret
            && SendMessage(2009, 0, 0, hwnd) = expectedCaret, 'The caret survives a byte-length change')
        checkCaseInput(target, mouseX, mouseY)
        try {
            SendLevel(1)
            SendEvent('{CapsLock}')
            assert(GetKeyState('CapsLock', 'T') != beforeCaps, 'Caps Lock alone still toggles normally')
        } finally {
            SendLevel(0)
            SetCapsLockState(beforeCaps ? 'On' : 'Off')
        }
        original := '  guten-morgen, tür und straße!`n`täpfel.'
        editor.Value := original
        SendMessage(2160, StrPut(original, 'UTF-8') - 1, 0, hwnd) ; backwards selection
        SendMessage(2467, 1, 0, hwnd) ; Windows EOL conversion remains enabled after each run
        A_Clipboard := 'Case clipboard sentinel Äß'
        for expected in ['  Guten-Morgen, Tür Und Straße!`n`tÄpfel.',
            '  GUTEN-MORGEN, TÜR UND STRAẞE!`n`tÄPFEL.', original] {
            sendCaseShortcut(target, mouseX, mouseY)
            assert(waitForText(editor, expected, target), 'Win + Caps Lock cycles the marked text')
            assert(SendMessage(2009, 0, 0, hwnd) = StrPut(expected, 'UTF-8') - 1
                && SendMessage(2008, 0, 0, hwnd) = 0, 'Scintilla preserves the backward selection')
            assert(A_Clipboard == 'Case clipboard sentinel Äß' && SendMessage(2468, 0, 0, hwnd) = 1,
                'The clipboard and paste settings survive case rotation')
            assert(GetKeyState('CapsLock', 'T') = beforeCaps && !GetKeyState('LWin') && !GetKeyState('RWin'),
                'Win + Caps Lock preserves the lock state and releases Windows modifiers')
        }
    } finally {
        SetStoreCapsLockMode(storeCaps)
        Hotkey(shortcut, 'Off')
        HotIf()
    }
}
sendCaseShortcut(target, mouseX, mouseY) {
    checkCaseInput(target, mouseX, mouseY)
    SendLevel(1)
    try SendEvent('{LWin down}{CapsLock}{LWin up}')
    finally SendLevel(0)
}
checkCaseInput(target, mouseX, mouseY) {
    global physicalInputDetected
    MouseGetPos(&x, &y)
    if !WinActive(target)
        throw Error('The shortcut fixture lost focus.')
    if physicalInputDetected || Macro.modifiersDown()
        throw Error('The shortcut test stopped after keyboard input.')
    if x != mouseX || y != mouseY
        throw Error('The shortcut test stopped after mouse movement.')
}
class InputFixture {
    __New(root, executable) {
        global physicalInputDetected
        this.root := root
        originalActive := WinExist('A')
        DirCreate(root '\editor-profile')
        FileAppend('', root '\AutoHotkey regression.txt', 'UTF-8-RAW')
        Run('"' executable '" -multiInst -nosession -noPlugin -settingsDir="'
            . root '\editor-profile" "' root '\AutoHotkey regression.txt"', , , &pid)
        this.pid := pid
        FileAppend(pid, root '\editor.pid', 'UTF-8-RAW')
        try {
            this.Hwnd := WinWait('ahk_class Notepad++ ahk_pid ' pid, , 10)
            if !this.Hwnd
                throw Error('The isolated editor did not become ready.')
            this.EditorHwnd := ControlGetHwnd('Scintilla1', this.Hwnd)
            if physicalInputDetected || (!WinActive(this.Hwnd) && !WinActive(originalActive))
                throw Error('Foreground or physical input changed while launching the isolated editor.')
            if !WinActive(this.Hwnd) {
                WinActivate(this.Hwnd)
                if !WinWaitActive(this.Hwnd, , 2)
                    throw Error('The announced editor could not be activated.')
            }
        } catch {
            this.Destroy()
            throw
        }
    }
    Destroy() {
        if this.HasOwnProp('EditorHwnd')
            SendMessage(2014, 0, 0, this.EditorHwnd) ; SCI_SETSAVEPOINT: synthetic document only
        WinClose('ahk_pid ' this.pid)
        if ProcessWaitClose(this.pid, 5) != 0
            throw Error('The isolated editor did not exit.')
    }
}
class InputEditor {
    __New(hwnd, pid) {
        if WinGetPID(hwnd) != pid
            throw Error('Unexpected editor process; refusing to access its test buffer.')
        this.Hwnd := hwnd
        this.process := DllCall('OpenProcess', 'UInt', 0x38, 'Int', false, 'UInt', pid, 'Ptr')
        if !this.process
            throw OSError()
        SendMessage(2037, 65001, 0, hwnd) ; SCI_SETCODEPAGE, UTF-8
    }
    Close() {
        if this.process
            DllCall('CloseHandle', 'Ptr', this.process)
        this.process := 0
    }
    Value {
        get {
            size := SendMessage(2006, 0, 0, this.Hwnd) + 1 ; SCI_GETLENGTH
            if size > 65536
                throw Error('Unexpected fixture document size.')
            remote := this.allocate(size)
            try {
                SendMessage(2182, size, remote, this.Hwnd) ; SCI_GETTEXT
                data := Buffer(size, 0)
                if !DllCall('ReadProcessMemory', 'Ptr', this.process, 'Ptr', remote,
                    'Ptr', data, 'UPtr', size, 'Ptr', 0)
                    throw OSError()
                return StrGet(data, 'UTF-8')
            } finally DllCall('VirtualFreeEx', 'Ptr', this.process, 'Ptr', remote, 'UPtr', 0, 'UInt', 0x8000)
        }
        set {
            size := StrPut(value, 'UTF-8')
            data := Buffer(size, 0)
            StrPut(value, data, 'UTF-8')
            remote := this.allocate(size)
            try {
                if !DllCall('WriteProcessMemory', 'Ptr', this.process, 'Ptr', remote,
                    'Ptr', data, 'UPtr', size, 'Ptr', 0)
                    throw OSError()
                SendMessage(2181, 0, remote, this.Hwnd) ; SCI_SETTEXT
            } finally DllCall('VirtualFreeEx', 'Ptr', this.process, 'Ptr', remote, 'UPtr', 0, 'UInt', 0x8000)
        }
    }
    allocate(size) {
        remote := DllCall('VirtualAllocEx', 'Ptr', this.process, 'Ptr', 0, 'UPtr', size,
            'UInt', 0x3000, 'UInt', 4, 'Ptr')
        if !remote
            throw OSError()
        return remote
    }
}
