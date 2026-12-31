# scenes/board/ — the in-game board

Deeper architecture doc: [docs/game-board-architecture.md](../../docs/game-board-architecture.md).

## Anatomy

| Piece | Role |
|---|---|
| `GameBoard.tscn` / `game_board.gd` | Root scene for a match. Hosts a `GameSession` child (with `MultiplayerSync` + `EffectUIRouter` — contract validated by `scripts/tools/check_designer_contract.gd`), every seat's PlayerBoard, action buttons, log/chat. Seats are looked up, never named: `board_for(seat)` / `hand_for(seat)` / `hand_space_for(seat)`, loops over `player_boards` / `player_hands` (index = seat; hunterdurbin/godzilla-sim-issue-tracker#231); the other seat at Head-to-head is `session.table.head_to_head_opponent_seat()` (TableView), -1 at All Together; the seat this screen shows is `session.table.viewer()` (the board keeps no copy). The scene has Player1Board/Player2Board (Head-to-head, unchanged); an All Together table adds a board and hand per extra seat (`modules/all_together_layout.gd`). `session_config_override` (test/verify only) starts a given SessionConfig. Receives RPCs through its `ClientBoard` / `HostBoard` adapters (`game_board_client_port.gd`, `game_board_host_port.gd`; see `scripts/session/README.md`). Hosting (or solo), its match flow is MatchHost's (ADR 0014): `_ready` creates it with `GameSession.host_match(GameBoardLocalSeats, …)`, prepares the match (`MatchHost.prepare`; a rematch `MatchHost.prepare_restart`, from `execute_rematch`), adds the board's side of it (`_on_hosted_match_prepared`: the tracker names, an All Together table's extra seats) and begins it a frame later (`MatchHost.begin`, deferred); the board's own per-match wiring is `_connect_match_signals`, on `session_started`; it redraws on MatchHost's `match_changed` (`_on_match_changed`), the one change source, which also broadcasts |
| `PlayerBoard.tscn` / `player_board.gd` | One player's playmat. Flat `LayoutContainer` whose children (Strategy1–3, RageBg/RageDisplay, CPDisplay, Zone1–8, Deck/Monster/DiscardInfo) are placed by fractional anchors matching the zones.svg layout; `zone_slots` 0-indexed via name lookup. `_update_layout()` sizes LayoutContainer at runtime (aspect-fit 1728:1008 + vertical crop of the SVG's empty band). P2 mirrors via `_apply_mirror()` flipping per-node anchors on both axes. `sync_to_display(display)` draws a seat from its `MatchView.SeatDisplay` whole (GameBoard's `sync_seat_boards`); `sync_to_state(player_state, recorded_totals)` is the same with printed numbers and no modifiers (tests, the replay viewer, which passes the totals its snapshot recorded for the CP and threat labels); `show_monster_alone(player_state)` draws only the monster, unbadged (the first-player choice). The badges on its cards are `CardBadges`'. Board text scales with the board (hunterdurbin/godzilla-sim-issue-tracker#337): every board label (titles, rage/CP/threat rows, slot labels, the discard label, the isolated banner, badges on the board's cards) is its base size (the scene's, read at setup, or the code's constant; meta `text_base`) × the drawn playmat height over `BoardTextScale.REFERENCE_HEIGHT` (≈295: a Head-to-head board at the 1280×720 base, so Head-to-head draws as tuned), never under `BoardTextScale.FLOOR` (12, Q186-b); a title too wide for its place switches to its short form (`T:`, `CP:`, `Rage`), which always shows; only the empty-discard placeholder (no short form) hides (`_titles`, re-fitted on a locale change); the CP and Threat values autofit down to the floor, and on a board under the reference height `_fit_totals` keeps them in full there (hunterdurbin/godzilla-sim-issue-tracker#422): their box grows sideways as far as the playmat's edge or Zone 8 (only then does a value go under the floor), the threat row takes the free space towards Zone 8 before it runs over the strategy slots, whose cards keep the pointer under it (`total_row.gd` on the threat row and value, hunterdurbin/godzilla-sim-issue-tracker#438), `rage_place()` is the Rage Zone's own slot there, and the rows move to the playmat's edge and closer together to stay clear of the zones; a box its rows fit stays as the scene has it. `_update_layout` reapplies only when a size or title form changes (so the All Together turn-change tween costs nothing most frames); the mobile layout's enlarged/shrunk boards are just two heights. `text_scale()` / `text_px(base)` read it; `board_text_scale.gd` is the pure arithmetic. `VISIBLE_ASPECT` = the drawn board's width over height. `set_isolated(on)` / `is_isolated()`: an All Together player sitting out another's counter phase (AT-5.4.2; hunterdurbin/godzilla-sim-issue-tracker#211 row 16, hunterdurbin/godzilla-sim-issue-tracker#233): BoardBg, GradientOverlay and LayoutContainer tinted `ISOLATED_TINT` under an `IsolatedBanner` ("no abilities", its font scaling with the board; `_fit_isolated_banner` keeps it inside the playmat: a box too wide for it narrows to it, then the text takes two lines, `STR_PB_ISOLATED_TWO_LINES`, which holds the line break; hunterdurbin/godzilla-sim-issue-tracker#439); TurnTrackerModule sets it from `MatchView.is_isolated`. `viewer_seat` (the seat the screen watches from, `TableView.viewer()`) is set by whoever builds the board, before its cards are drawn — GameBoard once its Table is bound, AllTogetherLayout, the replay viewer and SeatContainer before `add_child`; the board never reads NetworkManager for it (hunterdurbin/godzilla-sim-issue-tracker#286). A late set re-applies only the rage/CP rows, the custom playmat, the deck and monster-deck backs and the `Card.is_viewers_card` flag (custom card-back mode 1) of the discard card and the hand's cards (hunterdurbin/godzilla-sim-issue-tracker#302); field cards already drawn keep theirs. Flight cards take the flag from the board too (its flight places' `FlightPlace.is_viewers_side`) |
| `hud/` | Small bound widgets: phase/turn labels, rage/threat displays, deck/discard counters, hand sort; `GameLogView.tscn` (+ script-only `game_log_row.gd`) — the game log, one row per entry with cause rails, kind icons, card chips, turn banners / phase and turn-end dividers and a "latest" pill, hosted by the board's LogPanel (desktop + mobile tray) and the ReplayViewer; `LogOutlineOverlay.tscn` — the log hover outline (dashed origin, solid destination, a buried card's area only; its own mouse-ignoring layer, never Slot/Card highlights), fed `GameLogView.log_targets_changed` by `modules/log_outline.gd` and the ReplayViewer |
| `overlays/` | Modal card UIs: zoom, select, deck search/arrange, discard/monster-deck/zone-stack viewers (three viewers share `card_grid_viewer.gd`; opened and filled by `modules/look_controller.gd`), minimize chip (LookController's), banners/toasts |
| `modules/` | Board submodules (BoardModule pattern) — see [modules/README.md](modules/README.md) |
| `card_badges.gd` | `CardBadges` — a card's stack, counter power, rank, "add … to your total", threat and monster counter power badges, on any card Control, no board needed (hunterdurbin/godzilla-sim-issue-tracker#372): `show(card, marks)` draws a `CardBadges.Marks` (its defaults show nothing), `show_stack(card, count)` the stack badge alone, `set_covered(card, covered)` hides them under a Total breakdown through modulate, `resize_total(badge, max_size)` refits the shrink-to-fit total badge when the board's text scale changes. PlayerBoard holds one (`CardBadges.new(_scale_label)`) and fills the Marks from its SeatDisplay. Badges are shown and hidden, never freed (its header says why). The play cost and the power / threat previews are `Card`'s own (`scenes/cards/card.gd`). Tests: `tests/unit/board/test_card_badges.gd` |
| `deck_pile.gd` | `DeckPile`: the main deck or the monster deck as drawn, 1px per card, at most 20 (hunterdurbin/godzilla-sim-issue-tracker#481). One whole card back, clipped; the cards under it only as edges, in one draw. A shuffle's `jostle` slides up to 8 loose whole cards, which exist only while it plays; `settled` says it ended. PlayerBoard sets its count and card back. Draw cost and shots: the verify scenario `board_draw_cost.gd`. Tests: `tests/unit/board/test_deck_pile.gd` |
| `place_content.gd` | `PlaceContent.of(player, place, index)`: the cards a board place shows, top first, and the list's header; null for nothing to show. Pure on the cards (the header is translated and names the seat): a zone's stack under the monster and its monster stack when it stands there; a strategy card, its stacked cards, then each battle-card stack placed under it (EBP05-058); the discard pile newest first (its header also counts the monster cards); the monster deck. Read by LookController and the replay viewer. Tests: `tests/unit/board/test_place_content.gd` |
| `board_z.gd` | `BoardZ`: every draw layer (`z_index`) of the board, its cards and the replay viewer, by named band — see [modules/README.md](modules/README.md) § Draw layers (BoardZ) |

## Extraction idiom (how game_board.gd sheds weight)

State forwards into GameSession via forwarding properties; modules find the
board through the named "GameBoard" subtree and read `_board._x` fields.
The session layer never calls the board's methods: received RPCs reach it
through `GameBoardClientPort` / `GameBoardHostPort`, which forward to the
board and its modules (see `scripts/session/README.md`), and a host's
MatchHost hands this screen's seats their events through
`GameBoardLocalSeats` (`game_board_local_seats.gd`: the first-player choice,
the action buttons, the advance confirmation, a cancelled play's card back to
hand).

## Editor WYSIWYG (@tool preview)

`player_board.gd` and `scenes/slots/slot.gd` are `@tool`: in the editor,
PlayerBoard runs only `_update_layout()` (so the anchored zones resolve to
real rects) and each Slot draws a labeled outline of its content rect;
toggle the whole preview via the `editor_preview` checkbox on the PlayerBoard
root (off collapses LayoutContainer back to the dormant .tscn state, which
also hides every outline — the flag is ignored at runtime);
`editor_zone_outline.gd` does the same for the plain-Control info areas
(DeckInfo/MonsterInfo/DiscardInfo). Rules for touching this code:

- Editor preview is **draw-only** (`_draw()` + `queue_redraw()`), never a
  mutation of child-node properties — the editor would save those as instance
  overrides in the scene.
- `_apply_mirror()` must never run in the editor: saved flipped anchors would
  be flipped again at runtime. The preview always shows P1 orientation (the
  P2 instance in GameBoard.tscn previews un-mirrored).
- All autoload access (`GameSettings`, `NetworkManager`, …) must sit behind
  `Engine.is_editor_hint()` guards — autoloads don't exist in the editor.
- Saving PlayerBoard.tscn / GameBoard.tscn may bake the offsets
  `_update_layout()` computed for LayoutContainer/BoardBg/GradientOverlay.
  Harmless (runtime recomputes them in `_ready()`), just diff noise.

## Validation notes

- `Slot.is_highlighted` is unreliable for validation (hover mutates it) —
  store valid indices in a dedicated var.
- Zone card ids are per-copy instance ids — compare with
  `CardUtils.base_id(card)`.
