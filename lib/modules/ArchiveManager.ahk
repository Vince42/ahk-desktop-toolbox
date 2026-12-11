;================================================================================
;=== ArchiveManager module => manages the zipping and unzipping operations
;================================================================================

#Requires AutoHotkey v2.0

class ArchiveManager {
    ; the settings this module owns, see App.settings for the shape
    static settings => {
        tab: 'Archive Manager',
        list: [
            { name: 'archive_extension', label: 'Archive exntension:`t', control: 'edit',
                verify: 'i)^(zip|rar|7z|xz|wim|tar|gzip|bzip2)$', value: 'zip' },
            { name: 'archive_overwrite', label: 'Archive overwrite:`t', control: 'edit',
                verify: 'i)^(ask|auto\-numbering|overwrite)$', value: 'ask' },
            { name: 'archive_number_padding', label: 'Archive number padding:`t', control: 'number',
                verify: '^\d+$', value: 3 },
            { name: 'zip_alike_files', label: 'Zip alike files:`t`t', control: 'edit',
                verify: '', value: 'iso,docx,xslx' },
        ]
    }
    ; use to auto-number while archiving
    static archiveAutoNumber(path) {
        SplitPath(path, , &arcdir, &arctype, &arcname)
        Loop {
            num := '-' Format('{:0' App.setting.archive_number_padding '}', A_Index)
            newpath := arcdir '\' arcname num '.' arctype
        } Until !FileExist(newpath)
        Return newpath
    }
    static runZipOperation(operation, files, destination, update := false, visible := true) {
        executable := App.powerShellExecutable()
        SplitPath(A_LineFile, , &moduleDir)
        script := moduleDir '\..\Archive.ps1'
        list := Format('{}\archive_{}_{}_{}.txt', App.runtimeDirectory,
            DllCall('GetCurrentProcessId'), A_TickCount, Random(100000, 999999))
        try {
            FileAppend(files.join('`n', ''), list, 'UTF-8-RAW')
            return RunWait('"' executable '" -NoLogo -NoProfile -NonInteractive -File "'
                . script '" -Operation ' operation ' -InputsPath "' list
                . '" -Destination "' destination '"' (update ? ' -Update' : ''), , visible ? '' : 'Hide')
        } finally {
            if FileExist(list)
                FileDelete(list)
        }
    }
    ; get the 7zip console executable path
    static sevenZipConsole() {
        path := EnvGet('ProgramFiles') '\7-Zip\7zG.exe'
        If !FileExist(path)
            path := EnvGet('ProgramFiles(x86)') '\7-Zip\7zG.exe'
        Return FileExist(path) ? path : ''
    }
    ; get the rar console executable path
    static raronsole() {
        path := EnvGet('ProgramFiles') '\WinRAR\WinRAR.exe'
        If !FileExist(path)
            path := EnvGet('ProgramFiles(x86)') '\WinRAR\WinRAR.exe'
        Return FileExist(path) ? path : ''
    }
    ; zip it
    static zip() {
        arctype := App.setting.archive_extension
        try files := Explorer.getItems()
        catch Error as err {
            MsgBox(err.Message, 'Compress', 0x30)
            return
        }
        If !files.Length {
            MsgBox('Please make sure to select some files before compressing!', 'Compress', 0x30)
            Return
        }
        arcnameext := ''                            ; only the single item branch fills this
        If files.Length = 1
            SplitPath(files[1], &arcnameext, &arcdir, , &arcname)
        Else {
            If !arcdir := Explorer.getPath()
                SplitPath(files[1], , &arcdir)
            SplitPath(arcdir, , , , &arcname)
            arcdir := RTrim(arcdir, '\')
            If !InStr(arcdir, '\') {
                arcname := DriveGetLabel(arcdir)
            }
        }

        If arcname = '' {
            arcname := arcnameext
        }

        If arcdir.startsWith('::{') {
            SplitPath(files[1], , &arcdir)
            SplitPath(arcdir, , , , &arcname)
        }

        If arcname = '' {
            arcname := 'no_name'
        }

        arcname := StrReplace(arcname, ':')
        today := FormatTime(, 'yyyyMMdd')
        arcname .= '-' today
        arcpath := arcdir '\' arcname '.' arctype

        flag := ''
        overwrite := false
        If FileExist(arcpath) {
            Switch App.setting.archive_overwrite, 0 {
                Case '', 'ask':
                    If 'Yes' != MsgBox(arcname ', already exist!`nDo you wish to update the archive?`nOtherwise an auto-numbering will be done.', 'Compress', 0x4 + 0x30)
                        arcpath := this.archiveAutoNumber(arcpath)
                Case 'auto-numbering', 'no', 'false', 0: arcpath := this.archiveAutoNumber(arcpath)
                ; only remembered here. deleting the archive at this point
                ; destroys it before it is even known whether a packer
                ; exists, and a missing WinRAR or 7zip then leaves neither
                ; the old archive nor a new one
                Case 'overwrite', 'yes', 'true', 1: overwrite := true
                Default:
                    MsgBox(
                        'Unhandled overwrite setting ( ' App.setting.archive_overwrite ' ), operation aborted!`n`n' .
                        'The possible options are:`n`n' .
                        'ask: asks to overwrite or not`n' .
                        "auto-numbering, no, false: append an auto incremental numbering index in case if duplication`n" .
                        "overwrite, yes, true: overwrites the file"
                        , 'Compress', 0x30
                    )
                    Return
            }
        }
        ; Array.remove() answers a new array instead of changing the one it
        ; is called on, so discarding the result removed nothing at all and
        ; the archive could end up among its own input files
        files := files.remove(arcdir)
        files := files.remove(arcpath)
        ;If 'Yes' != MsgBox('The following files will be compressed:`n`n' files.join('`n') '`n`nDo you wish to continue?', 'Confirm', 0x4 + 0x40)
        ;	Return
        switch arctype, 0 {
            case 'zip':
                rc := this.runZipOperation('Compress', files, arcpath, FileExist(arcpath) && !overwrite)
                If rc {
                    MsgBox('An error occured while compressing the archive!.`nError code: ' rc, 'Error', 0x30)
                    Return
                }
            case 'rar':
                If !rar := this.raronsole() {
                    Msgbox('You are trying to compress into a .' arctype ' but I were not able to find WinRAR installed on your system', 'Requirement', 0x30)
                    Return
                }
                If overwrite
                    FileDelete(arcpath)
                files := files.join(' ', '"')
                command := Format('"{}" a "{}" {} -ep1 {}', rar, arcpath, files, flag)
                If rc := RunWait(command) {
                    MsgBox('An error occured while compressing the archive!.`nError code: ' rc, 'Error', 0x30)
                    Return
                }
            case '7z', 'xz', 'wim', 'tar', 'gzip', 'bzip2':
                If !sevenZip := this.sevenZipConsole() {
                    Msgbox('You are trying to compress into a .' arctype ' but I were not able to find 7zip installed on your system', 'Requirement', 0x30)
                    Return
                }
                If overwrite
                    FileDelete(arcpath)
                files := files.join(' ', '"')
                arcpath := StrReplace(arcpath, '.bzip2', '.bz2')
                arcpath := StrReplace(arcpath, '.gzip', '.gz')
                command := Format('"{}" a -t{} "{}" {} {}', sevenZip, arctype, arcpath, files, flag)
                If rc := RunWait(command) {
                    MsgBox('An error occured while compressing the archive!.`nError code: ' rc, 'Error', 0x30)
                    Return
                }
            default:
                Msgbox('Unsuported extension!: "' arctype '"', 'compress', 0x30)
        }
        If !FileExist(arcpath) {
            MsgBox('Something went wrong!, the created archive is not found!: ' arcpath, 'Compress', 0x30)
        } else MsgBox('All done!`nThe compressed file: ' arcpath, 'Compress', 0x40)
    }
    ; unzip it
    static unzip() {
        try arcpaths := Explorer.getItems()
        catch Error as err {
            MsgBox(err.Message, 'Decompress', 0x30)
            return
        }
        arcdirall := ''
        if !Explorer.sameLocation(arcpaths)
            arcdirall := Explorer.getPath()
        flag := ''
        For arcpath in arcpaths {
            SplitPath(arcpath, , &arcdir, &arctype, &arcname)
            If StrSplit(App.setting.zip_alike_files, ',').exist(arctype)
                arctype := 'rar'
            arcdir := (arcdirall ? arcdirall '\' : arcdir '\') arcname
            Switch arctype, 0 {
                case 'zip':
                    If !DirExist(arcdir)
                        DirCreate(arcdir)
                    rc := this.runZipOperation('Expand', [arcpath], arcdir)
                case 'rar':
                    If !rar := this.raronsole() {
                        Msgbox('You are trying to decompress a .' arctype ' file but I were not able to find WinRAR installed on your system', 'Requirement', 0x30)
                        Return
                    }
                    command := Format('"{}" x "{}" "{}\" -o+ {}', rar, arcpath, arcdir, flag)
                    rc := RunWait(command)
                case '7z', 'xz', 'wim', 'tar', 'gz', 'bz2':
                    If !sevenZip := this.sevenZipConsole() {
                        Msgbox('You are trying to decompress a .' arctype ' file but I were not able to find 7zip installed on your system', 'Requirement', 0x30)
                        Return
                    }
                    command := Format('"{}" x "{}" -o"{}" -aoa {}', sevenZip, arcpath, arcdir, flag)
                    rc := RunWait(command)
                default:
                    rc := -1
            }
            if rc = -1
                return
            If rc {
                MsgBox('Something went wrong!, the archive was not successfully decompressed!:`n' arcpath '`n`nError code: ' rc, 'Error', 0x30)
                Return
            } else MsgBox('All done!`nFile: ' arcpath ' should be decompressed to:`n' arcdir, 'Decompress', 0x40)
        }
    }
}

; joins the module registry: the statement runs while the includes are being
; processed, so the module is known before any hotkey can fire
App.register(ArchiveManager)
