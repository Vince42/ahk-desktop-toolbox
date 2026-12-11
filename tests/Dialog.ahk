#Requires AutoHotkey v2.0
#Warn VarUnset, StdOut
#Warn Unreachable, StdOut
#NoTrayIcon
#Include ..\lib\App.ahk
#Include ..\lib\modules\Explorer.ahk
#Include ..\lib\modules\ArchiveManager.ahk
OnError(failed)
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
IniWrite('0', 'settings.ini', 'setting', 'search_all_explorers')
IniWrite('1', 'settings.ini', 'setting', 'selected_items_only')
saved := ClipboardAll()
global done := false, observed := false
SetTimer(inspect, 100)
try {
    FileSelect('M', root '\input\*.*', 'AutoHotkey file dialog regression fixture')
    assert(done, 'The file dialog completed its selection and ZIP checks')
} finally {
    SetTimer(inspect, 0)
    A_Clipboard := saved
}
} catch Error as err {
    failed(err)
}
ExitApp(0)
inspect() {
    global done, observed, root
    hwnd := WinExist('AutoHotkey file dialog regression fixture ahk_class #32770')
    if !hwnd
        return
    if !WinActive(hwnd) {
        if observed {
            try FileAppend('Foreground class: ' WinGetClass('A') ', process: ' WinGetProcessName('A') '`n', '**', 'UTF-8')
            WinClose(hwnd)
            throw Error('Foreground changed; dialog test stopped without reactivating it.')
        }
        return
    }
    observed := true
    if !FileExist(root '\selection.ready')
        return
    SetTimer(inspect, 0)
    A_Clipboard := 'Dialog clipboard sentinel Äß'
    paths := Explorer.getItems()
    assert(paths.Length = 1 && paths[1] = root '\input\Folder [ä] $', 'A real file dialog returns the selected folder path')
    assert(A_Clipboard = 'Dialog clipboard sentinel Äß', 'Reading dialog selection restores the clipboard')
    archive := root '\selected-folder.zip'
    assert(ArchiveManager.runZipOperation('Compress', paths, archive, false, false) = 0, 'A folder selected in a file dialog creates a ZIP')
    assert(ArchiveManager.runZipOperation('Expand', [archive], root '\expanded', false, false) = 0, 'The dialog-created ZIP extracts')
    assert(FileRead(root '\expanded\test [1].txt', 'UTF-8') == 'Folder data Äß`n', 'The dialog-created ZIP puts the selected folder contents at its root')
    done := true
    WinClose(hwnd)
}
