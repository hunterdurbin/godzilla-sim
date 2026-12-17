# scripts/session/ — session glue (engine ↔ board ↔ network)

Owns everything between the pure engine (`scripts/core/`) and a concrete
board: session lifecycle, multiplayer state sync, and effect-UI routing.

## Files

| File | Role |
|---|---|
| `game_session.gd` | `GameSession` — owns the TurnManager/engine graph for one match, exposes `events` (GameEvents bus); the node a board parents to drive a game |
| `multiplayer_sync.gd` | **The sole `@rpc` surface (all 49 RPCs).** Serializes state/actions between host and clients; owns the host's log/sound/flight broadcast buffers (`queue_log_token` — which blanks hidden cards' ids, `GameLog.for_broadcast` — `queue_sound`, and `queue_flight` — each peer's envelope `fl` blanked for its seat, `CardFlight.for_viewer`); gates every RPC by direction and decodes it onto the `ClientBoard` / `HostBoard` port; reads only `_board.local_player_id` |
| `client_board.gd` | `ClientBoard` — what a client receives: no-op typed `show_<kind>` per PlayerInput prompt, effect highlights and stack, action context, applied state, card flights (`play_flights`, before the state applies), log, chat, first-player choice, rematch, game end |
| `host_board.gd` | `HostBoard` — what the host receives, with the sender's seat: first-player choice, concede, claim-win, rematch, chat; plus the session's host callbacks (player names changed, resync re-prompt) |
| `match_clock.gd` | `MatchClock` — each player's think time for the stats report; on `GameSession.match_clock`, written by the host's board, read back from the broadcast on clients |
| `match_commands.gd` | `MatchCommands` — the send port for game actions and engine-choice answers (see § The send port) |
| `local_match_commands.gd` / `remote_match_commands.gd` | Its adapters: host / solo (TurnManager, PlayerInput) and client (RPCs to the host) |
| `board_intent.gd` / `intent_policy.gd` | `BoardIntent` — what the player asked the board for, by seat / card instance id / zone (staging, commit and read-only kinds) — and `IntentPolicy`, which BoardInputRouter asks before running one (default allows all); see § The send port |
| `effect_ui_router.gd` | Routes effect-driven UI requests (choices, zone targets, highlights) between engine PlayerInput signals and board UI / RPCs |
| `board_module.gd` | `BoardModule` base — helpers for board submodules to find the session/board via the named "GameBoard" subtree |
| `seat_container.gd` | Seat/player-slot mapping helper for board layouts |
| `session_config.gd` / `net_context.gd` | Per-match configuration and network-context plumbing |
| `state_codec.gd` | State encode/decode helpers used by sync |
| `bound_label.gd` / `session_bound_label.gd` | Label bindings that track session state values |

## The board ports (`ClientBoard` / `HostBoard`)

No RPC reaches a board directly (hunterdurbin/godzilla-sim-issue-tracker#35
row 30, hunterdurbin/godzilla-sim-issue-tracker#44). MultiplayerSync gates
each RPC by direction with `net.is_host()` (a NetContext, so it answers per
room on the dedicated server), decodes the JSON wire arguments (ints
restored, card ids → display cards, payloads that aren't the right shape
dropped) and calls a port with typed arguments:

- **`MultiplayerSync.client_board: ClientBoard`** — what a client receives:
  the prompt RPCs (`_rpc_*_requested`, `_rpc_cards_revealed_shown`), effect
  highlights and stack, action context, applied state (`apply_state` after
  each broadcast), log, chat, first-player choice, rematch, game end, replay,
  play cancelled. Dropped on the host.
- **`MultiplayerSync.host_board: HostBoard`** — what the host receives:
  first-player choice, concede, claim-win, rematch, chat. Each takes the
  sender's **seat**, resolved from `net.peer_player_map` (a seatless sender
  is dropped). Dropped on a client. Peer→peer RPCs (chat, rematch requested
  / with deck / declined) go to whichever port matches the receiving side.
  Chat never trusts the seat in its RPC argument: the host uses the seat
  map, a client attributes it to its opponent.

| Board | `client_board` | `host_board` |
|---|---|---|
| `scenes/board/game_board.gd` | `GameBoardClientPort` | `GameBoardHostPort` (listen-server host) |
| `tests/harness/stub_client_board.gd` | inner `Port` → signals | base no-op (never a host) |
| `scripts/server/headless_board.gd` | base no-op (never a client) | inner `HostPort` |

A new PlayerInput prompt needs a `show_<kind>` on `ClientBoard` (and the two
adapters): `check_player_input_contract.py` fails when a `<kind>_requested`
signal of SignalPlayerInput has no port method, and when any `ClientBoard` /
`HostBoard` override's types drift from the base. A new lifecycle RPC gets a
typed method on the port for its receiving side. Decoding and routing are
unit-tested in `tests/unit/session/test_client_board_port.gd` and
`test_lifecycle_ports.gd`; the multiplayer harness
(`tests/harness/run_harness.sh`) covers the stub and HeadlessBoard
end-to-end — run it after touching either port.

## Automated seats and LESSON mode

`GameSession.is_automated_seat(pid)` is true for a seat nobody at this
screen plays: the bot's (SOLO_BOT) or a lesson's **scripted seat**
(`NetworkManager.Mode.LESSON`, `SessionConfig.is_lesson` /
`scripted_seats`, built by `from_singletons`; the human sits at
`NetworkManager.LESSON_HUMAN_SEAT`). EffectUIRouter and SelectionController
never open that seat's prompts (its reveals auto-acknowledge), and the
board disables the action panel and skips confirmations on its turn —
whatever drives the seat (BotPlayer, the lesson runner's PlayerInput)
answers. For a LESSON config `start_host_session` installs a
`LessonPlayerInput` (`scripts/tutorial/README.md`): it answers the scripted
seat from the lesson script and never asks for phase-step confirmations.
A LESSON board also hides the scripted seat's hand and hidden log
cards, records no replay and swaps the system menu
(`SystemMenuController.setup_lesson_menu`: Restart and Exit lesson emit
`GameBoard.lesson_restart_requested` / `lesson_exit_requested`)
(hunterdurbin/godzilla-sim-issue-tracker#186, ADR 0009). Tests:
`tests/unit/session/test_automated_seat.gd`,
`tests/ui/LessonModeBootTest.tscn`.

Whether the match is a multiplayer one at all is recorded once, when
MultiplayerSync is ready (`is_multiplayer_match`, also read by `BoardSfx`):
NetworkManager's mode can change under a live lobby-bot board, which must
still never broadcast.

Match facts both peers know live on GameSession, not on a board:
`first_player_id` and `match_clock` (`MatchClock`), cleared for a rematch
by `reset_match_facts()`; the sub-phase comes from
`game_state.current_sub_phase`. The one board field the session layer still
reads is `_board.local_player_id` (MultiplayerSync, EffectUIRouter).

Multiplayer battle_zones are per-card (`compute_playable_data()` sends a
Dictionary card-id → zones, not a flat array).

## The send port (`MatchCommands`)

Every game action (GLOSSARY) and engine-choice answer the board side sends
goes through `GameSession.commands: MatchCommands` (ADR 0009,
hunterdurbin/godzilla-sim-issue-tracker#177): `submit_action(action,
params)`, `resolve_confirmation()`, `resolve_first_player(seat)` and one
`resolve_<kind>` per PlayerInput prompt. Callers (GameBoard,
SelectionController, FirstPlayerUI, EffectUIRouter) keep their UI
bookkeeping (`_action_pending`, button disabling, "is this prompt mine")
and never ask who runs the engine.

| Adapter | Installed | Sends to |
|---|---|---|
| `LocalMatchCommands` | GameSession's default; GameBoard re-installs it on a host / solo board with its FirstPlayerUI as the first-player sink | `session.turn_manager.submit_action`, `session.player_input.resolve_*` (read per call; an answer with no live PlayerInput is dropped) |
| `RemoteMatchCommands` | GameBoard `_ready` on a client | `MultiplayerSync.send_to_host(_rpc_X, args)`: `_rpc_submit_action` / `_rpc_<kind>_resolved`, wire format as the host decodes it (a dismissed reveal sends nothing) |

`resolve_opponent_choice(seat)` (All Together's `choose_opponent`,
OpponentChoicePrompt; hunterdurbin/godzilla-sim-issue-tracker#232) has no
remote adapter yet: the table is host / solo only
(hunterdurbin/godzilla-sim-issue-tracker#211 row 5), so
`RemoteMatchCommands` keeps the base no-op and no RPC carries it.

On the board, nothing calls the port but `BoardInputRouter`
(`scenes/board/modules/board_input_router.gd`, ADR 0009,
hunterdurbin/godzilla-sim-issue-tracker#178): input handlers build a
`BoardIntent` (`PLAY`, `END_MAIN`, `ANSWER` with the `resolve_<kind>` name
as `prompt`, `CONFIRM_STEP`, `CHOOSE_FIRST_PLAYER`, `CONCEDE`) and
`submit` it; the router's executor resolves hand indices from the card ids,
runs the board's `_before_action_sent` bookkeeping for a game action and
calls the port. The steps toward one — an action button (`BEGIN_ACTION`),
a hand pick or a drag pickup (`PICK_HAND_CARD`; the drag's drop on a target
is its `PLAY`, hunterdurbin/godzilla-sim-issue-tracker#181), a prompt's zone /
strategy pick
(`PICK_ZONE`, `PICK_STRATEGY`; also the strategy zone a strategy card is
played into, sent as the action's `strategy_index` and validated by the host,
rule 10.5.2.1.3, hunterdurbin/godzilla-sim-issue-tracker#189), a multi-pick
toggle (`TOGGLE_PICK`),
`CANCEL`, `BEGIN_END_MAIN` — are staging intents through the same policy,
run by SelectionController's state machine
(hunterdurbin/godzilla-sim-issue-tracker#179).
The gallery overlays (deck search, card select, deck
arrange, rank-up, reveal) answer the same way
(hunterdurbin/godzilla-sim-issue-tracker#183): EffectUIRouter hands each
overlay a resolve callback that builds the `ANSWER` intent (value shapes in
its header) and passes it to `answer_sink`, which GameBoard sets to
`BoardInputRouter.submit`. EffectUIRouter calls the port itself only for a
reveal nobody dismisses: the bot's seat, the dedicated server, and a board
with no reveal overlay registered.

**The policy seam** (hunterdurbin/godzilla-sim-issue-tracker#184,
hunterdurbin/godzilla-sim-issue-tracker#152 rows 5, 21):
`GameBoard.input_router.policy` is the `IntentPolicy` asked about every intent but a read-only one (looking is never refused) and `CONCEDE` (a player can always leave); a lesson
installs a subclass. A refused intent emits `input_router.intent_refused`
and runs nothing — the prompt, gallery overlay (its resolve callback closes
it only once accepted) or placement step stays open. The board narrows what
it offers by probing the same policy (`input_router.allows`, intents with
source `BoardIntent.PROBE` that name only what the gesture has chosen so
far, e.g. a `BEGIN_ACTION` with no card, a `PICK_HAND_CARD` with no zone);
`GameBoard.refresh_actions()` re-derives the offers after the policy's
answers change (installing a policy calls it). A policy answers a probe as
it would the gesture: map each kind onto the step's game action — staging
kinds to the action they lead to with the unchosen fields omitted, `PLAY` /
`END_MAIN` / `ANSWER` to the action or answer itself.

`scripts/tools/check_board_intents.py` fails on an engine or RPC send
outside the adapters (and MultiplayerSync's host-side decode), and on a
port call in `scenes/` outside BoardInputRouter (or in EffectUIRouter, but
for that reveal auto-dismiss). Other sends
(prompts and lifecycle — chat, concede, rematch, resync) still call
`_sync._rpc_X.rpc(...)` directly. Adapters are unit-tested in
`tests/unit/session/test_match_commands.gd`.

## Conventions

- Signals on the bus/forwarding shims carry
  `@warning_ignore("unused_signal")`.
- Scene contract (validated by `scripts/tools/check_designer_contract.gd`):
  a board scene's root is named `GameBoard` with a `GameSession` child
  containing `MultiplayerSync` (+ `EffectUIRouter` recommended).
