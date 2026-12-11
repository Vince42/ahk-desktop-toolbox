# Configuration reference

Return to the [user guide](../README.md). The versioned
[`settings.ini.example`](../settings.ini.example) contains every setting and
its literal built-in default. This guide explains the fields and interactions;
the module declarations remain authoritative for defaults and validation.

## File location and saving

The INI section is `[setting]`. The loader looks for `settings.ini` in the
working directory, then its parent. If neither exists, defaults apply and the
first write creates `settings.ini` in the working directory. Run the entry point
from its own directory to avoid selecting a different file accidentally.

The template comments out every assignment: copying it alone does not override
defaults. Uncomment only the entries to change. `settings.ini` is ignored by Git.
Unknown keys are preserved. Most invalid values fail their descriptor pattern
and fall back to the built-in default; the grid has additional validation.

Win + ScrollLock opens the dialog after Win is released. Its controls are a
draft. Save settings, or Ctrl + S while the dialog is active, validates all tabs
before writing any setting. Invalid fields block the whole save. Closing without
saving leaves the file unchanged. Direct INI editing does not edit hotkey bindings;
those are defined in the entry point. Hidden compatibility and shell-appearance
fields are edited in the INI rather than shown as dialog controls.

## General

- `admin_run_check`: `0` or `1`, default `1`. Show the startup reminder when the
  script runs without administrator rights. Dismissing its continuing reminder
  can save `0`. This field neither elevates the script nor enables scheduled
  administrator execution. The main window workflow supports normal user rights.

## Explorer

- `search_all_explorers`: `0` or `1`, default `1`. Select active-view or all-view
  scope for generic item collection. The four archive hotkeys explicitly set
  their own scope on invocation, so this is not an override of those bindings.
  Their assignments can persist this field to the INI as the last used scope.
- `selected_items_only`: `0` or `1`, default `1`. Collect the selected Explorer
  items, or all folder items when `0`. File-dialog archiving requires `1`.
- `txt_file_name`: base name for newly created `.txt` files, default `new`.
  The descriptor accepts letters, digits, spaces and underscores.
- `txt_file_number_padding`: nonnegative whole-number counter width, default
  `2`. Existing `new.txt` leads to names such as `new [ 01 ].txt`.
- `default_text_editor`: executable path, empty by default. The editor shortcuts
  ask for an executable when it is missing. A cancelled picker stops the command.
  Choosing an executable through that shortcut's picker saves the path immediately;
  changing the field in Settings instead waits for Save settings.
- `ofl_regex`: INI-only regular expression for the Open file location context-menu
  entry. The default recognizes English and German wording. Keep it nonempty and
  specific: an empty expression matches the first unrelated menu item.
- `shell_background`: INI-only normal-console RGB triple, default `00/00/3c`.
- `admin_shell_background`: INI-only administrator-console RGB triple, default
  `3c/00/00`. Both color triples use the shell's OSC palette sequence, not the
  grid color notation below.
- `shell_prompt_mark`: INI-only normal prompt marker, default `$`.
- `admin_shell_prompt_mark`: INI-only administrator prompt marker, default `#`.

Last shell launch directories and normal-window geometry are runtime session
state stored through the script's environment, not durable INI preferences.
They do not track every directory change inside a shell.

## Window Manager: grid

- `slice_matrix`: `columnsxrows`, default `3x3`. Each axis is between one and
  99 and their product must not exceed 99. Examples: `3x3`, `5x4`, `2x4`, `1x9`.
  The input requires the literal lowercase `x`, not a multiplication symbol.
  Both axes at most three use compact single-digit controls; a larger axis
  requires two-digit codes. The dialog's spinners edit this value together.
- `show_slice_border`: use `0` or `1`, default `1`. Hide/show grid lines. Codes
  and input guidance remain visible. This is independent of the line alpha.
- `slice_show_timeout`: nonnegative milliseconds, default `2000`, for completed
  grid feedback and explicit previews. It does not impose a deadline on partial
  code entry. A zero duration leaves no completed result display.
- `slice_border_width`: nonnegative whole-number grid-line width, default `2`.
- `slice_border_color`: line color, default `#ffffff00`. Its zero alpha means
  invisible lines, even when Show grid lines is checked. For opaque white lines
  use `#ffffff` or `#ffffffff`.
- `slice_num_pattern`: default `#`. A run of `#` is replaced by the complete
  cell code, including required leading zeros; `[#]` produces `[07]` on a
  two-digit grid. It changes the label, not the input code.
- `slice_num_color`: label color, default `yellow`.
- `slice_num_font`: installed font family for cell numbers, default `arial`.
- `slice_num_style`: font style, default `Bold`.
- `slice_num_size`: whole-number label font size, default `50`.
- `grid_margin_top`: nonnegative whole pixels removed at the top, default `0`.
- `grid_margin_bottom`: pixels removed at the bottom, default `0`.
- `grid_margin_left`: pixels removed at the left, default `0`.
- `grid_margin_right`: pixels removed at the right, default `0`.

Margins shrink the monitor work area before it is divided; they do not insert
gaps between windows. The remaining area must leave at least one pixel per
cell in each axis. Shared boundaries are rounded consistently. Orange selection
and dark-green completed-window outlines stay fixed; they are not controlled by
`slice_border_color`. Cell interiors are transparent, with no fill setting yet.

Grid syntax and the cell limit are checked before live preview and before any
tab is saved. Unsupported hand-edited values use a bounded `3x3` in-memory
fallback and a visible warning; the invalid original file is not rewritten.

## Window Manager: size lists and mode

- `window_sizes`: comma-separated positive pixel pairs, for example
  `640x480, 1280x800`. Its complete historical default list is in the template.
  The Window sizes settings field edits this list without replacing the fraction
  list. Invalid entries block saving.
- `screen_fractions`: comma-separated positive entries containing a percentage,
  default `25%, 50%, 75%`. Accepted examples: `50%`, `50%x80%`, `1280x80%` and
  `50%x720`. A lone percentage applies to both work-area axes. Pixel/percentage
  pairs are supported for compatibility; a pixel-only pair belongs in
  `window_sizes`. Values are interpreted against the target monitor's work area.
- `dimension_mode`: `window` or `screen`, default `window` when no legacy
  preference applies. The two named buttons edit this value in the dialog;
  it is not a separate text field. Save makes it the startup mode.
- `dimensions`: hidden legacy list. When new list keys are absent, its pixel
  entries are imported into Window sizes and percentage/hybrid entries into
  Screen fractions, in memory. The legacy template default is `25%, 50%, 75%`;
  a real percentage-only legacy file retains screen mode. With no legacy/new
  values, the independent built-in lists and window mode apply. Startup does
  not create a migration write and the old key is preserved when saving.
- `resize_hotkey_timeout`: hidden deprecated compatibility key, default `5000`.
  It no longer limits grid input and has no effect on the new gesture timing.

Win + Ctrl + NumpadDiv changes only the active mode in the running session.
Opening Settings reflects that session mode; saving persists it. Switching
never replaces either list and does not change window bounds. Explicitly saving
default lists/mode writes those keys too, preventing an old fallback from
overriding the saved choice.

Presets are sorted by width then height. The smallest/largest are hard limits;
they do not cycle around. Percentages scale both axes independently, not area:
`50%` occupies one quarter of the work-area surface when unconstrained. A named
resolution label is added on exact pixel matches only; custom pixel dimensions
remain valid without a name.

## Window Manager: size feedback

- `cycle_dim_show`: `0` or `1`, default `1`. Show resulting size while cycling
  or swapping orientation. Mode switching has its own announcement, still using
  the common duration below.
- `cycle_dim_timeout`: nonnegative milliseconds, default `2000`. Lifetime of
  size/orientation panels and mode announcements; `0` suppresses these panels.
- `cycle_dim_color`: text color, default `orange`.
- `cycle_dim_font`: installed family, default `arial`.
- `cycle_dim_style`: style, default `Bold`.
- `cycle_dim_size`: whole-number font size, default `50`.

Feedback is click-through and does not activate a window. It follows the target
monitor, disappears on target loss, and reports actual dimensions separately
when an application constrains a requested preset.

### Color and font notation

Grid and size text accept named colors recognized by `App.colors`, for example
`orange`, `yellow` and `darkgreen`, or hexadecimal `#RGB`, `#RGBA`, `#RRGGBB`
and `#RRGGBBAA`. Short forms repeat each digit when expanding a component.
For eight hex digits, alpha is last: `FF` is opaque and `00` is clear. This is
not leading-alpha notation. Use installed font families. Supported style names
include `Regular`, `Bold`, `Italic`, `BoldItalic`, `Underline` and `Strikeout`;
style combinations can be expressed in the field text. Prefer positive sizes
and visible line widths when configuring a visible preview.

## Archive Manager

- `archive_extension`: creation format, default `zip`; accepted values are
  `zip`, `rar`, `7z`, `xz`, `wim`, `tar`, `gzip` and `bzip2`. ZIP uses a visible
  PowerShell 7 window to show progress during creation and extraction. RAR
  needs WinRAR; the remaining formats need installed 7-Zip.
  Creation translates `gzip`/`bzip2` into `.gz`/`.bz2` filenames.
- `archive_overwrite`: `ask`, `auto-numbering` or `overwrite`, default `ask`.
  Ask offers updating an existing archive or choosing a numbered name; overwrite
  replaces it. Native ZIP replacement stages a candidate, whereas external
  formats follow their archiver's behavior.
- `archive_number_padding`: nonnegative whole-number suffix width, default
  `3`, giving numbered collisions such as `-001`.
- `zip_alike_files`: comma-separated extension-routing list, literal legacy
  default `iso,docx,xslx`. Matching entries currently use WinRAR, not the native
  ZIP backend. This is not signature detection. The default `xslx` spelling is
  not the spreadsheet extension `xlsx`; entries must reflect the actual files.

Archive naming, active/all-window scope, extraction locations and existing
output behavior are described in the [archive guide](../README.md#archives).

## Runtime directory

Runtime location is deliberately outside the INI schema. Precedence is:

1. Nonempty `AUTOHOTKEY_RUNTIME_DIR` environment variable.
2. UTF-8 path text in `runtime.local` beside the entry point.
3. AutoHotkey's Windows temporary directory.

The selected directory is created if missing. Keep persistent preferences in
`settings.ini`; runtime lists, staged ZIP files and generated elevated scripts
are temporary. `runtime.local` and `*.local` are ignored by Git. For this
project's operational setup, the configured runtime root and test directories
are on X:. Choosing a path does not relocate the installed AutoHotkey interpreter.
