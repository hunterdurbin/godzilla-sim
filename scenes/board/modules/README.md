# scenes/board/modules/ — board submodules

Script-only submodules of GameBoard following the **BoardModule pattern**
(`scripts/session/board_module.gd`): each module locates the board/session
via the named "GameBoard" subtree, subscribes to GameEvents / UI signals, and
reads the board's forwarded `_board._x` state.

| Module | Responsibility |
|---|---|
| `board_input_router.gd` | `BoardInputRouter` — the one place board input becomes a game action (ADR 0009), public as `GameBoard.input_router`: handlers `submit(BoardIntent, before_run)`, the settable `policy` (IntentPolicy, default allow-all; null restores it; installing one calls `GameBoard.refresh_actions`) is asked first, except for read-only intents (`INSPECT`, `CHROME`) and `CONCEDE` (`BoardIntent.is_never_refused`), which are never refused. A refusal emits `intent_refused(intent)` (once per gesture, the pad's doubled A included) and runs nothing — not even `before_run`, the caller's step cleanup (close the prompt, end the placement step, hide the overlay), so the step stays open (hunterdurbin/godzilla-sim-issue-tracker#184). `allows(probe)` asks the policy without running or signalling: offer narrowing. Commit intents run through its executor to MatchCommands and announce `intent_committed`; staging intents run `SelectionController.stage`. Owns (connects once, `setup`) the action buttons, End Main, Cancel, Confirm (step confirmation = `CONFIRM_STEP`) and both hands' `card_selected` and drag signals (pickup = `PICK_HAND_CARD` source `drag`; a refused one lights no target and plays nothing, the drag going on as a hand-fan reorder, which is never refused; the drop hit-tests the release event's point, not the OS cursor); GameBoard hands it prompt slot clicks after the F4 editor's `intercept_board_click`, the board rungs of the Esc/B ladder (`cancel_key`), and every `_input` pointer press: the battle-card placement hit-test (`pointer_pressed`) reads the event's position, never the OS cursor, so a synthetic click places a card. Controller entry points for GamepadBoardNav (`press_button`, `pick_hand_card`, `play_hand_card` — which probes the card's pick, then asks `SelectionController.offers_hand_play` (rules + policy), so a hovered play the card pick would not offer opens no step; a back-out of a step it did open is staged directly, never refused —, the slot clicks; `scripts/input/README.md`) and the pad-A twin guard (an identical commit twice in one frame runs once). No legality checks: the handlers keep their gates. Golden: `tests/ui/BoardIntentTraceTest.tscn`; policy on the real board: `tests/ui/IntentPolicyBoardTest.tscn`; gate: `tests/unit/session/test_intent_router_gate.gd` |
| `selection_controller.gd` | Card/zone selection flows and confirm/cancel state machine, driven by the router's staging intents (`stage`, `*_pick_intent`, `drop_dragged_card`) — it wires no button, hand, drag or prompt-slot signal itself. **Offer narrowing** (hunterdurbin/godzilla-sim-issue-tracker#184): every offer is the rules' set filtered by `BoardInputRouter.allows` probes (source `BoardIntent.PROBE`, naming only what the gesture has chosen so far) — action-button and End Main enables, the card pick's selectable hand cards, the zone step's and drag's lit zones / strategy slots / rage and discard displays, the hand hints, each prompt's lit zones and slots, selectable hand cards, choice-option and Confirm / Skip / Cancel enables. Battle-card placement (click, pad A) and drag drops still hit-test the rules' set, so a valid but unlit zone or target there makes its PLAY and the policy refuses it (signalled); disabled buttons, unselectable hand cards and unlit empty prompt slots stay inert to the pointer (the pad's A on an unlit prompt slot still makes its pick, which the policy refuses). Each `_apply_*_offer` re-derives one step's offer; `refresh_offers` (behind `GameBoard.refresh_actions`) re-applies whichever are open. Prompt previews are controller-cursor stops (`hint_<i>` registry + `prompt_previews_changed` re-resolve) |
| `hand_controller.gd` | Hand fan layout, sorting, drag interactions |
| `mobile_layout.gd` | Mobile re-layout (reparents action panel etc.) |
| `end_game_controller.gd` | Game-over UI, results, rematch entry |
| `reconnect_controller.gd` | Mid-game reconnect flow |
| `effect_stack_panel.gd` | Pending/active effect display; rows are controller-cursor stops (`stack_<i>` registry + `rows_changed` re-resolve, Select-hint row) |
| `first_player_ui.gd` | First-player decision UI |
| `turn_tracker.gd` | Turn/phase tracker panel |
| `log_chat.gd` | Game log + chat panel |
| `log_outline.gd` | Log hover outline host: GameLogView targets (hover, pad focus, touch pin) → `LogOutlineOverlay` over the playmat, against the live PlayerStates and `PlayerBoard.log_location_rects` (hunterdurbin/godzilla-sim-issue-tracker#131) |
| `board_sfx.gd` | GameEvents → SfxManager bridge |
| `flight_queue.gd` | `FlightQueue` — plays card flights behind the engine (ADR 0012, hunterdurbin/godzilla-sim-issue-tracker#239): `GameEvents.card_flight` on a host / solo board (the MP host also `MultiplayerSync.queue_flight`s it), `GameBoardClientPort.play_flights` on a client. Groups play in order with a stagger; a card in flight is hidden at its destination (`PlayerBoard.claim_hand_arrivals` / `land_hand_card`) and its piles' counts held (`PlayerBoard.hold_count` on the pile it leaves, `hold_arrivals` on the discard pile or deck it lands on, or on the field, where the card on top of the destination zone hides until it lands); a card leaving a hand is stood in for where it was (`PlayerBoard.claim_hand_departures`), a card leaving the field at its slot (`_stand_in_field`, turned in a strategy slot); a field move (Move, monster step, place under a strategy card; hunterdurbin/godzilla-sim-issue-tracker#246) flies its stack as the top card (`Entry.is_stack`, `_stand_in_stack`), and each step of a multi-zone advance hands its card on to the next (`Entry.next`); a flight may land on the other seat's board (the victory step, `holds_source`); face down unless it leaves a public area, flipping as it lands in a face-up hand or as it leaves for a public pile. While `is_busy`, BoardInputRouter holds game-action intents (`holds`: not looking, conceding or a step confirmation) and `busy_changed` re-derives the offers. `KIND_BY_CAUSE` maps each cause to an animation kind (coverage: `tests/unit/board/test_flight_coverage.gd`); `speed` follows the Animation speed option live (`GameSettings.animation_speed`: Off 0 / Fast 2 / Normal 1; read per group, so a change applies from the next one; Off queues nothing and drains what is queued at once), `showcase_hold_for(mode)` = 0.7 / 0.3 / 0 s, the Showcase hold (hunterdurbin/godzilla-sim-issue-tracker#244): play and activation causes are `KIND_SHOWCASE` — the card flies to the board's middle at `SHOWCASE_HEIGHT` of its height (a strategy card turned), holds, then lands on its field card (`PlayerBoard.flight_target`), hidden there until it lands (`hold_arrivals(…, show_under)`: the place shows the card under it meanwhile — an Evolve's base, the old monster — and `field_card` is the top card it stands for); a play from a hand leaves from its stand-in, a token grows into view mid-board, an activation (from = to) leaves its place and comes back, hidden there only while away, and is skipped when the flight just before it is its card's own play showcase still queued or playing (an <Enter>, a strategy's text; hunterdurbin/godzilla-sim-issue-tracker#244 decision B); showcases of one group take turns; `FlightQueue.forced_mode = OFF` is how the board UI tests, the pilot and `speed_override` (unit) ignore settings.cfg. Replay viewer: owns its own queue (`claim_hand` finds the hand-panel cards, no GameSession; scripts/replay/README.md § Card flights in replays; scenario `replay_flights.gd`). Scenarios: `.claude/skills/verify/scenarios/draw_flights.gd`, `discard_flights.gd`, `field_flights.gd`, `showcase_plays.gd`, `showcase_bot_turn.gd` (`SCENARIO_BOT=1`), `field_move_flights.gd` |
| `lobby_bot_controller.gd` | Public-lobby bot fallback: waiting banner, opponent found/disconnected dialogs, countdown |
| `card_zoom_controller.gd` | Card zoom overlay + hover/long-press previews, zoom-source inference |
| `effect_highlight_controller.gd` | Effect-driven zone/card highlights + card-attention pulse |
| `board_layout_controller.gd` | Desktop layout: local-player mirroring, hand positioning, button stacks, hand collapse |
| `system_menu_controller.gd` | Sound/music toggles, bug report, log export, save button, concede/main-menu |
| `board_targets.gd` | The one board-element name table (ADR 0009): controller-nav ids (`bot_z2`, `ap_play_battle`, `sys_menu`, `log_panel`; `resolve_id`, used by GamepadBoardNav) and lesson spotlight names (`P1.Zone2` = player id 0's zone 2 on whichever side it is drawn, `ActionPanel/Row1/PlayBattle`, `TurnTracker/P1Main`, `card <id> @ <where>`, groups `A + B` / `P1.Zone1…P1.Zone8`) → `control_of` / `controls_of` / `rect_of` (via `PlayerBoard.drawn_rect`) / `press_target` (the mobile "+" FAB or tray tab while the element is folded away). Grammar in its header; regression: `tests/ui/BoardTargetsTest.tscn` |
| `board_nav_graph.gd` | Builds the ONE controller-navigation graph (playmat + hand + opponent fan + buttons + log + tracker + choice + stack + prompt-preview hint nodes); edit its tables to change cursor travel — see `scripts/input/README.md` |
| `gamepad_board_nav.gd` | Controller cursor over that graph: prompt landing/validity gating (hand/choice/confirm prompts jail movement; zone & strategy targeting free-roam the whole board), opponent-hand roaming (`opp_hand_<i>` in all modes — read-only zoom, no auto-expand), bumper focus (LB log / RB tracker; on mobile A on the `sys_log`/`sys_turns` chrome toggles takes the same path), mobile chrome (`sys_menu`/`sys_cp`/`sys_log`/`sys_turns`/`sys_view` → MobileLayout's runtime buttons; playmat, button and log ids resolve through `board_targets.gd`), Select toggle (effects area ↔ board, read-only roam during a choice: viewers open, plays gated), post-play return, the null-focus invariant |
| `nav_debug_overlay.gd` | F3 (debug builds) live nav-graph visualization; `editor_preview` renders the static tables over GameBoard.tscn in the editor |
| `hand_hint_bar.gd` | Bottom-left glyph hints (A play / LT rage / RT invade) while the pad cursor free-browses a hand card on the local player's action; rows filtered per card via `SelectionController.hand_card_hint_actions()` |

Rematch negotiation lives in `end_game_controller.gd`; the board-wide
rematch reset (`_execute_rematch`) intentionally stays on game_board.gd —
it touches state owned across modules.

## Extraction lessons (Phase 8 — read before extracting more)

Moved bodies run on the MODULE node, so anything implicitly bound to the
board must be redirected: bare `$Path` → `_board.get_node("Path")`,
`add_child(x)` → `_board.add_child(x)`, `reparent(self)` →
`reparent(_board)`, `self` passed as "the board" → `_board`. The unit suite
and multiplayer harness do NOT execute the real GameBoard's `_ready` (they
use stub/headless boards) — only a headful run catches these.

## Board geometry

`Control.get_global_rect()` ignores rotation, and strategy cards are drawn
rotated −90° in their slots. Rects of board cards come from
`PlayerBoard.drawn_rect` (hunterdurbin/godzilla-sim-issue-tracker#136).

## Adding a module

1. Create `snake_case.gd` here extending the BoardModule base.
2. Wire it in GameBoard.tscn under the module container node.
3. Read board state via forwarded fields (add a forwarding property on
   game_board.gd if missing); never duplicate state.
4. If it handles a received RPC, add a typed method on the `ClientBoard` /
   `HostBoard` port and forward to the module from `GameBoardClientPort` /
   `GameBoardHostPort` — the harness stub and HeadlessBoard adapters stay in
   lockstep (see `scripts/session/README.md`).
