#Requires AutoHotkey v2.0
#Warn VarUnset, StdOut
#Warn Unreachable, StdOut
#NoTrayIcon
global AHK_WINDOW_ACTION_WORKER := true
#Include ..\lib\App.ahk
#Include ..\lib\modules\Explorer.ahk
#Include ..\lib\modules\WindowManager.ahk
#Include ..\lib\modules\ArchiveManager.ahk
failed(err, *) {
    FileAppend(err.Message ' at ' err.File ':' err.Line '`n', '**', 'UTF-8')
    ExitApp(1)
}
assert(condition, message) {
    if !condition
        throw Error(message)
    FileAppend('PASS ' message '`n', '*', 'UTF-8')
}
try {
root := A_Args[1]
SetWorkingDir(root)
IniWrite('0', 'settings.ini', 'setting', 'admin_run_check')
IniWrite('0', 'settings.ini', 'setting', 'show_slice_border')
assert(!A_IsAdmin, 'The window-action caller runs with normal permissions')
fixturePid := 0
try {
    FileAppend('Waiting for consent to the owned elevated fixture.`n', '*', 'UTF-8')
    executable := App.powerShellExecutable()
    Run('*RunAs "' A_WinDir '\System32\conhost.exe" "' executable
        . '" -NoLogo -NoProfile -File "' A_ScriptDir '\PowerShellFixture.ps1" -RuntimeRoot "' root '"', , , &fixturePid)
    deadline := A_TickCount + 10000
    while !FileExist(root '\fixture.ready') {
        if A_TickCount > deadline
            throw Error('The approved fixture did not become ready.')
        Sleep(100)
    }
    info := StrSplit(FileRead(root '\fixture.ready', 'UTF-8'), '`n')
    hwnd := info[1] + 0
    assert(WinExist(hwnd) && WinGetPID(hwnd) = info[2] + 0, 'The elevated target is our owned PowerShell console')
    assert(WinGetMinMax(hwnd) = 1, 'The elevated fixture starts maximized')
    denied := false
    pos := WindowManager.posCoords(5, hwnd)
    try {
        WinRestore(hwnd)
        FileAppend('State after normal-permission restore: ' WinGetMinMax(hwnd) '`n', '*', 'UTF-8')
        WinMove(pos.x, pos.y, , , hwnd)
    } catch Error as err {
        FileAppend('Native operation error: ' Type(err) ', number=' (err.HasProp('Number') ? err.Number : 'none')
            . ', message=' err.Message '`n', '*', 'UTF-8')
        denied := true
    }
    FileAppend('Native move raised an error: ' denied '`n', '*', 'UTF-8')
    assert(denied, 'The original native positioning error is reproduced')
    FileAppend('Waiting for consent to the one-time production window worker.`n', '*', 'UTF-8')
    assert(WindowManager.windowAction('positionTarget', hwnd, 5), 'The production one-time worker moves the elevated target')
    assert(WinGetMinMax(hwnd) = 0, 'The elevated target is restored before measurement and positioning')
    assert(!WindowManager.actionBusy && !A_IsAdmin, 'The main caller remains unprivileged and usable')
} finally {
    if fixturePid {
        FileAppend('close', root '\fixture.close', 'UTF-8-RAW')
        if ProcessWaitClose(fixturePid, 10) != 0
            throw Error('The owned elevated fixture did not exit after its close marker.')
        assert(!ProcessExist(fixturePid), 'The owned elevated PowerShell console exits')
    }
}
assert(!GetFiles(root '\app_run_as_admin_*').Length, 'The production elevated worker removes its temporary source')
} catch Error as err {
    failed(err)
}
ExitApp(0)
GetFiles(pattern) {
    files := []
    Loop Files pattern
        files.Push(A_LoopFileFullPath)
    return files
}
