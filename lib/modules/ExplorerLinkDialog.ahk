#Requires AutoHotkey v2.0

class ExplorerLinkDialog {
    static active := false
    static lastDraft := 0
    static typeLabels := Map('shortcut', 'Windows shortcut (.lnk)', 'junction', 'Directory junction',
        'hard', 'File hard link', 'symbolic', 'File symbolic link')

    __New(preferFileSystem, folder, owner) {
        folder := ExplorerLinkDialog.fullPath(folder)
        this.startFolder := DirExist(folder) ? RTrim(folder, '\') : ''
        draft := ExplorerLinkDialog.lastDraft
        if this.startFolder = '' || !draft || draft.folder != this.startFolder {
            initial := this.startFolder = '' ? '' : this.startFolder '\'
            draft := {target: initial, destination: initial, followsTarget: true,
                pendingFolder: '', fileType: 'hard'}
        }
        this.prefersShortcut := !preferFileSystem
        this.followsTarget := draft.followsTarget
        this.pendingFolder := draft.pendingFolder
        this.fileType := draft.fileType
        this.targetKind := ''
        this.gui := Gui('+Owner' owner, 'Create link')
        this.gui.SetFont('s10', 'Segoe UI')
        this.gui.AddText('xm', 'Points to')
        this.target := this.gui.AddEdit('xm w510 vLinkTarget', draft.target)
        this.gui.AddButton('x+8 yp-1 w72', 'File…').OnEvent('Click', (*) => this.browseTarget(false))
        this.gui.AddButton('x+6 yp w78', 'Folder…').OnEvent('Click', (*) => this.browseTarget(true))

        this.gui.AddText('xm y+14', 'Create at')
        this.destination := this.gui.AddEdit('xm w596 vLinkPath', draft.destination)
        this.gui.AddButton('x+8 yp-1 w70', 'Folder…').OnEvent('Click', (*) => this.browseDestination())

        this.gui.AddText('xm y+14', 'Link type')
        this.type := this.gui.AddDropDownList('xm w250 vLinkType', [])
        this.message := this.gui.AddText('xm w674 r2 cMaroon vLinkError')
        this.create := this.gui.AddButton('xm w92 Default', 'Create')
        this.gui.AddButton('x+8 w92', 'Cancel').OnEvent('Click', (*) => this.close())
        this.target.OnEvent('Change', (*) => this.update())
        this.destination.OnEvent('Change', (*) => this.destinationEdited())
        this.type.OnEvent('Change', (*) => this.linkTypeChanged())
        this.create.OnEvent('Click', (*) => this.submit())
        this.gui.OnEvent('Close', (*) => this.close())
        this.gui.OnEvent('Escape', (*) => this.close())

        this.update()
    }

    show() {
        this.gui.Show('AutoSize')
        ExplorerLinkDialog.active := this
        if !this.followsTarget && this.targetKind != ''
            this.destination.Focus()
        else
            this.target.Focus()
    }

    close() {
        ExplorerLinkDialog.lastDraft := this.startFolder = '' ? 0 : {
            folder: this.startFolder,
            target: this.target.Value,
            destination: this.destination.Value,
            followsTarget: this.followsTarget,
            pendingFolder: this.pendingFolder,
            fileType: this.fileType
        }
        this.gui.Destroy()
        ExplorerLinkDialog.active := false
    }

    pickedTarget(path) {
        ; A selected shortcut in the file picker supplies its original target.
        if this.linkType = 'shortcut' && path ~= 'i)\.lnk$' {
            try {
                FileGetShortcut(path, &resolved)
                if FileExist(resolved)
                    return resolved
            }
        }
        return path
    }

    browseTarget(folder) {
        this.gui.Opt('+OwnDialogs')
        initial := this.target.Value
        if !DirExist(initial)
            SplitPath(initial, , &initial)
        path := folder ? DirSelect(initial = '' ? '' : '*' initial, 2, 'Select the target folder')
            : FileSelect(3, initial, 'Select the target file')
        if path != '' {
            this.target.Value := this.pickedTarget(path)
            this.update()
        }
    }

    browseDestination() {
        this.gui.Opt('+OwnDialogs')
        initial := this.destination.Value
        if !DirExist(initial)
            SplitPath(initial, , &initial)
        path := DirSelect(initial = '' ? '' : '*' initial, 2, 'Select the link folder')
        if path != ''
            this.chooseDestinationFolder(path)
    }

    chooseDestinationFolder(path) {
        this.followsTarget := false
        this.pendingFolder := RTrim(path, '\') '\'
        this.destination.Value := this.pendingFolder
        this.update()
    }

    destinationEdited() {
        this.followsTarget := false
        this.pendingFolder := ''
        this.updateDestination()
    }

    linkType => this.typeIds[this.type.Value]

    linkTypeChanged() {
        selected := this.linkType
        this.prefersShortcut := selected = 'shortcut'
        if this.targetKind = 'file' && !this.prefersShortcut
            this.fileType := selected
        this.updateDestination()
    }

    updateLinkTypes(kind) {
        this.typeIds := kind = 'file' ? ['shortcut', 'hard', 'symbolic'] : ['shortcut', 'junction']
        preferred := this.prefersShortcut ? 'shortcut' : kind = 'file' ? this.fileType : 'junction'
        labels := [], selected := 1
        for index, type in this.typeIds {
            labels.Push(ExplorerLinkDialog.typeLabels[type])
            if type = preferred
                selected := index
        }
        this.type.Delete()
        this.type.Add(labels)
        this.type.Choose(selected)
    }

    update() {
        target := ExplorerLinkDialog.fullPath(this.target.Value)
        attributes := target = '' ? '' : FileExist(target)
        kind := attributes = '' ? '' : InStr(attributes, 'D') ? 'folder' : 'file'
        if kind != this.targetKind || this.type.Value = 0 {
            this.targetKind := kind
            this.updateLinkTypes(kind)
        }
        if this.followsTarget {
            this.destination.Value := this.target.Value
        } else if kind != '' && this.pendingFolder != '' {
            SplitPath(RTrim(target, '\'), &name, , , &baseName)
            if name = '' || name ~= 'i)^[a-z]:$'
                name := baseName := 'Drive ' SubStr(target, 1, 1)
            linkName := this.linkType = 'shortcut' ? (kind = 'folder' ? name : baseName) '.lnk' : name
            this.destination.Value := this.pendingFolder linkName
            this.pendingFolder := ''
        }
        this.updateDestination()
    }

    updateDestination() {
        this.message.Text := ''
        path := Trim(Trim(this.destination.Value), '"')
        this.create.Enabled := this.targetKind != '' && path != '' && !InStr('\/', SubStr(path, -1))
    }

    submit() {
        this.create.Enabled := false
        try {
            ExplorerLinkDialog.createLink(this.linkType, this.target.Value, this.destination.Value)
        } catch Error as err {
            this.message.Text := err.Message
            this.create.Enabled := true
            return
        }
        this.close()
    }

    static fullPath(input) {
        path := StrReplace(Trim(Trim(input), '"'), '/', '\')
        if !(path ~= 'i)^(?:[a-z]:\\|\\\\[^\\]+\\[^\\]+(?:\\|$))')
            || SubStr(path, 1, 4) = '\\.\' || path ~= '[<>"|?*\x00-\x1F]' || InStr(SubStr(path, 3), ':')
            return ''
        length := DllCall('GetFullPathNameW', 'Str', path, 'UInt', 0, 'Ptr', 0, 'Ptr', 0, 'UInt')
        if !length
            return ''
        buf := Buffer(length * 2)
        if !DllCall('GetFullPathNameW', 'Str', path, 'UInt', length, 'Ptr', buf, 'Ptr', 0, 'UInt')
            return ''
        return StrGet(buf, 'UTF-16')
    }

    static createLink(type, source, newPath) {
        target := this.fullPath(source)
        attrs := target = '' ? '' : FileExist(target)
        if attrs = ''
            throw Error('Choose an existing target file or folder.')
        path := this.fullPath(newPath)
        if path = '' || SubStr(path, -1) = '\'
            throw Error('Enter the full path of the new link, including its name.')
        if type = 'shortcut' && !(path ~= 'i)\.lnk$')
            path .= '.lnk'
        SplitPath(path, , &parent)
        if !DirExist(parent)
            throw Error('Choose an existing folder for the new link.')
        if FileExist(path)
            throw Error('That path is already in use. Choose a different name or folder.')

        switch type {
            case 'shortcut':
                this.createShortcut(target, path)
            case 'junction':
                if !InStr(attrs, 'D')
                    throw Error('Choose a folder for the junction.')
                this.createJunction(target, path, parent)
            case 'hard', 'symbolic':
                if InStr(attrs, 'D')
                    throw Error('Choose a file for this link type.')
                if type = 'hard' {
                    sourceVolume := this.volumeName(target)
                    destinationVolume := this.volumeName(parent)
                    differentVolume := 'A hard link requires both paths to be on the same volume. '
                        . 'Choose File symbolic link to link across volumes.'
                    if sourceVolume != '' && destinationVolume != '' && sourceVolume != destinationVolume
                        throw Error(differentVolume)
                    if !DllCall('CreateHardLinkW', 'Str', path, 'Str', target, 'Ptr', 0, 'Int') {
                        if A_LastError = 17
                            throw Error(differentVolume)
                        throw OSError()
                    }
                } else if !DllCall('CreateSymbolicLinkW', 'Str', path, 'Str', target, 'UInt', 2, 'UChar') {
                    if A_LastError = 1314
                        throw Error('Windows requires Developer Mode or the Create symbolic links privilege for this link.')
                    throw OSError()
                }
        }
    }

    static volumeName(path) {
        resolved := Explorer.resolveLink(path)
        if resolved != ''
            path := resolved
        length := StrLen(path) + 2
        mount := Buffer(length * 2)
        if !DllCall('GetVolumePathNameW', 'Str', path, 'Ptr', mount, 'UInt', length, 'Int')
            return ''
        volume := Buffer(100)
        if !DllCall('GetVolumeNameForVolumeMountPointW', 'Ptr', mount, 'Ptr', volume, 'UInt', 50, 'Int')
            return ''
        return StrGet(volume, 'UTF-16')
    }

    static createShortcut(target, path) {
        ; Save in runtime storage first. A non-replacing move also protects against
        ; a collision that appeared after the dialog validated the destination.
        candidate := Format('{}\shortcut_{}_{}_{}.lnk', App.runtimeDirectory,
            DllCall('GetCurrentProcessId'), A_TickCount, Random(100000, 999999))
        try {
            FileCreateShortcut(target, candidate)
            if !DllCall('MoveFileW', 'Str', candidate, 'Str', path, 'Int')
                throw OSError()
        } finally {
            if FileExist(candidate)
                FileDelete(candidate)
        }
    }

    static createJunction(target, path, parent) {
        resolvedTarget := Explorer.resolveLink(target)
        if resolvedTarget = ''
            resolvedTarget := target
        resolvedParent := Explorer.resolveLink(parent)
        if resolvedParent = ''
            resolvedParent := parent
        if !(resolvedTarget ~= 'i)^[a-z]:\\') || !(resolvedParent ~= 'i)^[a-z]:\\')
            throw Error('A junction requires two local paths.')
        for location in [resolvedTarget, resolvedParent]
            if DllCall('GetDriveTypeW', 'Str', SubStr(location, 1, 3), 'UInt') = 4
                throw Error('A junction requires two local paths.')
        if InStr(RTrim(resolvedParent, '\') '\', RTrim(resolvedTarget, '\') '\') = 1
            throw Error('Choose a location outside the junction target folder.')

        ; Mount point reparse buffer with null-terminated native and display paths.
        substitute := '\??\' resolvedTarget
        substituteBytes := StrLen(substitute) * 2
        displayBytes := StrLen(resolvedTarget) * 2
        dataLength := 8 + substituteBytes + 2 + displayBytes + 2
        if dataLength + 8 > 16384
            throw Error('The junction target path is too long.')
        data := Buffer(dataLength + 8, 0)
        NumPut('UInt', 0xA0000003, 'UShort', dataLength, 'UShort', 0,
            'UShort', 0, 'UShort', substituteBytes, 'UShort', substituteBytes + 2, 'UShort', displayBytes, data)
        StrPut(substitute, data.Ptr + 16, 'UTF-16')
        StrPut(resolvedTarget, data.Ptr + 16 + substituteBytes + 2, 'UTF-16')

        if !DllCall('CreateDirectoryW', 'Str', path, 'Ptr', 0, 'Int')
            throw OSError()
        created := false
        try {
            handle := DllCall('CreateFileW', 'Str', path, 'UInt', 0x40000000, 'UInt', 0, 'Ptr', 0,
                'UInt', 3, 'UInt', 0x02200000, 'Ptr', 0, 'Ptr')
            if handle = -1
                throw OSError()
            try {
                if !DllCall('DeviceIoControl', 'Ptr', handle, 'UInt', 0x000900A4, 'Ptr', data,
                    'UInt', data.Size, 'Ptr', 0, 'UInt', 0, 'UInt*', &bytes := 0, 'Ptr', 0, 'Int')
                    throw OSError()
                created := true
            } finally DllCall('CloseHandle', 'Ptr', handle)
        } finally {
            if !created && !DllCall('RemoveDirectoryW', 'Str', path, 'Int')
                throw Error('The junction could not be created. The new empty directory could not be removed.')
        }
    }
}
