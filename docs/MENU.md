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

## Other actions

**Other actions** lists: undo the last session, pause Windows Update for 365 days, resume Windows Update, and the
one-off tools (for example restart to UEFI / BIOS settings), each asked before it runs.
To get the ★ marks back, use the three-state `★ recommended` row on the main screen. The menu has no game list: per-game
settings come only from a profile file (`-Profile`, see [PROFILES.md](PROFILES.md)); a `games` list in a saved selection is ignored.

## Colours and grey rows

Colours follow the risk level: green Safe, yellow Caution (marking it is the confirmation), red Risk (type `YES`).
Tweaks that do not fit this PC are grey, cannot be selected and are not counted in ★; the row says why
(`needs an NVIDIA GPU`, `needs Windows Home (this is Pro)`).

## Saved selection

On the first start the ★ rows are marked (`profiles/recommended.json`, also usable as `-Profile recommended`). Your
last selection is saved to `%LOCALAPPDATA%\FAI_WinOP\menu-selection.json` and used as the starting point next time;
the `★ recommended` row on the main screen marks / clears the ★ rows. A personal profile such as `fedai` is applied only with `-Profile fedai`.

If Edge removal is marked but no other browser is marked or installed, Done warns and asks before going on (default: no).

## Questions before the run

Marking a row in the key menu is the confirmation: `Caution` tweaks are not asked again. Only `Risk` tweaks (type `YES`)
and rows marked *asks every time* are still asked. With `-Profile` / `-Only` (and the
numbered menu), `Caution` tweaks are asked too
(`<Title>: apply? [Y/n]`; `i` = details, `l` = package list for bloat). All questions come first, then everything runs
without stopping. `Risk` never runs with `-Unattended`. With redirected input an empty answer means no.

## Command-line options

`-DryRun` · `-Undo [-Only <id,...>] [-Session <id>] [-SkipFailed]` · `-Unattended` · `-Only` / `-Skip` · `-UpdatesOn` / `-UpdatesOff` ·
`-ExportProfile <name>` · `-ExportLayout` · `-Version vX.Y.Z` · `-List` · `-Status [-Profile <name>] [-Only <id,...>]` · `-AllowOtherUser`.

`-Status` is read-only (no admin needed): what is applied on this machine, including tweaks outside the profile.
With `-Only` it shows only those tweaks, plus one line per setting where the tweak has them (NVIDIA: setting ID, name,
current driver value, target).
