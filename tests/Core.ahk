#Requires AutoHotkey v2.0
#Warn VarUnset, StdOut
#Warn Unreachable, StdOut
#NoTrayIcon
global AHK_WINDOW_ACTION_WORKER := true
#Include ..\lib\App.ahk
#Include ..\lib\modules\Explorer.ahk
#Include ..\lib\modules\WindowManager.ahk
#Include ..\lib\modules\ArchiveManager.ahk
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
try {
root := A_Args[1]
DirCreate(root '\working')
SetWorkingDir(root '\working')
DetectHiddenWindows(true)
SetWinDelay(-1)
assert(App.modules.Length = 5, 'All four modules and the core register without recursion')
assert(App.setting.getPath() = 'settings.ini', 'Missing settings have a writable default filename')
assert(App.setting.slice_matrix = '3x3', 'Missing settings use module defaults')
assert(App.setting.default_text_editor = '', 'Explorer settings remain registered')
testLinkDialogPaths(root)
App.setting.admin_run_check := 0
assert(IniRead('settings.ini', 'setting', 'admin_run_check') = '0', 'A missing settings file can be created')
IniWrite('parent', root '\settings.ini', 'setting', 'test_source')
IniWrite('local', 'settings.ini', 'setting', 'test_source')
assert(App.setting.test_source = 'local', 'Local settings keep precedence over parent settings')
IniWrite('0x0', 'settings.ini', 'setting', 'slice_matrix')
assert(App.setting.slice_matrix = '3x3', 'Invalid grid settings fall back safely')
IniWrite('3x3', 'settings.ini', 'setting', 'slice_matrix')
IniWrite('0', 'settings.ini', 'setting', 'show_slice_border')
IniWrite('0', 'settings.ini', 'setting', 'cycle_dim_show')
IniWrite('25%,50%,75%', 'settings.ini', 'setting', 'dimensions')
App.setting.search_all_explorers := 1
allItems := SelectionProbeExplorer.getItems()
assert(allItems.Length = 1 && allItems[1] = A_WorkingDir '\all-mode-item.txt',
    'All-window archive mode retains its Explorer selection scope inside a dialog')
App.setting.search_all_explorers := 0
if WinActive('A') {
    activeItems := SelectionProbeExplorer.getItems()
    assert(activeItems.Length = 1 && activeItems[1] = A_WorkingDir '\dialog-item.txt',
        'Active-window archive mode reads only the active dialog selection')
}
literal := 'A"B' Chr(96) 'C`r`nUnicode: Äß; braces: {}'
literalScript := root '\literal.ahk'
literalOutput := root '\literal.txt'
FileAppend('FileAppend(' App.runAsAdmin.literal(literal) ', '
    . App.runAsAdmin.literal(literalOutput) ', "UTF-8-RAW")', literalScript, 'UTF-8-RAW')
assert(RunWait('"' A_AhkPath '" /ErrorStdOut=UTF-8 "' literalScript '"') = 0,
    'Quoted settings data compiles and executes without becoming code')
assert(FileRead(literalOutput, 'UTF-8') == literal, 'Quoted settings data round-trips exactly')

tick := Chr(96)
assert(Macro.wrapText('hello', false) = tick 'hello' tick, 'Inline backtick wrapping')
assert(Macro.wrapText('a' tick 'b', false) = tick tick 'a' tick 'b' tick tick, 'Nested backticks use a longer delimiter')
assert(Macro.wrapText('`r`n  hello `r`n', false) = '`r`n' tick '  hello ' tick '`r`n', 'Whitespace and boundary line breaks survive')
assert(Macro.wrapText('a', true) = tick tick tick '`r`na`r`n' tick tick tick, 'Block backtick wrapping')
assert(Macro.wrapText(tick tick tick, true) = Macro.sticks(4) '`r`n' Macro.sticks(3) '`r`n' Macro.sticks(4), 'Nested block fences remain valid')

lower := '  guten-morgen, tür und straße!`r`n`täpfel.'
title := '  Guten-Morgen, Tür Und Straße!`r`n`tÄpfel.'
upper := '  GUTEN-MORGEN, TÜR UND STRAẞE!`r`n`tÄPFEL.'
assert(TextCase.next(lower) == title && TextCase.next(title) == upper && TextCase.next(upper) == lower,
    'Case rotation preserves punctuation, spacing, line breaks and German letters')
assert(TextCase.next("don't stop") == "Don't Stop" && TextCase.next('gUTen Morgen') == 'GUTEN MORGEN',
    'Case rotation handles apostrophes and mixed case')
assert(TextCase.next('123?!') == '123?!' && TextCase.next('ä') == 'Ä' && TextCase.next('Ä') == 'ä',
    'Case rotation skips uncased text and cycles through distinct forms')
word := TextCase.wordAt('😊, e' Chr(0x301) 'tage!', 7)
assert(word[1] = 4 && word[2] = 10, 'Word ranges use UTF-16 offsets and retain combining marks')
word := TextCase.wordAt('rot,  blau', 5)
assert(word[1] = 5 && word[2] = 5, 'A caret in whitespace has no word range')
verifyEditCaseRotation()

window := Gui('-DPIScale +ToolWindow', 'AutoHotkey hidden regression fixture')
window.Show('Hide x100 y100 w600 h400')
hwnd := window.Hwnd
try {
    WinGetPos(, , &beforeWidth, &beforeHeight, hwnd)
    assert(WindowManager.windowAction('positionTarget', hwnd, 5), 'Normal-window positioning succeeds')
    WinGetPos(, , &width, &height, hwnd)
    assert(width = beforeWidth && height = beforeHeight, 'Positioning preserves window size')
    assert(WindowManager.windowAction('stretchTarget', hwnd, 1, 9), 'Two-corner stretching succeeds')
    WindowManager.winGetPosEx(&coords, hwnd)
    area := WindowManager.slicesInfo.workArea
    assert(Abs(coords.visible.w - (area.right - area.left)) <= 2
        && Abs(coords.visible.h - (area.bottom - area.top)) <= 2, 'Stretching covers the selected visible rectangle')
    assert(WindowManager.windowAction('cycleTarget', hwnd, 0), 'Dimension cycling succeeds')
    assert(WindowManager.windowAction('swapTarget', hwnd), 'Orientation swapping succeeds')
    assert(!WindowManager.cycleState.Has(hwnd), 'Orientation swapping clears stale cycle state')

    global capturedWorker := '', workerMode := 'success'
    originalWorker := App.runAsAdmin.GetOwnPropDesc('ahkScript')
    App.runAsAdmin.DefineProp('ahkScript', {Call: simulatedWorker})
    try {
        assert(DeniedWindowManager.windowAction('positionTarget', hwnd, 5), 'Access denied retries the complete operation')
        assert(InStr(capturedWorker, 'WindowManager.positionTarget(' hwnd), 'Worker keeps the original window and operation')
        assert(InStr(capturedWorker, 'WinGetPID(' hwnd ') != ' WinGetPID(hwnd)), 'Worker rejects replacement processes')
        assert(InStr(capturedWorker, 'AHK_WINDOW_ACTION_WORKER := true'), 'Worker mode disables global window hotkeys')
        workerScript := root '\window-worker.ahk'
        FileAppend(capturedWorker, workerScript, 'UTF-8-RAW')
        assert(RunWait('"' A_AhkPath '" /ErrorStdOut=UTF-8 /Validate "' workerScript '"') = 0,
            'Generated one-time worker validates')
        assert(RunWait('"' A_AhkPath '" /ErrorStdOut=UTF-8 "' workerScript '"') = 0,
            'Generated worker executes the original hidden-window action')
        workerMode := 'decline'
        assert(!DeniedWindowManager.windowAction('positionTarget', hwnd, 5), 'Declined elevation returns without an unhandled error')
        assert(!DeniedWindowManager.actionBusy, 'Declined elevation releases the operation lock')
    } finally {
        App.runAsAdmin.DefineProp('ahkScript', originalWorker)
    }
} finally {
    window.Destroy()
}

assert(!WindowManager.windowAction('positionTarget', 0, 5), 'Closed targets are ignored')
assert(App.powerShellExecutable() != '', 'ZIP operations and shell launchers select PowerShell 7 or newer')
DirCreate(root '\input [ä] $')
FileAppend('Content Äß`n', root '\input [ä] $\one [1].txt', 'UTF-8-RAW')
FileAppend('Second', root '\input [ä] $\two.txt', 'UTF-8-RAW')
DirCreate(root '\input [ä] $\subfolder')
FileAppend('Nested', root '\input [ä] $\subfolder\entry.txt', 'UTF-8-RAW')
archive := root '\output [ä] $.zip'
; Noninteractive fixtures keep the production progress console hidden.
assert(ArchiveManager.runZipOperation('Compress', [root '\input [ä] $'], archive, false, false) = 0,
    'A folder with Unicode, brackets, spaces and dollar signs compresses')
assert(ArchiveManager.runZipOperation('Expand', [archive], root '\expanded', false, false) = 0, 'ZIP extraction uses literal paths')
assert(FileRead(root '\expanded\one [1].txt', 'UTF-8') == 'Content Äß`n',
    'The single selected folder puts its files at the ZIP root')
assert(FileRead(root '\expanded\two.txt') == 'Second' && FileRead(root '\expanded\subfolder\entry.txt') == 'Nested',
    'All files are present and the selected folder retains its subfolders')
FileAppend('Replacement', root '\input [ä] $\two.txt')
assert(ArchiveManager.runZipOperation('Compress', [root '\input [ä] $'], archive, true, false) = 0,
    'Updating an existing archive succeeds')
assert(ArchiveManager.runZipOperation('Expand', [archive], root '\updated', false, false) = 0
    && FileRead(root '\updated\two.txt') = 'SecondReplacement',
    'An updated archive contains the changed file contents')
FileCopy(archive, root '\before-failure.zip')
assert(ArchiveManager.runZipOperation('Compress', [root '\missing.txt'], archive, false, false) != 0,
    'A missing input reports failure')
beforeArchive := FileRead(root '\before-failure.zip', 'RAW')
afterArchive := FileRead(archive, 'RAW')
assert(beforeArchive.Size = afterArchive.Size && DllCall('ntdll\RtlCompareMemory',
    'Ptr', beforeArchive, 'Ptr', afterArchive, 'UPtr', beforeArchive.Size, 'UPtr') = beforeArchive.Size,
    'A failed replacement preserves the previous archive')
assert(!GetFiles(App.runtimeDirectory '\archive*').Length, 'Input lists and staged ZIP files are cleaned')
} catch Error as err {
    failed(err)
}
ExitApp(0)

testLinkDialogPaths(root) {
    first := root '\link origin [ä]'
    second := root '\other origin'
    source := first '\original.txt'
    DirCreate(first)
    DirCreate(second)
    FileAppend('original', source, 'UTF-8-RAW')
    owner := Gui()
    dialog := 0
    junction := ''
    try {
        dialog := ExplorerLinkDialog(false, first, owner.Hwnd)
        assert(dialog.target.Value = first '\' && dialog.destination.Value = first '\' && !dialog.create.Enabled,
            'Both link fields start with the current Explorer folder')
        assert(dialog.type.Enabled && dialog.linkType = 'shortcut', 'The L dialog starts with an editable shortcut type')

        ControlSetText(source, dialog.target.Hwnd)
        assert(Explorer.waitWhile(() => dialog.destination.Value != source) && dialog.followsTarget,
            'The destination follows an edit to the original')
        customDestination := second '\my shortcut.lnk'
        ControlSetText(customDestination, dialog.destination.Hwnd)
        assert(Explorer.waitWhile(() => dialog.followsTarget), 'Editing the destination stops automatic following')
        ControlSetText(second, dialog.target.Hwnd)
        assert(Explorer.waitWhile(() => dialog.targetKind != 'folder') && dialog.destination.Value = customDestination,
            'Later original edits preserve an individually entered destination')

        dialog.close()
        dialog := ExplorerLinkDialog(true, first '\', owner.Hwnd)
        assert(dialog.target.Value = second && dialog.destination.Value = customDestination && !dialog.followsTarget,
            'Both hotkeys restore the previous draft from the same starting folder')
        assert(dialog.linkType = 'junction', 'The J dialog preselects a junction for a folder')
        ControlChooseString('Windows shortcut', dialog.type.Hwnd)
        assert(Explorer.waitWhile(() => !dialog.prefersShortcut) && dialog.linkType = 'shortcut'
            && dialog.target.Value = second && dialog.destination.Value = customDestination,
            'A type change from junction to shortcut preserves both paths')
        dialog.submit()
        dialog := 0
        FileGetShortcut(customDestination, &shortcutTarget)
        assert(shortcutTarget = second, 'The changed choice creates a Windows shortcut from the J dialog')

        dialog := ExplorerLinkDialog(true, second, owner.Hwnd)
        assert(dialog.target.Value = second '\' && dialog.destination.Value = second '\' && dialog.followsTarget,
            'The next Explorer folder starts a fresh draft')
        dialog.chooseDestinationFolder(first)
        chosenDestination := first '\other origin'
        assert(dialog.destination.Value = chosenDestination && !dialog.followsTarget,
            'Choosing a destination folder suggests a name and keeps that destination fixed')
        ControlSetText(source, dialog.target.Hwnd)
        assert(Explorer.waitWhile(() => dialog.targetKind != 'file') && dialog.destination.Value = chosenDestination,
            'A folder-picked destination stays fixed after an original edit')
        assert(dialog.linkType = 'hard' && dialog.typeIds.Length = 3, 'A file offers three compatible choices')
        ControlChooseString('File symbolic link', dialog.type.Hwnd)
        assert(Explorer.waitWhile(() => dialog.fileType != 'symbolic') && dialog.linkType = 'symbolic',
            'The file symbolic link remains selectable')

        dialog.close()
        dialog := ExplorerLinkDialog(false, first, owner.Hwnd)
        assert(dialog.target.Value = first '\' && dialog.destination.Value = first '\',
            'Returning after a different folder starts fresh again')
        ControlChooseString('Directory junction', dialog.type.Hwnd)
        assert(Explorer.waitWhile(() => dialog.prefersShortcut) && dialog.linkType = 'junction',
            'The L dialog can switch to a junction')
        junction := second '\test junction'
        ControlSetText(junction, dialog.destination.Hwnd)
        assert(Explorer.waitWhile(() => !dialog.create.Enabled), 'The junction is ready at the chosen destination')
        dialog.submit()
        dialog := 0
        assert(DirExist(junction) && Explorer.resolveLink(junction) = first,
            'The changed choice creates a directory junction from the L dialog')
    } finally {
        if dialog
            dialog.close()
        owner.Destroy()
        ExplorerLinkDialog.lastDraft := 0
        if junction != '' && DirExist(junction) && !DllCall('RemoveDirectoryW', 'Str', junction, 'Int')
            throw OSError()
    }
}

GetFiles(pattern) {
    files := []
    Loop Files pattern
        files.Push(A_LoopFileFullPath)
    return files
}
verifyEditCaseRotation() {
    fixture := Gui('+ToolWindow', 'Hidden case rotation test')
    library := DllCall('LoadLibraryW', 'Str', 'Msftedit.dll', 'Ptr')
    try {
        plain := fixture.AddEdit('r4 w300')
        rich := fixture.Add('Custom', 'ClassRICHEDIT50W +0x4 w300 h80')
        assert(SendMessage(0x459, 1, 0, rich.Hwnd) = 0, 'Rich Edit fixture uses plain text mode')
        for control in [plain, rich] {
            hwnd := control.Hwnd
            name := WinGetClass(hwnd)
            prefix := 'intro`r`n  '
            base := 'tür, straße'
            ControlSetText(prefix base '!', hwnd)
            start := StrLen(prefix) - (control = rich ? 1 : 0)
            end := start + StrLen(base)
            SendMessage(0xB1, start, end, hwnd)
            for expected in ['Tür, Straße', 'TÜR, STRAẞE', base] {
                changed := EditCaseTest.edit(fixture.Hwnd, hwnd)
                range := TextCase.editSelection(hwnd)
                text := StrReplace(ControlGetText(hwnd), '`r`n', '`r')
                assert(changed && text == 'intro`r  ' expected '!' && range[1] = start && range[2] = end,
                    name ' replaces and reselects ' expected)
            }
            caret := end - 1
            SendMessage(0xB1, caret, caret, hwnd)
            assert(EditCaseTest.edit(fixture.Hwnd, hwnd) && InStr(ControlGetText(hwnd), 'tür, Straße!', true),
                name ' replaces only the word at the caret after a line break')
            range := TextCase.editSelection(hwnd)
            assert(range[1] = caret && range[2] = caret, name ' restores the caret')
            SendMessage(0xCF, 1, 0, hwnd) ; EM_SETREADONLY
            assert(!EditCaseTest.edit(fixture.Hwnd, hwnd), name ' skips read-only text')
        }
    } finally {
        fixture.Destroy()
        if library
            DllCall('FreeLibrary', 'Ptr', library)
    }
}
class EditCaseTest extends TextCase {
    static canReplace(target, hwnd) => DllCall('IsChild', 'Ptr', target, 'Ptr', hwnd, 'Int')
}
class DeniedWindowManager extends WindowManager {
    static positionTarget(*) {
        throw OSError(5)
    }
}
class SelectionProbeExplorer extends Explorer {
    static explorerClass => '(?!)'
    static hostsShellView(*) => true
    static dialogItems(*) => [A_WorkingDir '\dialog-item.txt']
    static getExplorers() => [{Document: {SelectedItems: [{Path: A_WorkingDir '\all-mode-item.txt'}]}}]
}
simulatedWorker(this, source, *) {
    global capturedWorker, workerMode
    capturedWorker := source
    if workerMode = 'decline'
        throw OSError(1223)
    return 0
}
