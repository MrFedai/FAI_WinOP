# Menu and options

## Main screen

Without `-Profile` an interactive menu opens. The first line is **★ recommended (N)**, a three-state box
(`[x]` all, `[~]` some, `[ ]` none): Space or Enter marks or clears every ★ row. Below it are five tabs, each showing
selected / available (`Interface 7/10 ›`): **Programs · Interface · Cleanup & privacy · System · Graphics & gaming**,
then **Other actions** and **Done**. Nothing runs until you choose **Done**.

## Keys

- Arrow keys move, Enter opens a tab, Space on a tab marks or clears the whole tab.
- Esc does nothing on the main screen; leave the program with Ctrl+C.
- Inside a tab the ★ rows are on top; Space marks, Enter confirms, Esc cancels and goes back.

Without a key-capable console (redirected input) the numbered menu opens.

## Other actions and Per-game settings

**Other actions** also lists the one-off tools (for example restart to UEFI / BIOS settings), each asked before it runs.
**Per-game settings** (in Other actions) adds a game by its file name (`game.exe`) with a CPU priority and core options
(SMT off, keep off core 0); the list is saved with your selection and Done applies it.

## Colours and grey rows

Colours follow the risk level: green Safe, yellow Caution (marking it is the confirmation), red Risk (type `YES`).
Tweaks that do not fit this PC are grey, cannot be selected and are not counted in ★; the row says why
(`needs an NVIDIA GPU`, `needs Windows Home (this is Pro)`).

## Saved selection

On the first start the ★ rows are marked (`profiles/recommended.json`, also usable as `-Profile recommended`). Your
last selection is saved to `%LOCALAPPDATA%\FAI_WinOP\menu-selection.json` and used as the starting point next time;
**Other actions** resets the marks to ★ recommended or to the personal `fedai` profile.

If Edge removal is marked but no other browser is marked or installed, Done warns and asks before going on (default: no).

## Questions before the run

Marking a row in the key menu is the confirmation: `Caution` tweaks are not asked again. Only `Risk` tweaks (type `YES`)
and rows marked *asks every time* are still asked. With `-Profile` / `-Only` (and the
numbered menu), `Caution` tweaks are asked too
(`<Title>: apply? [Y/n]`; `i` = details, `l` = package list for bloat). All questions come first, then everything runs
without stopping. `Risk` never runs with `-Unattended`. With redirected input an empty answer means no.

## Command-line options

`-DryRun` · `-Undo [-Only <id,...>] [-Session <id>] [-SkipFailed]` · `-Unattended` · `-Only` / `-Skip` · `-UpdatesOn` / `-UpdatesOff` ·
`-ExportProfile <name>` · `-ExportLayout` · `-Version vX.Y.Z` · `-List` · `-Status [-Profile <name>]` · `-AllowOtherUser`.

`-Status` is read-only (no admin needed): what is applied on this machine, including tweaks outside the profile.
