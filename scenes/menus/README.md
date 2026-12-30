# scenes/menus/ — app screens

| Scene | Role |
|---|---|
| `LoadingScreen.tscn` | **Main scene** (project.godot `run/main_scene`). Boot: loads settings/locale, then → MainMenu |
| `MainMenu.tscn` | Hub: deck pickers + Solo v Self / Solo v Bot / All Together / LAN / Online / Deck Builder / Tutorial / Extras / Options |
| `AllTogetherSetup.tscn` | Local All Together table: you + 2–3 bots in the order added, a deck and difficulty per bot, the format → GameBoard (`LocalTableSetup` on `NetworkManager.local_table`; hidden on mobile and, until the mode is ready, in every exported build, so only a run from the editor shows it: `AllTogetherSetup.is_offered()`) |
| `Options.tscn` | Settings UI over `GameSettings` (locale change reloads via LoadingScreen) |
| `Extras.tscn` | Watch replays (→ ReplayViewer), load a save (→ GameBoard), host a save online, read game logs |

## Screen flow (via `NetworkManager.change_scene`)

```
LoadingScreen ─→ MainMenu ─┬─ solo/bot ────────→ scenes/board/GameBoard
                           ├─ All Together ────→ AllTogetherSetup ─→ scenes/board/GameBoard
                           ├─ LAN ─────────────→ scenes/lobby/LanLobby
                           ├─ Online ──────────→ scenes/lobby/OnlinePlay
                           ├─ Deck Builder ────→ scenes/deck_builder/DeckBuilder
                           ├─ Tutorial ────────→ scenes/tutorial/LessonSelect (hosts each lesson)
                           ├─ Extras ──────────→ Extras ─→ scenes/replay/ReplayViewer
                           └─ Options ─────────→ Options ─(locale change)→ LoadingScreen
(every screen's Back returns to MainMenu)
```

Deck pickers embed `scenes/deck_builder/DeckSelect.tscn`.

## Extras lists

The replay, save and online save lists are one popup, `SavedMatchList`.
`extras.gd` tells it what to list (a `SavedMatchKind`) and what choosing a
row does (a Callable), and opens it in `_show_saved_matches`.

| File | Role |
|---|---|
| `saved_match_kind.gd` | `SavedMatchKind`: titles, which entries get a row, the count and row text, and the `Store` of file operations. `replays()`, `saves()`, `saves_to_host()` (a store that only reads and stars: `manages` is false, so no folder, label or delete; leaves All Together saves out). `offered(entries)`: the entries the list is for, which the count covers; with none, `empty_key` is shown in place of the list. `can_choose(entry)`: a row it refuses is listed disabled (an All Together save where the mode is not offered), and `notice_key(shown)` is the line under the title that says why. Pure: tested in `tests/unit/menus/test_saved_match_kind.gd` |
| `saved_match_list.gd` | `SavedMatchList`: the popup, filters, favorites, labels, delete and their dialogs, which open as children of the list (a window has one exclusive child at most) and are freed when closed. `new(kind, choose)`, `open(entries)`, signal `emptied` |
| `pad_row_list.gd` | `PadRowList`: a popup's scrolling rows with their pad mesh, landing and cursor restore. `new(toolbar, cancel, landing_column)`, `set_rows(rows)`, `landing()`. The game log list uses it too |

A build that does not offer All Together lists its files and plays its
replays, but starts no match from one: `AllTogetherSetup.can_open(save)` is
asked for a row and again before a loaded save is staged for the board (Load
Game, hosting, the F4 editor's Load), and the replay viewer turns Play From
Here off. A new way to open a save asks it too. The player reads why in Load
Game, on a line under the title while such a save is listed
(`AllTogetherSetup.why_not_open(save)`), and in Play From Here's tooltip.

To add a list of saved matches, add a `SavedMatchKind` constructor; a
difference between lists is data there, not a branch in the popup.

## Gamepad

MainMenu wires an explicit full-screen focus mesh (`_wire_pad_mesh()` in
`main_menu.gd`) instead of default spatial nav — every node declares all four
`focus_neighbor_*` (self-loop at outer edges). Priority routes: P2 deck picker
→ right → Options rail (rail returns left to P2), Solo v Bot → right → gear,
Solo v Bot and the gear → down → All Together (where it is hidden: down to LAN),
and all three corner buttons (Discord, Patreon, Extras) → Tutorial (the
center stack's foot, below Deck Builder). The
graph is asserted edge-for-edge by
`tests/unit/gamepad/test_main_menu_pad.gd::test_full_menu_mesh`.
