#Requires AutoHotkey v2.0
#Warn VarUnset, StdOut
#Warn Unreachable, StdOut
#NoTrayIcon
global AHK_WINDOW_ACTION_WORKER := true
#Include ..\lib\App.ahk
#Include ..\lib\modules\WindowManager.ahk

assert(condition, message) {
    if !condition
        throw Error(message)
    FileAppend('PASS ' message '`n', '*', 'UTF-8')
}
global fixtureHwnd := 0
try {
    root := A_Args[1] '\grid-runtime'
    DirCreate(root)
    SetWorkingDir(root)
    DetectHiddenWindows(true)
    SetWinDelay(-1)
    IniWrite('3x3', 'settings.ini', 'setting', 'slice_matrix')
    IniWrite('0', 'settings.ini', 'setting', 'admin_run_check')
    fixture := Gui('-DPIScale +ToolWindow', 'AutoHotkey hidden timing fixture')
    fixture.Show('Hide x100 y100 w600 h400')
    fixtureHwnd := fixture.Hwnd
    try {
        started := A_TickCount
        SlowDrawingSelector.started := started
        SlowDrawingSelector.digit('move', 2, 0x050)
        elapsed := SlowDrawingSelector.movedAt - started
        FileAppend('MEASURE compact_move_ms=' elapsed '; paint_started_ms='
            . (SlowDrawingSelector.paintAt ? SlowDrawingSelector.paintAt - started : -1) '`n', '*', 'UTF-8')
        cancellationError := ''
        try CancelDuringDrawingSelector.digit('fit', 5, 0x04C)
        catch Error as err
            cancellationError := err.Message
        Sleep(80)
        if cancellationError
            FileAppend('REPRODUCED cancellation_error=' cancellationError '`n', '*', 'UTF-8')
        assert(!cancellationError, 'Cancellation during drawing never dereferences a cleared session')
        assert(!CancelDuringDrawingSelector.active && !CancelDuringDrawingSelector.lastError,
            'The interrupted drawing leaves no active gesture or hidden callback error')
        assert(SlowDrawingSelector.movedAt && (!SlowDrawingSelector.paintAt
            || SlowDrawingSelector.movedAt <= SlowDrawingSelector.paintAt),
            'A compact-grid move reaches the native window before a slow renderer')
        assert(elapsed < 100, 'Slow overlay drawing adds no delay to compact-grid movement')
        LiveSelector.target := fixtureHwnd
        LiveSelector.options()
        draft := LiveSelector.options(), draft.slice_matrix := '5x4'
        assert(LiveSelector.options().slice_matrix = '3x3', 'Preview drafts do not modify cached settings')
        IniWrite('5x4', 'settings.ini', 'setting', 'slice_matrix')
        assert(LiveSelector.options().slice_matrix = '5x4', 'A saved grid invalidates the settings cache')
        IniWrite('2x4', 'settings.ini', 'setting', 'slice_matrix')
        assert(LiveSelector.options().slice_matrix = '2x4', 'Same-length INI edits are detected within the same second')
        IniWrite('3x3', 'settings.ini', 'setting', 'slice_matrix')
        IniWrite('5000', 'settings.ini', 'setting', 'slice_show_timeout')
        LiveSelector.options()
        originalForeground := DllCall('GetForegroundWindow', 'Ptr')
        started := A_TickCount
        LiveSelector.digit('move', 7, 0x047)
        nativeElapsed := A_TickCount - started
        FileAppend('MEASURE production_compact_move_ms=' nativeElapsed '`n', '*', 'UTF-8')
        assert(!LiveSelector.active && LiveSelector.pending && LiveSelector.pending.kind = 'result',
            'The production compact-grid action finishes before its result is painted')
        WindowManager.winGetPosEx(&moved, fixtureHwnd)
        monitor := GridLayout.monitor(fixtureHwnd)
        assert(Abs(moved.visible.x - monitor.left) <= 2 && Abs(moved.visible.y - monitor.top) <= 2,
            'The production compact-grid path moves the visible frame immediately')
        assert(nativeElapsed < 150, 'The complete native compact-grid path returns within the responsiveness budget')
        paintStarted := A_TickCount
        LiveSelector.paint()
        FileAppend('MEASURE result_draw_ms=' (A_TickCount - paintStarted) '`n', '*', 'UTF-8')
        assert(!LiveSelector.errors.Length && DllCall('IsWindowVisible', 'Ptr', GridOverlay.ui.Hwnd),
            'Deferred result drawing preserves coloured feedback without callback errors')
        assert(DllCall('GetForegroundWindow', 'Ptr') = originalForeground, 'Deferred rendering never activates the fixture')
        LiveSelector.cancel()

        second := Gui('-DPIScale +ToolWindow', 'AutoHotkey second hidden foreground fixture')
        second.Show('Hide x250 y250 w600 h400')
        try {
            WindowManager.winGetPosEx(&beforeFirst, fixtureHwnd)
            LiveSelector.target := second.Hwnd
            LiveSelector.release(0x047)
            LiveSelector.digit('move', 7, 0x047)
            assert(LiveSelector.lastTarget = second.Hwnd, 'Each new gesture captures the current foreground target without a click')
            WindowManager.winGetPosEx(&afterFirst, fixtureHwnd)
            WindowManager.winGetPosEx(&afterSecond, second.Hwnd)
            assert(afterFirst.actual.x = beforeFirst.actual.x && afterFirst.actual.y = beforeFirst.actual.y
                && Abs(afterSecond.visible.x - GridLayout.monitor(second.Hwnd).left) <= 2,
                'Changing foreground providers moves only the newly captured window')
            LiveSelector.cancel()
        } finally {
            second.Destroy(), LiveSelector.target := fixtureHwnd
        }

        LiveSelector.held := false
        LiveSelector.digit('move', 3, 0x051, true)
        assert(LiveSelector.pending && LiveSelector.pending.kind = 'result',
            'A dispatched one-digit chord still commits when Win was released after its key-down')
        LiveSelector.cancel()
        IniWrite('5x4', 'settings.ini', 'setting', 'slice_matrix')
        LiveSelector.digit('move', 0, 0x052, true)
        assert(!LiveSelector.active && !LiveSelector.pending,
            'Releasing Win cannot start a partial larger-grid selection')
        LiveSelector.held := true
        IniWrite('3x3', 'settings.ini', 'setting', 'slice_matrix')

        originalText := GridOverlay.GetOwnPropDesc('text')
        try {
            GridOverlay.DefineProp('text', {Call: hideDuringText})
            layout := GridLayout.build('3x3', {left: 0, top: 0, right: 900, bottom: 600})
            shown := GridOverlay.render(layout, GridInput(9, 1, 'fit'), LiveSelector.options())
            assert(!shown && !DllCall('IsWindowVisible', 'Ptr', GridOverlay.ui.Hwnd),
                'A render cancelled from inside GDI drawing cannot show an orphaned surface')
            GridOverlay.DefineProp('text', {Call: failDuringText})
            LiveSelector.begin('fit', false)
            LiveSelector.active.input.digit('5')
            LiveSelector.schedule(LiveSelector.active)
            LiveSelector.paint()
            assert(LiveSelector.errors.Length = 1 && InStr(LiveSelector.errors[1], 'Injected renderer failure')
                && !LiveSelector.active && !DllCall('IsWindowVisible', 'Ptr', GridOverlay.ui.Hwnd),
                'A renderer exception clears its session and markings before reporting the error')
            LiveSelector.errors := []
        } finally {
            GridOverlay.DefineProp('text', originalText)
        }
        LiveSelector.begin('fit', false)
        LiveSelector.active.input.digit('5')
        LiveSelector.schedule(LiveSelector.active)
        staleFrame := LiveSelector.pending
        LiveSelector.cancel()
        LiveSelector.pending := staleFrame
        LiveSelector.paint()
        assert(!DllCall('IsWindowVisible', 'Ptr', GridOverlay.ui.Hwnd),
            'A queued frame from an older session is discarded after cancellation')
        IniWrite('5x4', 'settings.ini', 'setting', 'slice_matrix')
        LiveSelector.begin('fit', false)
        LiveSelector.active.input.digit('0')
        LiveSelector.schedule(LiveSelector.active)
        firstFrame := LiveSelector.pending
        LiveSelector.active.input.digit('1')
        LiveSelector.schedule(LiveSelector.active)
        assert(!LiveSelector.frameAlive(firstFrame) && LiveSelector.frameAlive(LiveSelector.pending)
            && firstFrame.input.buffer = '0' && LiveSelector.pending.input.buffer = '01',
            'Only the latest immutable input frame can be published within a gesture')
        LiveSelector.cancel()
        IniWrite('3x3', 'settings.ini', 'setting', 'slice_matrix')
        GridOverlay.lease := {guard: renewSurfaceDuringExpiry, deadline: A_TickCount + 5000, target: fixtureHwnd}
        GridOverlay.checkExpiry()
        assert(DllCall('IsWindowVisible', 'Ptr', GridOverlay.ui.Hwnd),
            'An older expiry callback cannot hide a newly published surface')
        LiveSelector.cancel()
        LiveSelector.begin('fit', false)
        oldObserver := LiveSelector.active.observer
        LiveSelector.cancel()
        LiveSelector.begin('fit', false)
        currentSession := LiveSelector.active
        previousCritical := Critical('On')
        try {
            LiveSelector.held := false
            LiveSelector.down[0x052] := true
            LiveSelector.keyUp(oldObserver, 0x5B, 0x052)
            assert(LiveSelector.current(currentSession) && LiveSelector.down.Has(0x052),
                'A stopped observer cannot cancel a newer gesture or release its debounce state')
            LiveSelector.held := true
        } finally {
            LiveSelector.held := true
            Critical(previousCritical)
        }
        LiveSelector.cancel()
        LiveSelector.begin('fit', false)
        LiveSelector.active.input.digit('5')
        LiveSelector.schedule(LiveSelector.active)
        LiveSelector.paint()
        assert(DllCall('IsWindowVisible', 'Ptr', GridOverlay.ui.Hwnd), 'A held partial selection keeps its coloured feedback')
        LiveSelector.held := false
        GridOverlay.checkExpiry()
        assert(!DllCall('IsWindowVisible', 'Ptr', GridOverlay.ui.Hwnd),
            'The overlay independently clears released input even before the selector watchdog runs')
        LiveSelector.watch()
        assert(!LiveSelector.active && !LiveSelector.errors.Length, 'Release finishes with no active state or callback error')
    } finally {
        SlowDrawingSelector.cancel()
        CancelDuringDrawingSelector.cancel()
        LiveSelector.cancel()
        GridOverlay.destroy()
        fixture.Destroy()
    }
} catch Error as err {
    FileAppend(err.Message ' at ' err.File ':' err.Line '`n', '**', 'UTF-8')
    ExitApp(1)
}
ExitApp(0)

class FixtureSelector extends GridSelector {
    static revision := 0
    static lastError := ''
    static feedback(err) => this.lastError := err.Message
    static foreground() {
        global fixtureHwnd
        return fixtureHwnd
    }
    static validModifiers(*) => true
    static validSession(*) => IsObject(this.active)
    static begin(action, *) {
        global fixtureHwnd
        values := GridSelector.options()
        layout := GridLayout.build('3x3', {left: 0, top: 0, right: 900, bottom: 600})
        this.revision++
        this.active := {id: this.revision, hwnd: fixtureHwnd, pid: WinGetPID(fixtureHwnd),
            className: WinGetClass(fixtureHwnd), values: values, layout: layout,
            input: GridInput(9, 1, action), nextLayoutCheck: A_TickCount + 1000}
        return true
    }
}
class SlowDrawingSelector extends FixtureSelector {
    static started := 0
    static movedAt := 0
    static paintAt := 0
    static render(*) {
        this.paintAt := A_TickCount
        Sleep(250)
    }
    static commit(*) {
        global fixtureHwnd
        WinMove(150, 150, , , fixtureHwnd)
        this.movedAt := A_TickCount
        this.cancel()
    }
}
class CancelDuringDrawingSelector extends FixtureSelector {
    static render(*) => this.cancel()
}
class LiveSelector extends GridSelector {
    static target := 0
    static held := true
    static errors := []
    static down := Map()
    static lastTarget := 0
    static foreground() => this.target
    static validModifiers(*) => this.held
    static feedback(err) => this.errors.Push(err.Message)
    static begin(action, show := true, dispatched := false) {
        accepted := super.begin(action, show, dispatched)
        if accepted {
            this.lastTarget := this.active.hwnd
            ; This hidden-window suite supplies foreground/modifier state and
            ; invokes observer callbacks explicitly. Physical input belongs to
            ; GridInput.ahk; unrelated user typing must not cancel this fixture.
            this.active.observer.Stop()
        }
        return accepted
    }
}
hideDuringText(*) {
    GridOverlay.hide()
    return 0
}
failDuringText(*) {
    throw Error('Injected renderer failure')
}
renewSurfaceDuringExpiry(*) {
    global fixtureHwnd
    layout := GridLayout.build('3x3', {left: 0, top: 0, right: 900, bottom: 600})
    lease := {guard: (*) => true, deadline: A_TickCount + 5000, target: fixtureHwnd}
    GridOverlay.render(layout, GridInput(9, 1), GridSelector.options(), 'Fresh result', 0, lease)
    return false
}
