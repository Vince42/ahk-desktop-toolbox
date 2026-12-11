#Requires AutoHotkey v2.0

class ExplorerTabs {
    static shell := 0
    static watches := Map()
    static history := []
    static busy := false
    static scan := ObjBindMethod(this, 'watchOpenTabs')

    static start() {
        if this.shell || !Explorer.isWin11
            return
        try {
            this.shell := Explorer.shellWindows.Windows
            ComObjConnect(this.shell, this.ShellEvents())
        } catch {
            this.shell := 0
            return
        }
        OnExit(ObjBindMethod(this, 'stop'))
        this.watchOpenTabs()
    }

    static stop(*) {
        SetTimer(this.scan, 0)
        if this.shell
            try ComObjConnect(this.shell)
        for , watch in this.watches
            try ComObjConnect(watch.view)
        this.watches.Clear()
        this.shell := 0
    }

    class ShellEvents {
        WindowRegistered(*) => SetTimer(ExplorerTabs.scan, -50)
    }

    class TabEvents {
        __New(tab, view) {
            this.tab := tab
            this.view := view
            this.path := ExplorerTabs.location(view)
        }

        NavigateComplete2(*) => this.path := ExplorerTabs.location(this.view)

        OnQuit(*) => ExplorerTabs.remember(this)
    }

    static watchOpenTabs(*) {
        if !this.shell
            return
        try {
            for view in this.shell
                this.watch(view)
        }
    }

    static watch(view) {
        try {
            if WinGetClass(view.Hwnd) != 'CabinetWClass'
                return
            tab := Explorer.tabHandle(view)
            if !tab || this.watches.Has(tab)
                return
            watch := this.TabEvents(tab, view)
            ComObjConnect(view, watch)
            this.watches[tab] := watch
        }
    }

    static remember(watch) {
        if !this.watches.Has(watch.tab) || this.watches[watch.tab] != watch
            return
        this.watches.Delete(watch.tab)
        path := this.location(watch.view)
        if path = ''
            path := watch.path
        if path != '' {
            this.history.Push({path: path})
            if this.history.Length > 20
                this.history.RemoveAt(1)
        }
        try ComObjConnect(watch.view)
    }

    static location(view) {
        try {
            item := view.Document.Folder.Self
            path := item.Path
            if item.IsFileSystem || path ~= '^::\{'
                return path
        }
        return ''
    }

    static canOpen(path) => path != '' && (path ~= '^::\{' || DirExist(path))

    static open(duplicate) {
        if this.busy || !(frame := WinActive('ahk_class CabinetWClass'))
            return
        this.busy := true
        try {
            if duplicate {
                this.openInNewTab(frame, this.location(Explorer.getActiveExplorer(frame)))
                return
            }

            while this.history.Length && !this.canOpen(this.history[-1].path)
                this.history.Pop()
            if !this.history.Length
                return
            entry := this.history[-1]
            if this.openInNewTab(frame, entry.path) {
                ; Another tab can close while Explorer opens this one.
                for index, candidate in this.history {
                    if candidate = entry {
                        this.history.RemoveAt(index)
                        break
                    }
                }
            }
        } catch {
            ; Explorer can close while its tab state is being read.
        } finally {
            this.busy := false
            KeyWait('t')
        }
    }

    static childTabs(frame) {
        tabs := [], tab := 0
        while tab := DllCall('FindWindowExW', 'Ptr', frame, 'Ptr', tab, 'Str', 'ShellTabWindowClass', 'Ptr', 0, 'Ptr')
            tabs.Push(tab)
        return tabs
    }

    static openInNewTab(frame, path) {
        if !this.canOpen(path) || !WinActive(frame)
            return false
        tabs := this.childTabs(frame)
        if !tabs.Length
            return false
        existing := Map()
        for tab in tabs
            existing[tab] := true

        ; Explorer's New tab command, sent to the active tab without injecting keys.
        if !DllCall('PostMessageW', 'Ptr', tabs[1], 'UInt', 0x111, 'UPtr', 0xA21B, 'Ptr', 0, 'Int')
            return false

        deadline := A_TickCount + 4000
        opened := 0
        while A_TickCount < deadline && WinActive(frame) {
            tabs := this.childTabs(frame)
            if !tabs.Length
                return false
            if opened {
                if tabs[1] != opened
                    return false
                if this.location(view) = path
                    return true
            } else {
                added := 0
                for tab in tabs {
                    if existing.Has(tab)
                        continue
                    if added
                        return false
                    added := tab
                }
                if added && tabs[1] = added {
                    try {
                        view := Explorer.getActiveExplorer(frame)
                        if view && Explorer.tabHandle(view) = added {
                            this.watch(view)
                            if this.location(view) = path
                                return true
                            view.Navigate2(path)
                            opened := added
                        }
                    }
                }
            }
            Sleep(25)
        }
        return false
    }
}
