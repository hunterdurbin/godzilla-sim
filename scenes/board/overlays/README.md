# scenes/board/overlays/ — modal card UIs

Overlays pop over the board for card-level interactions. Shared plumbing:
`overlay_grid_util.gd` (grid sizing + the controller focus meshes),
`overlay_hint_row.gd` (glyph+label pad-hint cluster, gamepad-mode-only —
also embedded in the board's choice and pending-effects panels as the
Select-toggle hint) and
`minimize_chip.gd` (collapse an overlay to a chip so the player can inspect
the board underneath; shows a B glyph in gamepad mode — B restores).

| Overlay | Purpose |
|---|---|
| `CardZoomOverlay` | Full-size card inspection (hover/long-press zoom) |
| `CardSelectOverlay` | Pick N cards (discard costs, effect targets) |
| `DeckSearchOverlay` | Search-your-deck effects |
| `DeckArrangeOverlay` | Reorder-top-of-deck effects |
| `DiscardViewOverlay` / `MonsterDeckViewOverlay` / `ZoneStackViewOverlay` | Read-only pile viewers — all three attach the shared `card_grid_viewer.gd`. The replay viewer mounts `CardZoomOverlay` and one viewer (`DiscardViewOverlay`, for every place) too: with no EffectUIRouter beside it, the screen sets `zoom_request` |
| `BoardEditorOverlay` | F4 board editor, a developer tool (runs from the editor only, `UpdateChecker.offers_developer_tools()`; local games: SOLO, SOLO_BOT, LESSON) — left side panel, NOT full-rect: searchable card pool with click-to-place (GameBoard click handlers call `intercept_board_click` first), stack inspector, rage/zone/flag/strategy-turn widgets, snapshot save/load, Turn… and Save lesson… via GameSerializer. Mutations go through `scripts/tools/board_editor.gd`; building a board: § Board editor below |
| `active_ability_banner.gd` / `turn_toast.gd` | Transient banners; `TurnToast.showing_changed` / `is_showing()` feed the board's PresentationGate (`turn_toast` source, GameBoard `_ready`): bots wait while the toast shows (hunterdurbin/godzilla-sim-issue-tracker#256) |

## Board editor (F4)

The editor applies no rules (`scripts/tools/board_editor.gd`); the board's
legality is the author's job. Controls beyond placing cards:

- **Zone** −/+ moves the panel player's monster the way the engine does.
- **Strategy placed turn** −/+ / **Now**: the turn stamped into
  `strategy_zone_turn_placed` for every strategy card placed from then on
  (7.2.3 discards, at the start of its owner's turn, only cards placed
  before the current turn). **Now** stamps the game's current turn.
- **Turn…** sets phase, sub-phase (0 = the phase's effect timing; MAIN 1 =
  actions), turn player, turn and first player, then reloads the match from
  the patched snapshot (`BoardEditor.patch_snapshot`). The reload runs the
  engine: a MAIN sub-phase 0 board resolves its beginning-of-main timing
  and waits in sub-phase 1. A snapshot from the pause after a phase's work
  ("End Phase") comes back to that pause while the dialog's phase, sub-phase
  and turn player are left as they are.
- **Save**, **Save lesson…** and **Turn…** do nothing but say so in the
  status line while a card effect is unresolved (`GameSession.save_data`).
  The abilities of a card a monster move crushed count until the next check
  timing: take an action or pass, then save.
- **Save** writes a snapshot in the match's mode. **Save lesson…** writes a
  lesson's preset board (`BoardEditor.lesson_snapshot`): mode `lesson`
  (`GameSerializer.MODE_LESSON`; the LESSON match mode makes P2 the
  scripted seat), the dialog's flow fields (the same as Turn…, so a preset
  can start at sub-phase 0 although the running match has moved past it)
  and a fixed `game_seed` (default 1; GameBoard seeds the RNG only from a
  positive seed, so Restart repeats every shuffle). Both land in
  `user://saves/<version>/recent/`.

**Build order** (placing a monster moves it, and a move crushes):

1. Set each monster's zone **first**. Setting the zone, or placing a
   monster with **Set current**, moves the monster to that zone and crushes
   the battle cards at the destination (11.3), so battle cards placed
   before the move in its path are destroyed.
2. Then the monster stacks and monster decks, zones, strategy zones (set
   the strategy turn first), hands and discard piles; then reorder decks.
3. Rage and turn flags last.
4. **Save lesson…** with the preset's turn, phase, sub-phase and first
   player.

Every lesson board is built this way, end to end through the dialogs, by
`.claude/skills/verify/lesson_board_builder.gd` from a board spec (e.g.
`.claude/skills/verify/scenarios/build_lesson_05_snapshot.gd`, which writes
the shipped preset board `assets/tutorial/boards/lesson_05_battle_card.json`, with neutral
player and deck names). A loaded `lesson` snapshot (editor Load, Extras →
Load Game) plays as a normal SOLO board (`GameSerializer.load_mode`): only
LessonScene runs a LESSON match (its LessonRunner resumes and scripts it),
so a lesson board opened anywhere else would never start. To play a lesson,
open it from the Tutorial. Editor Load and Turn… always open a fresh
GameBoard (also from a lesson's board, which they leave).

Conventions:

- Overlays are full-rect: bake `anchors_preset=15` + grow flags into the
  .tscn (not `_ready`).
- Gallery prompts (deck search, card select, deck arrange, rank-up, reveal)
  are shown by EffectUIRouter; the overlay hands its pick to the resolve
  callback it was given, which becomes an `ANSWER` BoardIntent through
  BoardInputRouter (ADR 0009, hunterdurbin/godzilla-sim-issue-tracker#183).
  Overlays never call MatchCommands or the engine themselves, and never
  close themselves before answering: they pass their close as the
  callback's last argument, which runs only once the IntentPolicy accepts
  the answer — a refused answer leaves the overlay open
  (hunterdurbin/godzilla-sim-issue-tracker#184).
- Effect flows AWAIT overlay close — a visible enabled "Close" button blocks
  phase advance until pressed (relevant to headless drivers/tests).
- Mini card previews inside overlays must be Container-wrapped or Card.tscn
  snaps to 150×210; tag wrapper nodes with meta, not names.
- Multiplayer: client-side pick results arrive as JSON (int enums → floats)
  — re-map to canonical dicts by id before use.

Controller navigation (see `scripts/input/README.md` for the architecture):

- Every card-grid overlay calls `GamepadHelper.register_modal(self,
  _pad_focus_provider)` in `_ready` — showing it pushes a focus context
  (suspends the board cursor), hiding pops it (View Board minimize included).
  Providers are LAZY (first selectable live card, else
  `find_first_focusable`) — grid cards are rebuilt every refresh, never
  capture them.
- `OverlayGridUtil.wire_overlay_focus(grid, top_chrome, bottom_chrome)` /
  `wire_two_grid_focus(...)` mesh the grid AND the chrome rows into one
  focus_neighbor cycle (toggles above, Skip/Confirm/Close below; hidden
  chrome is filtered per refresh). Chrome buttons are
  `make_pad_focusable`'d so pointer users never see focus rings.
  Those helpers mesh each chrome list as a HORIZONTAL row — chrome stacked
  vertically (e.g. `card_grid_viewer.gd`'s View Board above Close) must use
  `wire_band_stack` with one row band per button, or dpad-down skips the
  lower button.
- Rebuilds preserve the pad cursor: capture
  `OverlayGridUtil.focused_index(grid)` BEFORE clearing, restore with
  `focus_index(grid, idx, fallback)` (deferred + revalidated) after.
  Card select's stacked pool goes further: it restores by TEMPLATE id
  (`focused_template_id` before, `template_index` after) so the cursor stays
  on a stack while it drains, falling back to the clamped index once the
  stack is gone. Stacked pools filtered from a fixed source must also pass
  that source as `group_cards(pool, matching_ids, order_by)` — otherwise
  picking a copy whose duplicates are non-contiguous re-anchors the group's
  first-seen position and the stack visibly jumps grid cells.
  `focus_index` also settle-corrects the ScrollContainer: the deferred grab
  fires while the dying (queue_free'd) cards still occupy cells, so
  `follow_focus` scrolls to a phantom position in the transiently ~2x-tall
  grid (mid-list stacks end up off-view — bottom-of-list ones self-correct
  via the scroll clamp, which hides the bug). It re-asserts the pre-rebuild
  scroll after layout settles and only force-scrolls if the cursor is
  genuinely out of view.
- Deck arrange pad model: A moves the focused card to the other pile, LB/RB
  (`pad_focus_log`/`pad_focus_tracker` — free while the board cursor is
  suspended) reorder within Keep; pure pile math in the `pad_toggle`/
  `pad_shift` statics.
- Card zoom is NOT a registered modal: it manually routes pad actions in
  `handle_input` (dpad browses modifier rows, A retargets, Y toggles
  badges) and swallows the mirrored ui_* directions so the grid focus mesh
  behind it can't move; B falls through to the board's cancel ladder.
  While visible it also polls the raw stick actions in `_process` (left
  stick pans grab-style like touch drag, right stick zooms, R3 quarter-turns
  the view) — `visibility_changed` drives both
  the polling and `GamepadInput.set_stick_nav_suppressed`, so the left
  stick stops injecting `pad_nav_*` for the duration (dpad keeps browsing
  the rows) and the claim can't leak when the board hides the overlay by
  setting `visible` directly.
- Cards show the pad cursor via `focus_entered` (attention border + hover
  raise, gamepad mode only — `card.gd`); overlay ScrollContainers bake
  `follow_focus = true` in the .tscn.
- Regression tests: `tests/unit/gamepad/test_overlay_grid_focus.gd` (mesh
  edges), `tests/ui/GamepadOverlayNavTest.tscn` (full pad drive of viewer /
  deck search / zoom / card select / deck arrange).
