# AHK Desktop Toolbox

Windows shortcuts for window positioning and sizing, File Explorer operations,
archives, text macros, shells and application launchers. The portable entry
point is [`Toolbox.ahk`](Toolbox.ahk). Add personal folder, application and
Secure Shell (SSH) bindings in an optional `Toolbox.local.ahk` beside it.

## Contents

- [Requirements and startup](#requirements-and-startup)
- [Shortcut reference](#shortcut-reference)
- [Window Manager](#window-manager)
- [File Explorer and file dialogs](#file-explorer-and-file-dialogs)
- [Archives](#archives)
- [Text markup](#text-markup)
- [Change text case](#change-text-case)
- [Shells and application launchers](#shells-and-application-launchers)
- [Settings and runtime data](#settings-and-runtime-data)
- [Limitations and open work](#limitations-and-open-work)
- [Development and verification](#development-and-verification)

## Requirements and startup

1. Install AutoHotkey **v2**. The current implementation was verified with
   AutoHotkey 2.0.31 and its 64-bit interpreter. AutoHotkey v1 is incompatible.
2. Keep `Toolbox.ahk`, `lib` and their contents together. Window Manager
   uses Windows graphics services and the included virtual-desktop library.
3. Install **PowerShell 7 or newer** for native ZIP operations and PowerShell
   shortcuts.
4. For optional folder, application and SSH launchers, copy
   [`Toolbox.local.ahk.example`](Toolbox.local.ahk.example) to
   `Toolbox.local.ahk` and set the desired destinations and commands.
   The example binds Win + Alt + D to Downloads. Empty entries leave the
   corresponding keys unbound.
5. Optionally copy [`settings.ini.example`](settings.ini.example) to
   `settings.ini` and uncomment values to change. Keep the section name
   `[setting]` unchanged.
6. Run `Toolbox.ahk`.
   Use the AutoHotkey tray menu to reload or exit. Reload after changing the
   source shortcut map; settings saved through the dialog apply immediately.

Run the main script with normal user rights. Denied window operations can
request a separate one-time elevated worker. The `admin_run_check` startup
reminder does not elevate the script. A second main instance replaces the
first because the entry point uses `#SingleInstance Force`.

Non-ZIP formats need the matching separately installed archiver; see
[Archives](#archives). Office, screenshot and SSH launchers require their
configured applications. Virtual-desktop compatibility depends on Windows
build support in the vendored library.

## Shortcut reference

`Numpad` means the physical numeric keypad. A digit in a grid sequence also
means a numpad digit. Other shortcuts use the normal keyboard unless marked.

### Window and settings controls

| Shortcut | Action |
| --- | --- |
| Win + numpad cell code | Move the active window without resizing. |
| Win + Ctrl + two numpad cell codes | Fit the active window between two corner cells. |
| Win + NumpadMultiply | Open the grid before typing; press again to cancel. |
| Win + Ctrl + NumpadMultiply | Open the Fit grid before entering the two corner codes; press again to cancel. |
| NumpadDecimal during grid input | Delete the last entered digit. |
| Esc during grid input | Cancel the current selection. |
| Win + Ctrl + NumpadDiv | Switch Window sizes and Screen fractions. |
| Win + Ctrl + NumpadAdd | Apply the next larger preset. |
| Win + Ctrl + NumpadSub | Apply the next smaller preset. |
| Win + NumpadDiv | Swap the active window's width and height. |
| Win + Alt + Page Up | Open Windows Snap layouts for the active window after releasing the shortcut. Use the dedicated Page Up key. |
| Win + Ctrl + Shift + Left | Move the window to the previous desktop and follow it. |
| Win + Ctrl + Shift + Right | Move the window to the next desktop and follow it. |
| Ctrl + Alt + Win + number-row digit | Use a retained legacy positioning alias for an available cell, up to nine. |
| Win + ScrollLock | Open Settings after releasing Win. |
| Ctrl + S in Settings | Validate and save every tab. |
| Win + F1 | Toggle the inherited diagnostic tooltip between `1` and `0`; a command browser is not implemented. |

Windows' own Win + Ctrl + Left/Right switches desktops. The script adds the
Shift variants that take the window along.

### Files, archives and text

| Shortcut | Action |
| --- | --- |
| Win + Z | Compress items from the active Explorer tab or supported file dialog. |
| Win + Shift + Z | Extract selected archives from that active view. |
| Win + Ctrl + Z | Compress items collected across Explorer shell views. |
| Win + Ctrl + Shift + Z | Extract archives collected across Explorer shell views. |
| Win + Alt + L | Open an item's target location, a selected text path or an application location. |
| Win + Alt + Ctrl + N | Create and select a text file in the active Explorer folder. |
| Win + Alt + Ctrl + L | Open the link dialog with Windows shortcut selected. |
| Win + Alt + Ctrl + J | Open the link dialog with a directory junction or file link selected. |
| Ctrl + Left Alt + T | Open the active Explorer folder in another tab of the same window. |
| Ctrl + Shift + T | Reopen the last closed Explorer tab's folder. |
| Win + Ctrl + N | Open the configured text editor. |
| Win + Ctrl + Shift + N | Open selected Explorer files in that editor. |
| Win + backtick | Wrap selected text in inline backticks, or insert one literal backtick. |
| Win + Shift + backtick | Wrap selected text in a fenced block, or insert three backticks. |
| Win + Caps Lock | Cycle the case of selected text or the word at the caret in a supported editor. |
| Win + `<` | Send Ctrl + NumpadAdd to the application, for example to autosize Explorer columns. |

### Shells, folders and application launchers

The folder bindings other than Recent Items and the Office, screenshot and SSH
bindings are examples for `Toolbox.local.ahk`. Use commands and paths installed
on your computer.

| Shortcut | Action or local binding example |
| --- | --- |
| Win + Ctrl + C | Open a normal Command Prompt. |
| Win + Ctrl + Shift + C | Open an administrator Command Prompt. |
| Win + Ctrl + P | Open a normal PowerShell session. |
| Win + Ctrl + Shift + P | Open an administrator PowerShell session. |
| Win + Alt + D | Navigate to the configured Downloads folder. |
| Win + Alt + I | Navigate to the configured Internal folder. |
| Win + Alt + P | Navigate to the configured Projects folder. |
| Win + Alt + Plus | Navigate to the configured Development folder; this is not NumpadAdd. |
| Win + Alt + Minus | Navigate to the configured Inbox folder. |
| Win + Alt + Period | Navigate to the configured Accounting folder. |
| Win + Alt + R | Navigate to Recent items, using `shell:recent`. |
| Win + Shift + X | Run the first configured SSH command. |
| Win + Ctrl + Shift + X | Run the second configured SSH command. |
| Win + F5 | Launch LibreOffice Writer. |
| Win + F6 | Launch LibreOffice Calc. |
| Win + F7 | Launch LibreOffice Impress. |
| Win + F8 | Launch LibreOffice Draw. |
| Win + Shift + F5 | Launch TextMaker. |
| Win + Shift + F6 | Launch PlanMaker. |
| Win + Shift + F7 | Launch Presentations. |
| Win + Ctrl + PrintScreen | Launch the configured screenshot editor. |
| Win + Ctrl + Alt + Home | Immediately request restart, forcibly closing applications. |
| Win + Ctrl + Alt + End | Immediately request shutdown, forcibly closing applications. |
| Win + Ctrl + Alt + PgDn | Request hibernation. |

Restart and shutdown invoke `shutdown` with `/f /t 0` and have no confirmation
dialog. Launcher targets are source mappings, not settings-dialog fields.

## Window Manager

### Grid numbering and input

The default grid is `3x3`. Columns and rows can differ, with at most 99 cells.
Equal rectangular cells divide the target monitor's work area after applying
the configured outer margins. Shared rounded boundaries keep cells aligned.

- If **both axes are at most three**, each cell uses one digit. On `3x3`,
  the numbers match the physical numpad with `7` at top-left and `1` at
  bottom-left. Smaller grids number only their own cells, starting at `1`
  at bottom-left.
- If **either axis exceeds three**, use two-digit codes with leading zeros.
  This includes `2x4`, `4x2` and `1x4`, even with fewer than ten cells.
- Two-digit codes increase from bottom-left, left to right, then upward.
  `00` is invalid.

```text
3x3                  5x4
7 8 9                16 17 18 19 20
4 5 6                11 12 13 14 15
1 2 3                06 07 08 09 10
                     01 02 03 04 05
```

Hold **Win** and enter one cell code to move without resizing: `7` on `3x3`,
or `07` on `5x4`. Smaller windows keep familiar edge alignment in outer cells.
Hold **Win + Ctrl** and enter two corners to move and resize: `1`, `9` on `3x3`,
or `01`, `20` on `5x4`. The inclusive rectangle can span several cells. Reversed
corners work; entering the same cell twice fits that cell. Application minimum
sizes can make the actual result exceed the selected cell.

The grid appears on the first numpad digit for both actions. Holding only the
modifiers shows nothing. Win + NumpadMultiply can open Move before typing;
add Ctrl for the Fit preview. The
last required digit executes the action; Enter is unnecessary. Move needs one
or two digits; Fit needs two or four. NumLock does not change the mapping.

Keep the required modifiers held through the sequence. There is no typing
deadline. NumpadDecimal corrects the last digit. Esc, early modifier release,
another keyboard action, a click or scroll, focus/target loss, or a grid/display
change cancels incomplete input. Unrelated actions pass through. Holding a
digit does not repeat it. Each new gesture captures the current foreground
root window; clicking it first is unnecessary.

### Feedback and visual editor

Movement happens before drawing, including immediate single-digit `3x3` moves.
Input feedback shows codes, partial input and orange selection outlines. Cell
interiors stay transparent. Completed Move feedback shows the configured grid
and all numbers with a dark-green outline of the actual window bounds. Completed
Fit feedback shows only that result outline. Completed feedback has no orange
selection or shortcut panel.

`slice_show_timeout` controls preview/result duration, not incomplete input.
Cancelled or superseded drawings are discarded; target loss clears feedback.
**Show grid lines** controls lines, not labels. A transparent line color, such
as the default `#ffffff00`, deliberately hides lines even with this switch on.

Open **Win + ScrollLock**, release Win and choose **Window Manager**. Its live
numbered preview uses configured lines, colors, number patterns, fonts and
margins, with orange selection and dark-green result samples. Column/row
spinners sit beside it. **Reset to 3x3** changes the draft; **Save settings** or
Ctrl + S validates and applies every tab. Previewing writes nothing. Invalid
syntax or more than 99 cells blocks saving. Unsupported hand-edited dimensions
fall back to `3x3` in memory with a warning, preserving the original file.
The grid footer identifies Win + ScrollLock.

### Size modes and presets

**Win + Ctrl + NumpadDiv** switches **Window sizes** and **Screen fractions**,
briefly showing the mode without changing bounds. Holding Divide does not
repeatedly toggle. **Win + Ctrl + NumpadAdd/NumpadSub** applies the next
larger/smaller preset in the active list.

- **Window sizes** keeps fixed pixel pairs in `window_sizes`, for example
  `640x480, 1280x800, 1920x1080`. Built-in entries range from `640x480` to
  `1920x1440`; the complete list is in the settings template.
- **Screen fractions** keeps percentage/hybrid pairs in `screen_fractions`.
  Defaults are `25%, 50%, 75%`. `50%` means half the monitor work area's width
  and half its height. `50%x80%` sets axes separately; `1280x80%` preserves
  legacy mixed pixel/percentage entries. The window's monitor supplies the area.

Presets sort by width, then height, with hard boundaries instead of wrapping.
Between presets, grow to the next larger entry or shrink to the largest entry
not exceeding both dimensions. Resizing keeps the center where possible; the
upper and left limits keep the window accessible.

Feedback shows the mode and selected preset, for example
`Window sizes · ↑ 1280 × 800 (WXGA)` or `Screen fractions · ↓ 25% · 1504 × 828`.
Names appear only for recognized exact pixel matches. If an application limits
the requested size, `Actual: width × height` identifies the result separately.
The panel is non-activating, click-through, on the target monitor, and cleared
on timeout or target loss.

Settings keeps two editable lists. **Window sizes** and **Screen fractions**
select the draft startup mode; Save writes both lists and that mode. Shortcut
switching changes the running session only. Saving makes the selected mode the
startup mode. When new keys are missing, legacy `dimensions` entries are split
in memory without overwriting that key or writing a startup migration.

### Orientation and virtual desktops

**Win + NumpadDiv** swaps visible frame width and height around the center. A
result too large for the target work area scales down uniformly and is clamped
to that area. Visible-frame calculations avoid drift from invisible borders.
Feedback shows `⇄` and the resulting outer dimensions. `cycle_dim_show`,
`cycle_dim_timeout` and the remaining `cycle_dim_*` fields control resize and
orientation feedback. Mode announcements use the same duration and typography.

**Win + Ctrl + Shift + Left/Right** moves the window to a neighboring virtual
desktop and follows it. First and last desktops are hard limits; it neither
wraps nor creates desktops.

### Windows Snap layouts

On Windows 11, press **Win + Alt + Page Up** on the dedicated Page Up key and
release the shortcut to request the native Snap layouts menu for the active
window. A focus change while the keys are held cancels the request. The menu
depends on Windows' Snap settings and the active window's support for snapping.

### Administrator windows

Denied operations can request a one-time elevated worker after physical
modifiers are released. Target identity, grid rectangles and size-mode inputs
are captured before consent. The main script stays unprivileged. Native consent
has no artificial timeout. Declining consent or losing/replacing the target does
not redirect the action to another window.

## File Explorer and file dialogs

### Duplicate and reopen tabs

On Windows 11, press **Ctrl + Left Alt + T** in File Explorer to open the active
folder in another tab of the same window. **Ctrl + Shift + T** opens the last
closed tab's folder in a new tab of the active Explorer window. Both the tab's
close button and **Ctrl + W** feed the history. The script keeps up to twenty
closed folders in memory for the running session. Press the shortcut again to
reopen an earlier folder.

### Navigate to a configured folder

Win + Alt folder shortcuts navigate the active Explorer tab, enter a path in a
supported Open/Save/Attach dialog and restore its file-list focus, or open an
Explorer window when another application or the desktop is active. Recent
items uses `shell:recent`. Standard dialogs and applications exposing an
Explorer shell view are recognized; other dialogs may not support this operation.

### Open file location

**Win + Alt + L** uses the first selected Explorer item. Shortcuts lead to their
targets even without a visible `.lnk`; junctions and directory symbolic links
are resolved. Search/Recent results lead to their actual folder. Explorer
navigates and selects in the same window; desktop items open a window. Ordinary
items already in their own folder, or an empty Explorer selection, do nothing.

Outside Explorer it tries the current Command Prompt directory, a supported
shell view's Open file location command, a selected existing drive/UNC text
path, then the application's executable folder. The selected-text fallback
restores the clipboard. PowerShell's session `$PWD` is not read. Context-menu
matching uses `ofl_regex`, recognizing English and German entries by default.

### Create files and links

**Win + Alt + Ctrl + N** creates and selects an empty `.txt` file in the active
Explorer filesystem folder. The default is `new.txt`; collisions produce
`new [ 01 ].txt`, using `txt_file_name` and `txt_file_number_padding`. Denied
creation can request a one-time helper. A selection timeout leaves the file intact.

**Win + Alt + Ctrl + L** preselects **Windows shortcut**.
**Win + Alt + Ctrl + J** preselects **Directory junction** for a folder and
a file link for a file. Use **Link type** to change the type in either dialog.
For a folder, choose a Windows shortcut or a directory junction. For a file,
choose a Windows shortcut, a hard link or a symbolic link. A file hard link
requires both paths to be on the same volume. A file symbolic link can span
volumes, subject to Windows symbolic link permissions. A junction connects
local folders and can span local volumes.

Both shortcuts open the same dialog. In a new Explorer folder, **Points to**
and **Create at** both start with that folder. **Create at** follows
**Points to** until you edit the destination or choose its folder. Reopening
the dialog from the same Explorer folder restores the last entries during the
current script session. Opening it from a different folder starts fresh.

Choose the original with **File…** or **Folder…**, or enter its full path.
Selecting an existing Windows shortcut in the file picker uses its target.
Choose the folder for the new link to fill in a suggested name, then edit the
full path as needed. Windows shortcuts use the `.lnk` extension. **Create**
requires an unused name in an existing folder.

### Default text editor

**Win + Ctrl + N** opens `default_text_editor`; **Win + Ctrl + Shift + N** opens
selected Explorer files in it. If the executable is missing, the script asks
for one and saves the chosen path immediately; cancelling stops the action.
The editor is activated after launch.
Its path can also be selected on the Explorer settings tab.

## Archives

### Selection and scope

Select files/folders and press **Win + Z** to compress, or archives and
**Win + Shift + Z** to extract. The Z bindings replace the former W bindings,
including their Ctrl variants. Use [Win + Alt + Page Up](#windows-snap-layouts)
for the Windows Snap layouts menu. Active-window commands restrict Explorer
selection to its active tab. Supported file dialogs copy actual filesystem
paths from the shell file list and restore the clipboard. Release modifiers
promptly: dialog selection has a separate two-second release allowance. A
changed target or unsupported virtual item cancels selection.

Ctrl variants collect Explorer shell views across windows, including other
views/tabs exposed by Windows; they do not collect arbitrary application-dialog
selections. `selected_items_only=1` selects items; `0` uses all items in the
Explorer folder and is unsupported in dialogs. Archive shortcuts explicitly set
active/all-window scope, overriding `search_all_explorers` for that invocation.
Those bindings assign the setting through the persistent settings accessor, so
using them can also update that INI value to the last chosen scope.
An unreadable active dialog does not fall back to unrelated Explorer selections.

### Names and existing output

A single item uses its basename plus the local date: `report.txt` becomes
`report-20261112.zip`. Folders use the same rule. Multiple inputs use the active
Explorer folder name, or the first input's parent when unavailable. Output goes
there. Empty names fall back to `no_name`.

- `archive_overwrite=ask`: Yes updates the archive; No chooses a numbered name.
- `auto-numbering`: choose a free suffix such as `-001`, its width controlled
  by `archive_number_padding`.
- `overwrite`: replace the existing archive.

When a single folder is selected for ZIP creation, its files and subfolders
appear directly at the ZIP root. With multiple selected items, each selected
file or folder appears under its own name. Updating a ZIP retains previously
stored paths.

Native ZIP compression stages and checks a candidate before replacement,
preserving an old ZIP if candidate creation fails. Updates retain existing
entries and update/add supplied inputs. External archivers follow their own
behavior; the native ZIP replacement guarantee does not extend to those tools.
ZIP creation and extraction open a visible PowerShell 7 window with the native
archive progress bar, operation stage and destination. The window closes when
the operation finishes; completion and failure are then reported in dialogs.
The native percentages count files rather than processed bytes.
WinRAR and 7-Zip use their own graphical progress windows.

Extraction creates a directory named after each archive without its extension.
Inputs from different folders use an available active Explorer folder as their
common destination, otherwise their own parent. Existing extracted files can
be overwritten. The folder is not first deleted, so unrelated files may remain.

### Formats and dependencies

| Format | Implementation and requirement |
| --- | --- |
| ZIP | PowerShell 7 Compress-Archive and Expand-Archive, using literal filesystem paths. |
| RAR | Installed WinRAR under a standard Program Files location. |
| Other formats: `7z`, `xz`, `wim`, `tar` | Installed 7-Zip, using `7zG.exe` under a standard Program Files location. |
| Gzip, bzip2 | The same 7-Zip provider; creation writes `.gz` and `.bz2` extensions. |

`archive_extension` chooses the creation format; extraction dispatches by
extension without case sensitivity. `zip_alike_files` currently routes listed
extensions through WinRAR. It is not format detection and does not establish
that an ISO is a ZIP container. Its literal legacy default is `iso,docx,xslx`;
`xslx` is not `xlsx`. Configure the actual extensions needed. Provider-specific
format restrictions still apply.

## Text markup

**Win + backtick** inserts inline markers; **Win + Shift + backtick** inserts
block markers. Without a selection, one or three literal backticks are inserted.
With selected text, delimiters outgrow its longest backtick run so nested
markup survives. Indentation, inner spaces and boundary line breaks are kept;
block delimiters occupy their own lines.

The action waits for physical modifier release without a deadline or follow-up
key. A window/control change cancels it. Standard edit controls expose their
selection directly; Scintilla can report no selection; other applications use
copy/paste and restore the clipboard. In that fallback, application copy
semantics apply: copying a whole line without a selection can supply that line.
Literal text avoids arming a layout dead key. Concurrent macro runs are ignored
until the current action completes or cancels.

## Change text case

Select text and press **Win + Caps Lock** repeatedly to cycle through lowercase,
capitalized word initials and uppercase. For example, `guten morgen` becomes
`Guten Morgen`, then `GUTEN MORGEN`, then `guten morgen` again. Mixed case goes
to uppercase. The selection stays in place. Spaces, punctuation and line breaks
are preserved.

With no selection, the macro changes only the word at the caret and keeps the
caret in that word. It supports writable Unicode Windows Edit controls, plain
text Rich Edit controls and UTF-8 Scintilla editors such as Notepad++. It also
supports writable edit fields that expose selection and caret ranges through
Windows UI Automation, including the ChatGPT desktop composer. In Microsoft Word,
classic Outlook's message editor and Microsoft PowerPoint, the shortcut
invokes the application's own **Shift + F3** command.

Release both keys to apply the change. Switching focus cancels the gesture.
The shortcut preserves the Caps Lock state and restores the clipboard when
the editor uses it. Caps Lock by itself still toggles as usual.

## Shells and application launchers

Shells start in the active Explorer filesystem folder where available,
otherwise their last launch directory for the running session if still present,
then the normal launch context. Subsequent `cd` or `Set-Location` commands are
not tracked. Normal console geometry is remembered; administrator geometry is
not restored through another elevation request. Prompt markers and background
colors can differ for normal and administrator sessions.

PowerShell shortcuts and native ZIP operations use PowerShell 7. They look
for `pwsh.exe` in the standard installation directory and on the executable
search path. Administrator shell shortcuts request native consent.

Office, SSH, screenshot and folder destinations can be defined in the local
binding file. The column-width shortcut sends
a command to the active application and requires it to support that command.

## Settings and runtime data

Use **Win + ScrollLock** and the General, Explorer, Window Manager or Archive
Manager tabs. Save validates all tabs before writing values and preserves
unknown keys. Most absent/invalid stored values use module defaults; malformed
grids receive the bounded fallback described above.

Settings lookup checks the working directory, then its parent. Running from
the repository selects its `settings.ini` predictably. That file is ignored by
Git. The versioned template catalogs defaults. See the
[Configuration reference](docs/CONFIGURATION.md) for every setting, its format,
persistence and compatibility behavior.

Temporary lists, ZIP candidates and elevation sources use `AUTOHOTKEY_RUNTIME_DIR`,
then a path from `runtime.local` beside the entry point, then the Windows temporary
directory. The directory is created as needed; `runtime.local` is ignored by Git.
Temporary operation files are removed after completion or failure. Run tests in
a dedicated temporary directory as described in the [Development guide](docs/DEVELOPMENT.md).

## Limitations and open work

- Legacy Ctrl + Alt + Win + number-row positioning and programmatic
  `stretchTarget` still use a shared cached grid. Numpad gestures and size
  overlays use the target monitor.
- Cells are equal rectangles with transparent interiors. Weighted columns,
  arbitrary shapes and cell fills are outside the current implementation.
- Grid margins apply only at the edges of the work area.
- The virtual-desktop shortcut moves to the previous or next desktop.
  Virtual-desktop internals vary by Windows build. Synthetic geometry checks
  do not measure physical mixed-DPI hardware behavior.
- Shell navigation/file-appearance waits are bounded, generally to ten seconds.
  Unavailable or slow locations can prevent navigation or selection.
- Thunderbird attachment-dialog archiving still needs an application-specific
  check.
- The Windows Snap layouts shortcut and the archive shortcut still need a
  joint live test in the running script.
- Win + F1 is a diagnostic toggle, not a command-list interface.

## Development and verification

The [Development guide](docs/DEVELOPMENT.md) describes module responsibilities,
extension hooks, settings contracts, test commands and live-hotkey arguments.
It distinguishes automated and synthetic checks from physical acceptance.

The regression suite and live fixtures cover different parts of the workflow.
Use the relevant fixture for the change and record the specific checks that
passed on the Windows and AutoHotkey versions tested.

The virtual-desktop library and Windows graphics references are listed in
[Third-party notices](THIRD-PARTY.md).
