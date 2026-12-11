#Requires AutoHotkey v2.0
#Warn VarUnset, StdOut
#Warn Unreachable, StdOut
#NoTrayIcon
#Include ..\lib\App.ahk
#Include ..\lib\modules\Explorer.ahk
#Include ..\lib\modules\ArchiveManager.ahk

assert(condition, message) {
    if !condition
        throw Error(message)
    FileAppend('PASS ' message '`n', '*', 'UTF-8')
}
InstallKeybdHook()
global archiveWindows := Map(), inputChanged := false
global inputTick := A_TickCount - A_TimeIdlePhysical
observeProgress() {
    global archiveWindows, inputChanged, inputTick
    if A_TickCount - A_TimeIdlePhysical > inputTick + 30
        inputChanged := true
    for operation, title in Map('Compress', 'AutoHotkey - Creating ZIP archive - progress-created.zip',
        'Expand', 'AutoHotkey - Extracting ZIP archive - progress-expanded') {
        if (hwnd := WinExist(title)) && DllCall('IsWindowVisible', 'Ptr', hwnd)
            archiveWindows[operation] := hwnd
    }
}
assertClosed(operation) {
    global archiveWindows
    assert(archiveWindows.Has(operation), operation ' displays a visible progress console')
    hwnd := archiveWindows[operation], deadline := A_TickCount + 1000
    while DllCall('IsWindow', 'Ptr', hwnd) && A_TickCount < deadline
        Sleep(20)
    assert(!DllCall('IsWindow', 'Ptr', hwnd), operation ' closes its progress console after completion')
}
try {
    root := A_Args[1]
    SetWorkingDir(root)
    input := root '\input [ä] $'
    DirCreate(input)
    content := ''
    Loop 5000
        content .= 'Archive contents Äß ' A_Index '`n'
    Loop 8
        FileAppend(content, input '\file [' A_Index '].txt', 'UTF-8-RAW')
    SetTimer(observeProgress, 20)
    archive := root '\progress-created.zip', expanded := root '\progress-expanded'
    assert(ArchiveManager.runZipOperation('Compress', [input], archive) = 0,
        'Default ZIP creation succeeds with visible progress enabled')
    if inputChanged
        throw Error('Physical input changed; test stopped without activating another window.')
    assertClosed('Compress')
    assert(ArchiveManager.runZipOperation('Expand', [archive], expanded) = 0,
        'Default ZIP extraction succeeds with visible progress enabled')
    if inputChanged
        throw Error('Physical input changed; test stopped without activating another window.')
    assertClosed('Expand')
    Loop 8
        assert(FileRead(expanded '\file [' A_Index '].txt', 'UTF-8') == content,
            'Visible ZIP round-trip preserves file [' A_Index '].txt')
} catch Error as err {
    FileAppend(err.Message ' at ' err.File ':' err.Line '`n', '**', 'UTF-8')
    ExitApp(1)
} finally {
    SetTimer(observeProgress, 0)
}
ExitApp(0)
