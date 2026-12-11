# Development and verification

Return to the [user guide](../README.md) or [configuration reference](CONFIGURATION.md).
The application entry point and user-facing behavior remain separate from
the reusable modules and owned test fixtures.

## Source structure

```text
Toolbox.ahk                    Portable entry point and feature shortcut map
Toolbox.local.ahk.example      Template for local folder and program bindings
lib/App.ahk                    Module registry, settings, dialogs, GDI+ helpers
lib/modules/Explorer.ahk       Shell views, paths, files, editors, shell launchers
lib/modules/ArchiveManager.ahk Selection, archive names and provider dispatch
lib/Archive.ps1                PowerShell 7 ZIP compression and extraction
lib/modules/WindowManager.ahk  Native geometry, size cycling, worker dispatch
lib/modules/GridSelector.ahk   Grid model, gesture controller, overlays, editor
lib/modules/WindowSizes.ahk    Independent size presets and compact feedback
lib/modules/Macro.ahk          Backtick formatting and shared focus and modifier checks
lib/modules/TextCase.ahk       Case rotation with native editor ranges
lib/modules/TextCaseAccessibility.ahk  Case rotation in UI Automation edit fields
lib/WindowsGraphics.ahk        Windows drawing calls for overlays and test captures
lib/VD.ah2                     Vendored virtual-desktop implementation
tests/                        Validation, regression and interactive fixtures
```

Core is included before feature modules. `Explorer`, `WindowManager`,
`ArchiveManager` and `Macro` register with `App.register(Module)`. Grid and size
helper classes belong to Window Manager rather than registering separate tabs.
Removing a feature requires removing its include and the hotkeys that call it;
remove dependent modules too rather than leaving unresolved class references.
The [third-party notices](../THIRD-PARTY.md) identify the upstream code and license.

## Module interfaces

- A module owns a `static settings` descriptor with `tab` and `list` properties.
  Each setting declares its `name`, `control`, `verify` expression and default
  `value`. Visible fields also have a `label`.
- Supported controls include `checkbox`, `edit`, `number`, `file` and Window
  Manager's custom `grid`/`size_list` handling. File controls can specify picker
  `title` and `filter`. `hidden` retains INI-only fields; `internal` supplies a
  value owned by the custom layout. `newColumn` affects the generic layout.
- `preview` marks a field that can update a module's embedded preview.
  `persistDefault` ensures an explicitly saved default is written when a
  missing key would otherwise keep a legacy fallback active.
- `validateSettings(rawValues)` returns a map of field errors. All module
  validators run before any tab is written. Do not validate only parsed defaults:
  raw invalid grid/list input must block preview and persistence.
- `buildSettingsTab(dialog)` optionally supplies a custom layout while retaining
  common validation and saving. `onSettingsLoaded()` initializes dependent
  controls. `onSettingsSaved()` rebuilds derived state after all module values
  have been written. `settingsPreview(values)` and `cancelSettingsPreview()`
  update or invalidate preview state without writing user preferences.

The INI catalog follows module registration. Keep
[`settings.ini.example`](../settings.ini.example) aligned with declared names
and defaults. Keep private configuration and runtime overrides untracked.

## Feature implementation contracts

- Explorer item collection distinguishes active tabs, all shell views and
  dialog filesystem selections. Dialogs use clipboard file-drop paths rather
  than localized labels or reconstructed filenames. Clipboard and focus guards
  belong to that selection operation.
- Location resolution handles shortcuts/reparse points, selected existing text
  paths, Command Prompt working directories and executable-folder fallback.
  `configureDefaultEditor()` is an optional programmatic helper for the
  AutoHotkey Edit association; it is not a default bound shortcut or automatic
  side effect of opening an editor.
- Archive dispatch uses `ArchiveManager.zip()`/`unzip()`, not an
  `App.archiveManager` namespace. Native ZIP work calls `lib/Archive.ps1` with
  UTF-8 literal input lists, a candidate file and finally cleanup. Non-ZIP
  providers are separately installed applications. User-triggered ZIP work
  opens a visible PowerShell progress window. `runZipOperation` accepts a fifth
  `visible` argument for noninteractive fixtures; production calls keep its
  default `true`. The helper keeps stage feedback visible while the native
  archive cmdlets report file-based percentages. It expands a single directory
  into its immediate children before compression. Multiple inputs retain their
  individual names at the ZIP root.
- `WindowManager.openSnapLayouts()` waits for release in the original
  foreground window, then sends the native Win + Z chord at send level zero.
  The archive binding uses a keyboard hook so the forwarded chord reaches
  Windows while a physical Win + Z press creates an archive.
- `GridLayout` parses supported dimensions, computes shared rounded boundaries,
  cell labels/spans and target-monitor geometry. `GridInput` owns digit-buffer
  state and correction independently of Windows hooks.
- `GridSelector` captures the foreground target and layout once per gesture,
  observes cancellation, executes native geometry before rendering, and schedules
  only current immutable frames. Stopped observers and stale drawings/expiry
  callbacks must not affect newer sessions.
- `GridOverlay` owns its drawing surface and validity/expiry guard.
  `GridSettingsEditor` reuses the cell renderer in an embedded draft preview.
  Neither preview nor mode switching may silently rewrite personal settings.
- `WindowSizePresets` reads/migrates legacy values in memory, selects a session
  mode and supplies labels. `SizeOverlay` owns each draw's temporary resources
  and publishes the latest valid panel. Its timer also clears on target loss.
- Window actions freeze their target identity and required arguments for a
  one-time elevated retry. Generated workers suppress global hotkeys and their
  own size overlay; the normal parent displays results. Native consent has no
  artificial timeout. The caller's token must remain unprivileged.
- `Macro` separates delimiter construction from selection backends. Physical
  modifier release has no gesture deadline. Copy/paste sends balanced modifier
  events; every path releases the busy flag and restores the saved clipboard.
- `TextCase` keeps the original selection or caret after applying a case
  change. Edit positions count UTF-16 code units, and Scintilla positions
  count UTF-8 bytes. Scintilla's clipboard and paste settings are restored
  after each operation.
- `TextCaseAccessibility` uses the focused editor's Windows UI Automation
  text ranges. It verifies the writable range and focus before sending the
  editor's paste command and restores the selection or caret when it confirms
  the resulting text.
- `App.state` is process-environment session state. `App.runtimeDirectory`
  resolves temporary storage. `App.runAsAdmin.ahkScript()` handles generic
  one-time elevation. `App.commandsGui` remains a diagnostic toggle;
  `App.language` has no implemented localization service.

## Noninteractive regression suite

Use PowerShell 7 from the repository directory and select a dedicated temporary
directory for the test fixtures and reports.

```powershell
$interpreter = Join-Path $env:ProgramFiles 'AutoHotkey\v2\AutoHotkey64.exe'
$testOutput = Join-Path ([IO.Path]::GetTempPath()) 'ahk-desktop-toolbox-regression'
.\tests\Run-Tests.ps1 -AutoHotkey $interpreter -RuntimeRoot $testOutput
```

The interpreter path is an example; use the actual v2 executable. The runner
validates the entry point and every AHK test, then runs `Core`, `SizePresets`,
`Grid` and `GridRuntime`, followed by `ArchiveProgress.ps1`. The latter captures
the actual ZIP cmdlet progress stream in an isolated runspace without opening
console windows. Coverage includes module/settings contracts, ZIP
round-trips, owned-window operations, generated workers, preset migration and
native settings buttons, all 473 supported matrices, pixel feedback, cancellation
and renderer-resource cleanup. Hidden-window fixtures substitute controlled
foreground/input providers; these are not physical-key acceptance tests.

The runner writes `verification.json`, captures diagnostics and removes its
`work` directory in a finally block. After inspecting an interrupted run, use
`-CleanupOnly` to remove its work directory. The runner checks the directory's
ownership marker before cleanup.

## Interactive fixture cases

[`Run-InteractiveTest.ps1`](../tests/Run-InteractiveTest.ps1) supports:

- `-Case Input`: a separate editor instance, temporary profile and synthetic
  text document; requires `-Editor` pointing to Notepad++. Checks inline/block
  edits, empty selections, cancellation, clipboard and modifier states.
- `-Case Dialog`: a real native file dialog and synthetic folder whose contents
  are archived and extracted for comparison.
- `-Case ArchiveProgress`: ZIP creation and extraction with the default visible
  PowerShell windows; checks that both windows appear, close after completion
  and preserve the synthetic folder contents. This case does not read a file
  dialog's selection or test Thunderbird.
- `-Case Permissions`: an owned elevated PowerShell console and the actual
  one-time worker. It waits for the user's native consent without a deadline.
- `-Case GridInput`: scan-code input with NumLock variants, partial input,
  correction, autorepeat and cancellation. `-ManualFocus` lets the user activate
  the test fixture rather than the runner forcing activation.

Every case also requires `-AutoHotkey` and `-RuntimeRoot`. Announce activation
and the intended return window before any focus change, allow time to finish
typing, and stop when the user changes focus or supplies unrelated input.
Do not silently reactivate a fixture. These tests own and remove their generated
files/processes; they must not use a user's real document as a fixture.

```powershell
$interpreter = Join-Path $env:ProgramFiles 'AutoHotkey\v2\AutoHotkey64.exe'
$testOutput = Join-Path ([IO.Path]::GetTempPath()) 'ahk-desktop-toolbox-grid-input'
.\tests\Run-InteractiveTest.ps1 -Case GridInput -ManualFocus -AutoHotkey $interpreter -RuntimeRoot $testOutput
```

## Test the already-running main

[`LiveSizeHotkeys.ahk`](../tests/LiveSizeHotkeys.ahk) registers no application
hotkeys. It sends level-one synthetic chords that the existing main handles,
using an owned normal-user fixture. Its positional arguments are:

1. An existing empty runtime output directory.
2. The production main process ID.
3. The expected foreground window handle before announced fixture activation.
4. The announced return-window handle, or zero for no explicit return.
5. Optional `orientation` to test only two orientation swaps and their expiry.

Without the last argument it also switches both preset families and exercises
Plus/Minus. It restores the original mode when safely possible. It stops on
physical input or a foreground change, never reclaims focus after interruption,
and releases only injected modifiers that are not physically held. Supply a
return-window handle only with consent to activate that window.

The driver waits for a newly published production panel before capturing it;
a fixed sleep can accidentally capture a preceding preset overlay. Orientation
expiry is measured while the fixture retains focus, so target-loss cancellation
cannot satisfy the timer check. Inspect cropped panels against the recorded
expected text, then remove those temporary images. `verification.json` records
checks, timings and fixture cleanup. The normal main is neither instrumented
nor restarted by this driver.

Synthetic routing, native geometry and pixel checks do not establish human
key timing, every application-specific dialog, hardware scaling or future
Windows-build compatibility. Record observed tests and user acceptance
separately, and close completed issues only after the relevant source is pushed.

### Snap layouts and archive acceptance

1. Enable Snap windows in Windows 11 and activate a resizable Explorer window
   containing a synthetic test file.
2. Press and release Win + Alt + Page Up on the dedicated Page Up key. Confirm
   that the Windows layout choices appear and dismiss them with Esc.
3. Select the test file and press Win + Z with ZIP selected as the archive
   format. Check the resulting archive name and verify its contents against the
   original. Use an isolated folder for both the input and the ZIP.
