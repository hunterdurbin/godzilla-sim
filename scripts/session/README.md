# scripts/session/ — session glue (engine ↔ board ↔ network)

Owns everything between the pure engine (`scripts/core/`) and a concrete
board: session lifecycle, multiplayer state sync, and effect-UI routing.

## Files

| File | Role |
|---|---|
| `game_session.gd` | `GameSession` — owns the TurnManager/engine graph for one match, exposes `events` (GameEvents bus); the node a board parents to drive a game. On a GameBoard it is public as `GameBoard.session`, the one place to ask for the match's state (`turn_manager`, `match`, `table`, `commands`, `match_host`, `first_player_id`, `bots`, `presentation_gate`, `replay_recorder`): the board keeps no copies or forwarders of them. A board module keeps its own (`BoardModule.find_session`, from `_ready`); read `GameBoard.session` when you hold the board instead. `turn_manager` is read-only: `start_host_session` builds it and `discard_match` drops it. `save_data()` is the only maker of a live match's save (Save Game, the F4 editor): {} while `TurnManager.can_save()` is false |
| `multiplayer_sync.gd` | **The match's `@rpc` surface (all 52 match RPCs; connection/lobby RPCs live on NetworkManager and the lobbies, under the same `RpcSenderGuard`).** Serializes state/actions between host and clients; owns the host's log/sound/flight broadcast buffers (`queue_log_token` — which blanks hidden cards' ids, `GameLog.for_broadcast` — `queue_sound`, and `queue_flight` — each peer's envelope `fl` blanked for its seat, `CardFlight.for_viewer`); gates every RPC by direction and decodes it onto the `ClientBoard` / `HostBoard` port; reads no board field (whose side this screen shows is `table.viewer()`) |
| `remote_prompts.gd` | `RemotePrompts` — the host's one open remote prompt (GLOSSARY), owned by MultiplayerSync as `prompts`: opens, remembers, resends and clears it, judges the answers and decodes it on the client (§ Remote prompts) |
| `client_board.gd` | `ClientBoard` — what a client receives: no-op typed `show_<kind>` per PlayerInput prompt, effect highlights and stack, action context, applied state, card flights (`play_flights`, before the state applies), log, chat, first-player choice, rematch, game end |
| `host_board.gd` | `HostBoard` — what the host receives, with the sender's seat: first-player choice, concede, claim-win, rematch, chat; plus the session's host callbacks (player names changed, resync re-prompt). HeadlessBoard's adapter hands the match calls to MatchHost |
| `match_host.gd` / `local_seats.gd` | `MatchHost` — the host's match flow (start, coin flip, broadcast on change, seat routing, match end, rematch negotiation and restart), on `GameSession.match_host`, host only — and `LocalSeats`, the board's adapter for the seats played at its screen; see § The host's match flow |
| `presentation_gate.gd` | `PresentationGate` — whether the board is a Quiet board (GLOSSARY): named busy sources (`set_busy`, `watch` a `busy_changed(busy)` signal; one gate per board, a watch is never undone), `is_busy()`, `busy_changed`, and `wait_change(tree, seconds)` (a signal at the next change or the timeout, made leak-safe: only its timer holds the wait). GameBoard `_ready` builds one from FlightQueue (`card_flights`) and TurnToast (`turn_toast`) and sets `GameSession.presentation_gate` before MatchHost.prepare; `setup_bots` (`_make_bot`) hands it to every bot, which waits on it before each answer, at most about 3 s (`BotPlayer._delay`; ADR 0012; hunterdurbin/godzilla-sim-issue-tracker#256). No board (headless server, unit tests, sims): no gate, never waits. A new one-off board effect with a duration watches in on GameBoard; the bot never changes for it |
| `bot_match_setup.gd` | `BotMatchSetup` — MatchHost's bot-game setup before a build: the RNG seed (`NetworkManager.bot_seed`, a save's) and, at Head-to-head, the bot seat's random deck on a rematch (an All Together table's bots keep their picked decks); the static half puts the match's bot on NetworkManager, with the player's action speed and playstyle, on every way into a bot game: `apply_saved_settings` (Solo v Bot, All Together setup, a lobby's bot game: the menu's difficulty and seed too) and `apply_save` (a loaded match: the save's difficulty, and its `bot_playstyle` when it names one; hunterdurbin/godzilla-sim-issue-tracker#452) |
| `match_clock.gd` | `MatchClock` — each player's think time for the stats report; on `GameSession.match_clock`, kept by the host only (not in the broadcast) |
| `match_commands.gd` | `MatchCommands` — the send port for game actions and engine-choice answers (see § The send port) |
| `local_match_commands.gd` / `remote_match_commands.gd` | Its adapters: host / solo (TurnManager, PlayerInput) and client (RPCs to the host) |
| `board_intent.gd` / `intent_policy.gd` | `BoardIntent` — what the player asked the board for, by seat / card instance id / zone (staging, commit and read-only kinds) — and `IntentPolicy`, which BoardInputRouter asks before running one (default allows all); see § The send port |
| `effect_ui_router.gd` | Routes effect-driven UI requests (choices, zone targets, highlights) between engine PlayerInput signals and board UI / RPCs; on the dedicated server (`bind_all_prompts`) it also mirrors the effect stack and the effect zone and card highlights to every client (a GameBoard host's EffectStackPanel / EffectHighlightController send those themselves). The board prompts are asks on the board's BoardAsks: `_BOARD_ASK_KEYS` lists the keys bound here, and `open_board_ask(key, seat, args)` is the one opener — a local seat's prompt on a host / solo board, and a prompt RPC'd to a client (GameBoardClientPort) — which hands the key to `board_asks.open_kind` (BoardAsks' `KINDS` builds the ask; the router names no presentation class: `board_asks` is a duck-typed `Node` the scene injects). **Off-turn cue** — one rule (`_cue_if_off_turn`) for the asks whose kind cues (`board_asks.cues_off_turn`: hand card, hand discard, zones target) and the rank-up overlay: it plays `action_required` when the *prompted* seat is not the turn seat (`GameSession.match.current_seat()`, MatchView: the engine's on a host, the snapshot's on a client). Two cue changes came with it (hunterdurbin/godzilla-sim-issue-tracker#278): the host's zones target now cues off turn too (it cued only on a client), and the rank-up cue checks the prompted seat, not the viewer — in hotseat it used to follow the turn alone (hunterdurbin/godzilla-sim-issue-tracker#285) |
| `board_module.gd` | `BoardModule` base — helpers for board submodules to find the session/board via the named "GameBoard" subtree |
| `table_view.gd` / `seat_fill_policy.gd` | `TableView` — the Table and its seats as this screen sees them, on `GameSession.table` — and `SeatFillPolicy`, which fills its seats; see § The Table view |
| `match_view.gd` / `host_match_view.gd` / `client_match_view.gd` | `MatchView` — the match as this screen shows it, on `GameSession.match` — and its two adapters: `HostMatchView` (the engine) and `ClientMatchView` (the state broadcasts); see § The match view |
| `seat_container.gd` | Seat/player-slot mapping helper for board layouts. `player_board_scene` is the path of the board it builds when it holds none (default PlayerBoard.tscn; cleared: the seat stays empty) |
| `session_config.gd` / `net_context.gd` | Per-match configuration and network-context plumbing |
| `local_table_setup.gd` | `LocalTableSetup` — a local All Together table as `scenes/menus/AllTogetherSetup` leaves it on `NetworkManager.local_table` (you plus 2–3 bots in the order added, each bot's difficulty, the format); `SessionConfig.from_singletons` seats it in Solo v Bot mode; `LocalTableSetup.apply_save(data)` parks the table a save was taken at (Extras Load Game, Play From Here, F4 Load/Turn…) and, in Solo v Bot, its bot (`BotMatchSetup.apply_save`), decks from DecklistManager's per-seat selections (hunterdurbin/godzilla-sim-issue-tracker#234), which `apply_save` first restores from an All Together save's `deck_picks` (#342) |
| `state_codec.gd` | State encode/decode helpers used by sync |
| `bound_label.gd` / `session_bound_label.gd` | Label bindings that track session state values |

## The board ports (`ClientBoard` / `HostBoard`)

No RPC reaches a board directly (hunterdurbin/godzilla-sim-issue-tracker#35
row 30, hunterdurbin/godzilla-sim-issue-tracker#44). MultiplayerSync gates
each RPC by direction with `net.is_host()` (a NetContext, so it answers per
room on the dedicated server), decodes the JSON wire arguments (ints
restored, card ids → display cards, payloads that aren't the right shape
dropped) and calls a port with typed arguments. A remote prompt's RPCs hand
that to `RemotePrompts` (§ Remote prompts):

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
  A rematch deck goes only to the host, which builds the next match
  (`send_rematch_with_deck`): a client's port hears that the opponent's deck
  changed, with no payload (hunterdurbin/godzilla-sim-issue-tracker#376).
  Chat never trusts the seat in its RPC argument: the host uses the seat
  map, a client attributes it to its opponent.

**Who may send it** (hunterdurbin/godzilla-sim-issue-tracker#204). Every
handler is `any_peer`, and the dedicated server relays one client's
broadcast to the other under the original sender's peer id, so the
direction gate alone let a modified client reset its opponent into a
rematch, end its game or open prompts on it. A client takes a host ->
client RPC (the `client_board` ones above, the ability banner) only through
`_from_authority(&"<handler>")`, the handler's first statement: from
`net.host_peer_id` (peer 1 in every mode: LAN host, relay host, dedicated
server) or as a direct call (sender 0, no RPC: tests); anything else is
dropped with one `[RpcGuard] Rejected RPC ...` warning per sender and
RPC. On the host it drops the RPC silently, as the old gate did. The
host side keeps its seat check (`_sender_seat()`; an answer's is compared
with the open prompt's in `RemotePrompts.answer`), and
the four peer-to-peer RPCs (chat, rematch requested / with deck / declined)
stay open on a client: they are the opponent's own.
The rule itself is `RpcSenderGuard` (`scripts/net/rpc_sender_guard.gd`),
which NetworkManager shares: a client seated on the dedicated server hears
its opponent's RPCs on every node of its tree, so NetworkManager's
host -> client RPCs and the public lobby's deck request open with
`from_host_only` (a client takes them only from the host; the host never
does), its two-way version exchange and leaving with `from_authority` (the
host takes its client's), its client -> host `_rpc_board_ready` with
`from_seated_client` (the host takes it only from the seated client); the lobbies' client -> host deck sends run only
on LAN / the WebSocket relay.
`scripts/tools/check_rpc_sender_guard.py` holds every `@rpc` handler under
`scripts/` and `scenes/` to one of these kinds (or a listed exemption with
its reason). The harness's `--malicious` client (`MALICIOUS=1
tests/harness/run_harness.sh`) broadcasts forged host -> client RPCs
through the server's relay; its opponent fails if one gets through.

| Board | `client_board` | `host_board` |
|---|---|---|
| `scenes/board/game_board.gd` | `GameBoardClientPort` | `GameBoardHostPort` (listen-server host) |
| `tests/harness/stub_client_board.gd` | inner `Port` → signals | base no-op (never a host) |
| `scripts/server/headless_board.gd` | base no-op (never a client) | inner `HostPort` |

GameBoardClientPort opens a board prompt through
`EffectUIRouter.open_board_ask` with the viewer's seat, and a gallery
overlay through the router's `show_*` — no GameBoard hop between
(hunterdurbin/godzilla-sim-issue-tracker#278).

A new PlayerInput prompt needs a `RemotePrompts` kind (§ Remote prompts) and
a `show_<kind>` on `ClientBoard` (and the two adapters):
`check_player_input_contract.py` fails when a `<kind>_requested` signal of
SignalPlayerInput has no port method, and when any `ClientBoard` /
`HostBoard` override's types drift from the base. A new lifecycle RPC gets a
typed method on the port for its receiving side. Decoding and routing are
unit-tested in `tests/unit/session/test_client_board_port.gd` and
`test_lifecycle_ports.gd`; the multiplayer harness
(`tests/harness/run_harness.sh`) covers the stub and HeadlessBoard
end-to-end — run it after touching either port.

## The host's match flow (`MatchHost`)

`GameSession.match_host: MatchHost` runs a hosted match (ADR 0014,
hunterdurbin/godzilla-sim-issue-tracker#275): a board creates it on a host
with `GameSession.host_match(local_seats, claim_win_check, stats_details)` (a client never does, and keeps
`match_host` null) and calls `start(config, loaded_save = {})`: `prepare()`
then `begin()`, which a board that lays itself out around the built match
calls apart (GameBoard: prepare in `_ready`, begin a frame later). It is RefCounted; `discard_match()` calls its
`teardown()` before tearing the TurnManager down (a first-player wait ends
without starting the match; the rematch negotiation is forgotten), and the
MatchHost stays for the next start.

- **Start, by mode** (read from the SessionConfig and the TableView).
  `prepare(config = null, loaded_save = {})` seeds the RNG (a save's
  `game_seed` > 0; at a bot table `NetworkManager.bot_seed`, drawn when
  unset and announced in the log — a seed the player or a save set is kept
  for every rematch, a drawn one drawn afresh; the RNG is randomized again when
  the session leaves the tree, or for a next match with no seed of its own, but
  only if a match here seeded it, so a seed a runner sets before a match
  without a bot stays), re-picks the Head-to-head bot
  seat's random deck on a rematch (both through `BotMatchSetup`,
  `bot_match_setup.gd`, in that order), builds the match through `start_host_session` (seen
  from `table.viewer()`; `config` null = `SessionConfig.from_singletons()`,
  read after the seed and the pick; GameSession's `session_started` fires
  inside, so a board's per-match wiring connects before MatchHost's), binds
  it, sets up each BOT seat's BotPlayer (`GameSession.setup_bots`: one per
  BOT seat, at its seat's `SessionConfig.bot_difficulties` entry, else
  `NetworkManager.bot_config`) and, for a screen that plays a seat and is
  not a lesson, the replay recorder (opened first thing, before the seed
  line, which it records with every MatchHost log line; started once the
  match is built: hunterdurbin/godzilla-sim-issue-tracker#344). `begin()`
  resumes a loaded save (`match_resumed` first; a lesson's runner resumes
  its own) or decides the first player: All
  Together the drawn one (AT-4.2.1;
  hunterdurbin/godzilla-sim-issue-tracker#269), Head-to-head with a remote
  seat the coin flip (its winner chooses), with a bot the human here
  chooses, otherwise (hotseat) seat 0. A match that ends before that
  choice (a player leaves) closes it: `call_off_start()`, on every game end
  and, for an end the engine does not know of, from the board. A late answer
  is dropped, a match over before `begin()` does not begin, and with no
  `has_first_player()` no stats are reported (the report names the starting
  player). A client that resyncs is told again how the choice stands
  (`resend_first_player_choice`,
  hunterdurbin/godzilla-sim-issue-tracker#420): its choice or its wait while it
  is open, for a board opened since (an app restart), and that it is over once
  it is made. FirstPlayerUI keeps what it already shows, and the choice is
  answered once.
- **The client's board first** (LAN and relay,
  hunterdurbin/godzilla-sim-issue-tracker#397). The host begins the match once
  the client's board is ready: a message for a board that does not exist yet
  is lost. The client's GameBoard says so at the end of `_ready`
  (`NetworkManager.announce_board_ready` → `_rpc_board_ready`), and again on
  each reconnect, once it has reset its state stream; the host counts it once per
  start and connection, from its seated client only. It is NetworkManager's
  RPC because the client's board can be up before the host's. While
  `net.awaits_client_board()`, `prepare()` has MultiplayerSync hold its sends
  (`hold_sends`: state broadcasts, and what `send_to_peers` is given, such as
  chat or a result) and `begin()` waits, a loaded save's resume included.
  `client_ready()` (GameBoard connects it to
  `NetworkManager.client_board_ready`) sends the state, then what was held,
  then begins. A rematch does not wait: the client's board is open, and the
  messages arrive in order. Nothing new shows on the host's screen, and there
  is no time limit: the host can leave or concede as ever, and a client that
  drops is a drop like any other. One that came before the board listened is
  caught up at the end of `_ready` (`ReconnectController.catch_up`), on either
  side. After a drop the host's overlay and Claim Win stay until the client's
  board is ready again, not just connected. Until then a claimed win offers no
  rematch, and a host that leaves waits for no replay handover
  (`NetworkManager.opponent_is_there`). A relay client whose app closed
  comes back by the main menu's Reconnect, or by the code of a private room:
  once its version is known to match, the host tells it again that the match
  started (`_rpc_start_game(true)`), and its board opens and asks for the state.
  It keeps the deck the host was given. A board that is open ignores the
  message. A public room does not repeat the start: the relay lists it again
  while the client is away, so whoever joins may be someone else; they stay in
  the lobby while the host waits or claims the win. That player keeps the
  room's one client place: a Reconnect meanwhile fails with the menu's message
  and can be tried again.
- **The reconnect session** (`GameSettings`, `[reconnect]` in settings.cfg;
  hunterdurbin/godzilla-sim-issue-tracker#419) is what the main menu's
  Reconnect goes back to, for a client, within 90 minutes. A relay client
  saves it when it reads the start, before its board opens
  (`NetworkManager.save_reconnect_session`), and again when the board opens and
  at each rematch. A client whose app closes before the start arrives has none.
  It is cleared when the end panel shows, whatever ended the match
  (`ReconnectController._keep_session`), when the player leaves the board for
  the menu, a match that never began included, and by the Reconnect dialog's
  Dismiss or a version mismatch. A lobby saves none: a refused deck or a
  declined match has nothing to clear. If the match ends while the app is
  closed, the session cannot know: Reconnect shows the result while the host is
  still on its end panel, and fails with the menu's message once the room is
  gone. LAN has no session.
- **The dedicated server** waits for both BOARD_READY messages before it
  builds the match (`GameRoom.mark_board_ready`), so a room never holds.
- **Seat routing.** Each seat-addressed event goes by `table.kind(seat)`:
  REMOTE → `MultiplayerSync.send_to_seat(seat, _rpc_X, args)` (every peer of
  the seat in `net.peer_player_map`; none when it is disconnected, whose
  resync sends the open remote prompt again, § Remote prompts), LOCAL
  → the board's `LocalSeats` adapter, BOT / SCRIPTED → nobody.
- **Match end** (hunterdurbin/godzilla-sim-issue-tracker#365). On the
  engine's `game_ended` MatchHost, once per match and in this order: closes an
  open first-player choice; broadcasts the final state; closes the open remote
  prompt; sends the result (with a remote seat); finishes and saves the
  replay, where one is recorded, and holds the client's copy
  (`ReplayRecorder.export_compressed`); reports the match to the stats; then
  emits `match_ended`, on which GameBoard shows the end panel
  (`EndGameController.on_match_ended`) and HeadlessBoard tells its room. The
  report's `is_public` and `reporter` come from the board's `stats_details`
  (`host_match`'s last argument, a `() -> Dictionary`; {} = not reported: any
  GameBoard but a relay host's, a server or room without stats); the format
  and the decks from the match's config. MatchHost never reads the network
  mode. A LAN opponent's drop ends a started match the same way, through
  `claim_win` with the board's own end panel
  (`EndGameController.end_by_disconnect`;
  hunterdurbin/godzilla-sim-issue-tracker#396); before a first player is
  chosen it ends nothing in the engine, so none of this runs.
  Every host sends the result through
  `MultiplayerSync.send_game_ended`, which records it; a resync after game
  over re-sends that peer the recorded result instead of a prompt, so
  a client back after a claimed win sees the end panel
  (hunterdurbin/godzilla-sim-issue-tracker#297).
- **The client's replays** (hunterdurbin/godzilla-sim-issue-tracker#378). A
  GameBoard host holds each finished match's replay
  (`MultiplayerSync.hold_replay`; a rematch's reset keeps them) and sends
  them all, oldest first, once there is no rematch: the client declined, or
  the host's player leaves or closes the window
  (`EndGameController._hand_over_replays`). It closes the rematch first
  (`MatchHost.close_rematch`: no request counts, `reoffer_rematch` shows
  nothing, a resync adds the decline), and it ends with
  `_rpc_replays_sent`. They go one at a time: the client saves each and
  answers with `_rpc_replay_saved`, on which the host drops it and sends the
  next (`confirm_replay`), so a long run never has more than one replay in
  the relay connection's 1 MB buffers. If the client drops in between, what
  it has not confirmed stays held (`stop_handover`). The side that leaves
  (SystemMenuController, mid-match too; a closing host window through
  `AppQuit.finish_first`) stays
  connected until the last one is across, or until none got across for
  `EndGameController.HANDOVER_STALL_S` (2 s); with nobody there, nothing
  held or on the dedicated server it leaves at once. Two RPCs, because no
  transport says it for both sides: ENet's disconnect-when-sent helps only a
  LAN host, not the relay, and a leaving client has to hear that nothing
  more is coming.

  | Event | REMOTE RPC | `LocalSeats` call |
  |---|---|---|
  | first-player choice (the coin flip's chooser chooses, the others wait) | `_rpc_first_player_choice_requested` / `_rpc_first_player_waiting` | `offer_first_player_choice(seat, chooser)` |
  | action context (`awaiting_player_action`, and `resume_action_prompt` while the engine awaits an action) | `_rpc_receive_action_context` (after a flushed broadcast) | `prompt_action(seat, valid_actions)` |
  | advance confirmation (`SignalPlayerInput.confirmation_requested`) | `_rpc_confirmation_requested` | `request_confirmation(seat, prompt, setting)` |
  | cancelled play (`GameEvents.play_cancelled`) | `_rpc_play_cancelled` | `restore_cancelled_play(seat)` |

- **Signals:** `match_changed` (a phase began or ended, a sub-phase changed,
  a player's hand / zones / rage / monster / discard / deck / strategy zones
  changed; the broadcast is already queued), `log_message(token)` (the bot
  seed, the coin flip and first-player lines), `first_player_decided(seat)`
  (right before the first turn), `match_resumed` (a loaded save, right
  before it resumes),
  `match_ended(winner_id, reason_key)` (the match end above is done),
  `rematch_deck_changed(seat, deck_name, monster, main)` (a deck that passed
  the match's format check, for the board to store), `rematch_asked(seat,
  deck_changed)` (a request that counts; GameBoard logs a remote player's),
  `rematch_declined_by(seat)` (a player declined, the negotiation reset;
  GameBoard's end panel says so and takes Rematch down) and `rematch_agreed`
  (every LOCAL / REMOTE seat asked; the board builds the next config and
  calls `restart(config)`). The first player arrives through
  `first_player_chosen(sender_seat, chosen_seat)`, taken only from the
  chooser and only for seat 0 or 1: no per-frame poll.
- **HostBoard port calls** a host board serves through it:
  `first_player_chosen`, `concede`, `can_claim_win` (the match is live and
  the board's `claim_win_check` — `host_match`'s required
  `(seat: int) -> bool` argument — allows it: the dedicated server's
  reconnect grace; never on GameBoard, whose claimant's opponent is the
  host), `rematch_requested` / `rematch_with_deck` /
  `rematch_declined` (announced as `rematch_declined_by`),
  `resume_action_prompt`. Chat and player names stay on the board.
  The port's signatures are unchanged.
- **Claim-win:** `claim_win(seat)` ends a live match in the engine
  (`TurnManager.claim_win`, reason `STR_LOG_REASON_OPPONENT_DISCONNECTED`):
  a relay host's own, from its reconnect overlay (ReconnectController), and
  a LAN host's when its opponent drops, for whom there is no reconnect
  (`EndGameController.end_by_disconnect`). A
  remote claimant's goes to the same `TurnManager.claim_win` from
  MultiplayerSync's `_rpc_claim_win`, once `can_claim_win` allowed it. The engine is the one source of "match over", so
  the game-over path runs as for any other end and a rematch is negotiated
  here once the opponent is back.
- **What stays on a board:** its local-seat UI, its log sink, and its own
  per-match wiring (on GameSession's `session_started`): the dedicated
  server's log and flight wiring and its stall watchdog (fed by
  `match_changed`).
- **Adapters:** the dedicated server's HeadlessBoard (no-op `LocalSeats`:
  it seats nobody) and GameBoard (`scenes/board/game_board_local_seats.gd`,
  `GameBoardLocalSeats`: FirstPlayerUI's choice or wait, the action
  buttons, the advance confirmation with the seat's auto-skip setting, the
  dragged card back to hand). Both restart a rematch through MatchHost:
  `restart(config)` (the server) is `prepare_restart(config)` then
  `begin()`; GameBoard calls `prepare_restart` from `execute_rematch` and
  begins a frame later. `prepare_restart` drops the broadcast buffers, runs
  `GameSession.reset_match()` (the one reset: MultiplayerSync resets on its
  `match_reset`), tears the old match down, sends `_rpc_execute_rematch`
  when a seat is remote, then `prepare()`. A NEGOTIATED table's requests
  (the host's own press, the client's RPCs) are counted here; an IMMEDIATE
  one (solo, bot, hotseat) restarts on the press.
- **One change source** (PR 4): MatchHost's broadcast and `match_changed`
  are the only reaction to a change on a host. GameBoard redraws on it
  (`_on_match_changed`) and no longer broadcasts or redraws on the phase,
  sub-phase and area signals or the five card-moving GameEvents
  (`battle_card_played`, `monster_advanced`, `battle_card_crushed`,
  `counter_succeeded`, `monster_countered`). Four of them report an area
  change its mutator already announced; `counter_succeeded` fires before
  any mutation and may be followed by none (no retreat in zones 1–5, the
  rank-up only after `choose_rankup`, none at All Together without a
  candidate), so the board redraws at the next area signal, sub-phase or
  phase edge. ADR 0014's PR 4 paragraph records the render trace that found
  the board's drawing unchanged. The replay recorder's snapshot feed is the
  areas' own signals (`setup_replay_recorder`,
  `PlayerState.connect_area_changed`).
- Tests: `tests/unit/session/test_match_host.gd` (start per mode — coin
  flip, bot chooser, hotseat, All Together, save, lesson, seed
  announcement, recorder — routing by each kind, change source (every
  phase and area change, a card move announced by its area, the replay's
  feed), the decline, the
  wiring order after `session_started`, teardown, restart, claim-win and
  the negotiation after it),
  `test_match_end.gd` (the match end's steps per table, the replay, the
  report), `tests/unit/server/test_headless_match_end.gd` (the room told last),
  `test_bot_match_setup.gd` (the bot seed and the rematch deck re-pick) and
  `tests/unit/server/test_headless_rematch_deck.gd` (the rematch deck
  check), with a recording MultiplayerSync (`SessionTree.new(self, false,
  sync)`) and a recording `LocalSeats`.

## The Table view (`TableView`)

`GameSession.table: TableView` answers the board's seat questions in
GLOSSARY terms (maintainability T3,
hunterdurbin/godzilla-sim-issue-tracker#263;
`docs/architecture/maintainability-patterns.md` § T3): `viewer()` (the seat
this screen watches from), `acting_seat()` (the seat the pad drives: the
viewer, or the turn seat in hotseat; -1 with no seat of one's own),
`opponents_of(seat = viewer())`, `is_remote(seat)` (its engine choices open on
another screen), `is_played_here(seat)` (a LOCAL seat: whose turn the
turn indicators call "your turn"), `has_remote_seats()`,
`shows_hand(seat)`, `kind(seat)`
(`SeatKind` LOCAL / REMOTE / BOT / SCRIPTED), `has_kind(kind)`, `is_lesson()`,
`is_lobby_bot()`,
`rematch()` (`Rematch` NONE / IMMEDIATE / NEGOTIATED), `table()`,
`seat_count()`, and the signal `changed`, fired only when the Table, a
seat's fill or the viewer actually changed. Bot, lesson, lobby bot and
hotseat are seat fills, not Tables: hotseat is two LOCAL seats, a lesson a
SCRIPTED seat, the lobby bot a tag on a BOT fill.

- **Geometry is read, never copied.** The Table, the seats, their order and
  isolation come from `GameSession.game_state` on every call. A client has
  no GameState and assumes Head-to-head, one seat per fill, until online All
  Together (hunterdurbin/godzilla-sim-issue-tracker#236) puts the table on
  the wire; StateCodec is unchanged.
- **Fills come from `SeatFillPolicy`**, the only code that reads
  NetworkManager / SessionConfig for them (`check_table_view_reads.py`: a
  ratchet). A policy reads the singletons once, when made
  (`SeatFillPolicy.local(config)`, `SeatFillPolicy.server(seat_count)`), as
  the old flags were set once (NetworkManager's mode changes under a live
  lobby-bot board); `policy.fills(n)` gives one fill per seat of an n-seat
  match. GameBoard calls `GameSession.bind_table(session_config_override)`
  first thing in `_ready`; whose side it shows is the view's `viewer()`. The
  dedicated server's HeadlessBoard calls `bind_server_table(seat_count)`:
  every seat REMOTE, `viewer()` -1. The harness stub calls
  `bind_seated_table(seat)` when the server seats it (it has no
  NetworkManager seat; session tests call it too): its seat LOCAL, the other
  REMOTE.
  `start_host_session` refills the view
  from the policy, one fill per seat of the GameState it runs (a loaded All
  Together save seats more than the two filled before it), then `changed`
  fires if anything differs; `mark_client_started` calls `table.refresh()`.
- **`TableView.for_fills(state, fills, viewer)`** builds one without a
  session: tests and the replay viewer. A fill is a typed
  `TableView.Fill.new(kind, lobby_bot = false)` (the tag sticks only on a
  BOT).
- **Calls before binding** return -1 / [] / false, with no error; `kind` of
  a seat off the Table is REMOTE (nobody here plays it). A seat **of** the
  Table with no fill is a policy bug: `push_error`, and `kind` answers
  `TableView.UNFILLED_KIND` (BOT: nobody here, nobody remote), never REMOTE,
  so a local game can't read as online.
- **`changed`** compares the Table, every seat's kind and lobby-bot tag, and
  the viewer. The tag counts because `is_lobby_bot()` is one of the view's
  answers: a listener that re-reads on `changed` must not miss it.
- **Spectators** (planned, not built) are a viewer with no LOCAL fill:
  `acting_seat()` -1, every seat `is_remote`. Whether `shows_hand` shows them
  hidden cards is a rules decision for later, in that one function.
- **Kept out:** host or client (the "send to peers" sites keep asking
  `NetContext.is_host()`) and the mobile layout (`MobileLayout`). The board's
  old `is_multiplayer_game` sends (broadcast state, logs, chat, highlights,
  the effect stack, game end, concede, the client's commands port) ask
  `has_remote_seats()` (the same value) with `NetworkManager.is_host()` where
  they did: candidates for "broadcast if any seat is remote" moving into
  MultiplayerSync.
- **Reading it.** A board module keeps `BoardModule.find_table(self)` from
  its `_ready` (the same object for the session's lifetime), the one place
  an unbound view comes from; GameBoard, which owns the session, reads
  `session.table`. GameBoard's seat flags are gone
  (`_is_lobby_bot`, `is_hotseat_game`, `is_lesson_game`, `is_bot_game`,
  `is_multiplayer_game`), and so are its `acting_seat()` forwarder and
  `head_to_head_opponent_seat()` (modules ask the view), and its
  `current_seat()`: whose turn it is is the session's
  `match.current_seat()` (MatchView, § The match view: the engine's on
  host/solo, the last state broadcast's on a client; not in the view's
  source, which a client lacks). Its `opponent_row_seats()` went
  too: the row's left-to-right order is the screen's, not a seat question,
  so BoardTargets reads `all_together_layout.row_seats()`. `1 - <player id>`
  in scenes/ is banned (`check_table_view_reads.py`). That completes T3a.
  T3b (hunterdurbin/godzilla-sim-issue-tracker#264) is complete too:
  GameBoard's `local_player_id` (a copy of `viewer()`) is deleted, and the
  view's `viewer()` is the only answer to "whose side does this screen show"
  (the session layer, the dedicated server, the harness, the board and its
  modules all ask it). Outside NetworkManager (the network's seat, pre-Table
  state) the name is banned in scripts/, scenes/ and tests/
  (`check_table_view_reads.py`). SeatContainer still resolves its LOCAL
  seat from `NetworkManager.local_player_id`: its callers (HandSortButton,
  BoundLabel, and the PlayerBoard it instantiates, whose `viewer_seat` it
  sets and re-sets on a side swap: hunterdurbin/godzilla-sim-issue-tracker#286)
  resolve in their own `_ready`, before GameBoard binds the view. Hotseat is
  `acting_seat()`
  following the turn seat, `plays_every_seat()` ("every seat is LOCAL") for
  the log's viewer; a lesson is `is_lesson()`, a bot is `has_kind(BOT)`; a
  lesson's SCRIPTED seat is not a BOT;
  online is `has_remote_seats()` for the table, `is_remote(seat)` for one
  seat's prompt or panel (a seat field that idles at -1 keeps
  `has_remote_seats()` and the viewer compare), `rematch()` for how a
  rematch starts. Tests:
  `tests/unit/session/test_table_view.gd`, `test_seat_fill_policy.gd`.
- **Beyond the decided interface** (maintainability-patterns.md § T3 names
  none of these; why each exists):
  - `bind(fills, viewer)`: how a session installs fills; the doc gives only
    `for_fills`, which needs a view it owns.
  - `refresh()`: re-reads the GameState's Table on a new match or rematch,
    so `changed` can fire without a rebind (a client's first state).
  - `TableView.Fill.new(kind, lobby_bot)`: the doc's lobby bot is "a tag on
    a BOT fill", and a tag needs a typed value beside the kind.
  - `is_lobby_bot()`: one table-wide query (user decision, not per seat):
    the waiting lobby is the screen's, whichever seat the bot fills.
  - `has_kind(kind)`: the one scan `has_remote_seats`, `is_lesson` and the
    old `is_bot_game` share, instead of each caller looping `kind()`.
  - `plays_every_seat()`: the hotseat question ("every seat is played at
    this screen", the log viewer's); the doc's interface had no query for it.
  - `is_other_seat_here(seat)`: a seat played at this screen that is not the
    viewer's (hotseat's other seat, the bot's or the lesson script's): the
    hand ActionOffers collapses during a placement step. It was
    `not is_remote(seat) and seat != <the board's viewer copy>` at three
    sites.
  - `is_played_here(seat)`: a person plays the seat at this screen (its
    fill is LOCAL; off the Table `kind()` answers REMOTE, so no seat check
    of its own). The turn outline and toast ask it, so in hotseat every
    seat's turn is "YOUR TURN" while a bot's, a lesson script's or a remote
    seat's is the opponent's (hunterdurbin/godzilla-sim-issue-tracker#284,
    user decision); with "opponent's turn only" a hotseat table shows no
    indicator. It was `pid == <viewer>`, which in hotseat called seat 1's
    turn the opponent's; `acting_seat()` would have read
    `current_player_id` and depended on when the tracker drains. It sits
    beside `shows_hand(seat)`, which answers the same today, because the
    questions differ: whose turn this screen announces as its own, and
    whose hand it may show. They part once Spectators (a shown hand, no
    seat of one's own) or open hands (a shown hand that is not played
    here) exist, and each then changes alone.
  - `head_to_head_opponent_seat(seat = viewer())`: the one opponent at a
    Head-to-head table, -1 at All Together (no one opponent). What only
    Head-to-head has asks it: the opponent hand and its buttons, the mobile
    layout's other board, a client's one peer (chat), the
    pad's opponent-hand row. It was GameBoard's
    (`-1 if all_together_layout.active else 1 - <the viewer>`) and the
    `1 - x` idioms; `opponents_of(seat)[0]` would silently pick one opponent
    at All Together.
  - `is_head_to_head()`: which game the board starts (Head-to-head's
    first-player chooser vs All Together's drawn first player) and whether
    there is one opponent, asked as a yes/no instead of comparing `table()`
    with `GameState.Table` at each site; false before binding, like every
    unbound answer.
  - `GameSession.bind_table(config)` / `bind_server_table(seat_count)` /
    `bind_seated_table(seat)`: the doc places the view on the session but
    says nothing of who fills it; these are the adapters (a screen, the
    dedicated server, a screen seated with no NetworkManager seat: the
    harness stub, the issue's "the stub sets `session.local_seat`", and
    session tests; a real client GameBoard calls `bind_table`).
    `bind_seated_table` binds Head-to-head's two seats; online All Together
    (hunterdurbin/godzilla-sim-issue-tracker#236) will need the seat count.
  - `BoardModule.find_table(node)`: how a module reaches the session's view
    without `_board`, like `find_router` / `find_multiplayer_sync`.

## The match view (`MatchView`)

`GameSession.match: MatchView` answers what the board shows, without the
reader asking who runs the engine (GLOSSARY: MatchView;
hunterdurbin/godzilla-sim-issue-tracker#277): `has_state()`, `seat_count()`,
`player(seat)` / `players()`, `current_seat()` (whose turn it is; it took over
GameSession's `current_seat()`), `turn_number()`, `phase()`,
`seat_displays()` (one `MatchView.SeatDisplay` per seat: the player and what
`PlayerBoard.sync_to_display` draws — the seat's Total breakdowns
(`cp_shares` / `threat_shares`, TotalBreakdown Shares in the board's views:
the labels sum them, the CP / threat badges and the chips read them;
`cp_total()` / `threat_total()`; `recorded_totals` is a replay step's, in
place of the sums), the zone rank modifiers, the hand's cost
modifiers and CP previews), `threat_shares(seat)` / `threat_total(seat)`,
`zoom_entries(seat, location, index)`, `counter_opponent()` and
`is_isolated(seat)` (All Together's counter phase: the turn seat's counter
opponent, -1 without one, and whether a seat sits that counter phase out,
AT-5.4.1, AT-5.4.2; the client answers -1 / false until online All Together,
hunterdurbin/godzilla-sim-issue-tracker#236), and what the turn seat can play:
`playable()` (the action context's shape: `valid_actions`, `battle_cards`,
`battle_zones` per card instance id, `strategy_cards`, `monster_cards`,
`rage_cards`, `invade_cards`) and `battle_zones(seat, card_id)`.

- **Two adapters.** `HostMatchView` reads the session's engine on every call
  (TurnManager, effect handler, rules); `ClientMatchView`
  (`GameSession.client_match`) holds the last state broadcast and action
  context a client received. `match` is the host adapter while the session
  runs a TurnManager and the client one otherwise, so read it fresh.
- **The host's broadcast is the client's view.** MultiplayerSync's
  `_rpc_receive_state` hands the decoded state to
  `client_match.apply_snapshot(data, viewer)` and
  `_rpc_receive_action_context` the playable data to `receive_playable`,
  before calling the ClientBoard port (whose signatures are unchanged, so
  the stub and headless boards need nothing); MatchHost sends a remote turn
  seat `match.playable()` as its action context. The state message carries
  every seat (`players`, `total_breakdowns` {cp, threat: Shares per seat},
  the per-seat rank / hand lists, `modifier_breakdowns` for the zoom).
- **Written by the session's reception, not the port.** MultiplayerSync's
  client side writes into `client_match`, so all three boards that take a
  ClientBoard port (GameBoard, the harness stub, the headless board) get it
  with no port change; a port adapter never stores the snapshot itself.
- **Sizes.** The host shows every seat's Total breakdowns
  (`ModifierBreakdown.board_totals`, one entry per seat;
  hunterdurbin/godzilla-sim-issue-tracker#233); the client sizes itself from
  the snapshot (one seat per broadcast player) and answers no engine numbers
  ([] Shares: the printed totals, `MatchView.shown_shares`) past the end of
  a list. Before the first broadcast a client board
  stands in a blank seat each (`client_match.seat_blanks`).
- **Reset.** `client_match` resets itself on `match_reset` (GameSession
  connects it): blank seats, nothing playable, and the next broadcast draws
  the monster gradients again (`gradients_applied`). The turn number and
  phase stay the last match's until the next broadcast, so the turn label
  does not flash "Turn 0" during a client's rematch; a key a broadcast
  lacks keeps its last value too.
- **Shared helpers.** `MatchView.entry_or(list, seat, fallback)` (a
  per-seat list's entry, or the no-label value past its end) and
  `MatchView.shown_shares(shares, player, threat)` / `shown_total` (the
  seat's Shares, or its printed ones without engine numbers) serve both
  adapters.
- **Readers.** GameBoard's `sync_seat_boards` and the client monster
  gradients; LookController, LogOutline, MobileTrays' CP tray,
  ActionOffers (battle zones, restored buttons), HandPlays (what a
  hand card can do), PlayDrag (its targets), TurnTrackerModule,
  EndGameController's end text, ThreatDisplay, BoundLabel / SessionBoundLabel, the bug report,
  MatchHost and EffectUIRouter (the turn seat), AllTogetherLayout, and the
  harness (headless test client, online pilot).
- **Tests.** `tests/unit/session/test_match_view.gd` is the adapter contract:
  a host match (Head-to-head, and a 3-seat All Together one), its state
  broadcast taken in by a client's real MultiplayerSync, and both adapters
  answering the same display records, turn seat, turn and phase for every
  seat and the same zoom entries; each adapter's playable data and battle
  zones for the turn seat are checked against the RulesEngine queries
  directly.

## Automated seats and LESSON mode

`GameSession.is_automated_seat(pid)` is true for a seat nobody at this
screen plays: the bot's (SOLO_BOT) or a lesson's **scripted seat**
(`NetworkManager.Mode.LESSON`, `SessionConfig.is_lesson` /
`scripted_seats`, built by `from_singletons`; the human sits at
`NetworkManager.LESSON_HUMAN_SEAT`). EffectUIRouter and ActionOffers
never open that seat's prompts (a scripted seat's reveals auto-acknowledge;
a bot seat's, `is_bot_seat`, are left to the bot, which dismisses them after
its pause: hunterdurbin/godzilla-sim-issue-tracker#329), and the
board disables the action panel and skips confirmations on its turn —
whatever drives the seat (BotPlayer, the lesson runner's PlayerInput)
answers. For a LESSON config `start_host_session` installs a
`LessonPlayerInput` (`scripts/tutorial/README.md`): it answers the scripted
seat from the lesson script and never asks for phase-advance confirmations.
A LESSON board also hides the scripted seat's hand and hidden log
cards, records no replay and swaps the system menu
(`SystemMenuController.setup`: Restart and Exit lesson emit
`GameBoard.lesson_restart_requested` / `lesson_exit_requested`)
(hunterdurbin/godzilla-sim-issue-tracker#186, ADR 0009). Tests:
`tests/unit/session/test_automated_seat.gd`,
`tests/ui/LessonModeBootTest.tscn`.

Whether the match is a multiplayer one at all is recorded once, when
MultiplayerSync is ready (`is_multiplayer_match`, also read by `BoardSfx`):
NetworkManager's mode can change under a live lobby-bot board, which must
still never broadcast.

Match facts live on GameSession, not on a board: `first_player_id` (both
peers know it) and the host's `match_clock` (`MatchClock`), cleared for a
rematch by `reset_match_facts()`; the sub-phase comes from
`game_state.current_sub_phase`.

**The match reset.** `GameSession.reset_match()` starts the session's next
match afresh on any peer: it clears the match facts, then emits
`match_reset`, on which every module holding match state resets itself
(hunterdurbin/godzilla-sim-issue-tracker#276) — MultiplayerSync its delta
streams and in-flight prompt, EffectUIRouter its ability banner, and on the
board each module its own (`scenes/board/modules/README.md`). A host's
rematch runs it inside MatchHost's `restart()` / `prepare_restart()`
(hunterdurbin/godzilla-sim-issue-tracker#275), once, before the old match is
torn down and the next one built; a client's runs it when the host tells it
to (`GameBoard.execute_rematch`). Tests: `tests/unit/session/test_session_match_reset.gd`,
`tests/unit/board/test_match_reset.gd`.

The session layer reads no board field:
MultiplayerSync and EffectUIRouter ask `table.viewer()` for whose side this
screen shows (hunterdurbin/godzilla-sim-issue-tracker#264).

Multiplayer battle_zones are per-card (`match.playable()`, the action context's
playable data, sends a
Dictionary card-id → zones, not a flat array).

## Remote prompts (`RemotePrompts`)

What the host awaits from a remote seat (GLOSSARY: Remote prompt) is one
open prompt in `MultiplayerSync.prompts`
(hunterdurbin/godzilla-sim-issue-tracker#363): every engine choice
EffectUIRouter sends, and MatchHost's action context and advance
confirmation. Reveals, highlights, the effect stack and the first-player
choice are not remote prompts.

- `open(kind, seat, facts, ability)` sends a prompt to the seat's client and
  remembers it as sent. `facts` are named, as the engine has them: the
  kind's private definition (`_define`) holds their wire form, their order
  (the RPC's arguments) and the RPC. `ability` is the ability banner, sent
  just before a gallery prompt. The caller flushes the state broadcast first.
- `resend(peer_id)` sends the same messages again to the returning client
  (`resync_client`); a prompt opened while its player was away goes out then.
- **A prompt sent again** (hunterdurbin/godzilla-sim-issue-tracker#412).
  Each opened prompt has a number, sent just ahead of it both times
  (`_rpc_prompt_number`). A client that gets the number it got last asks its
  board (`ClientBoard.keeps_prompt`): still open there, the prompt stays as
  its player has it, picks and controller cursor included. One the client has
  answered since it last connected is not shown either: the answer is on its
  way (`RemoteMatchCommands` tells `prompts.answer_sent`). When the link
  dropped after the answer (`reset_client_stream`), it may be lost, and the
  prompt is shown again. An answer the host refuses gives the open prompt a
  new number, so the next resync shows it. Any other number is a new
  prompt, however alike. A GameBoard keeps every engine choice
  (`EffectUIRouter.shows_prompt`), but not the action context or a
  confirmation, whose buttons a drop locks; the harness stub keeps none, as it
  answers each when shown. Peers of different versions never get here: they
  refuse each other when they connect.
- **Language.** Prompts, options and reveal titles cross the wire as prompt
  texts (GLOSSARY; `PromptText`, `scripts/localization/README.md`): keys and
  values, never a sentence. The asks, EffectUIRouter's `show_*` and the
  advance confirmation put them into the language of the player who reads them.
- `clear()` once it is answered, the match ended (dedicated server) or the
  session reset. `is_open()`, `kind()`, `seat()` and `describe()` read it.
- `answer(kind, from_seat, args)` takes what an answer RPC brought
  (`_rpc_<kind>_resolved`, `_rpc_submit_action`;
  hunterdurbin/godzilla-sim-issue-tracker#364). It must answer the open
  prompt, from the seat that was asked, and the kind's own rule
  (`_judge_<…>`) must find it legal, checked against the host's copy of what it
  asked. Refused, it warns ("Rejected …") and leaves the open prompt as it
  was; accepted, the prompt is cleared before the engine goes on, which can
  open the next one at once.
- An answer's JSON may hold any value: `_parse`, `_index`, `_distinct_indices`
  and `_is_id_list` read it without a script error, and what they can't read
  is refused, never taken as a skip. A list's length is checked before its
  entries, and a warning never quotes the whole answer. A skip is
  legal only where the prompt offers one. A strategy target and a rank-up have
  none (5.15.1.2: the countered player chooses a monster card).
- An action is taken only while the engine awaits one, and is checked with
  `RulesEngine.validate_action`.
- An answer names cards by instance id alone, and the engine maps the ids to
  its own cards (`CardMover._take_picks`, `search_deck`, …).
- A card select also keeps the resolving card's own limits (`PickLimits`,
  `PICK_COLOR_LIMITS` in the card's script), found by the ability banner's
  card id: the overlay offers by the same rule on every screen
  (`EffectUIRouter.pick_limits`).
- `receive(kind, args)`, on a client: the prompt RPC's arguments become typed
  facts and go to the ClientBoard's `show_<kind>` (the action context also to
  the client's MatchView). One of the wrong shape is dropped with a warning.

A new kind: its RPCs (thin: the sender check, then `prompts.receive` /
`prompts.answer`), a `_define` line with its judge, and a row in
`tests/unit/session/test_remote_prompt_messages.gd`, which pins every kind's
messages, and in `test_remote_prompt_answers.gd`, which plays every kind from
the host to the client and back, legal answers and others; a kind without a
row fails.

**Resync requests.** The host answers a client's `_rpc_request_resync` at once
and in full (`resync_client`: the state, how the first-player choice stands,
and the open prompt or the result),
then at most once per `RESYNC_ANSWER_INTERVAL_MS`: one that comes sooner is held
until then, never dropped, and gets the state alone (`_take_resync_request`).
The client already has the rest: everything since its last answer went out on
the same connection. The host sends nothing by itself when a client returns:
one reconnect, one request, one prompt. A new connection starts afresh, also
under the same peer id. A client asks after a reconnect, when its board has
loaded (an app restart asks twice), and at most every 2 s when a state does
not apply.

**The log after a reconnect** (hunterdurbin/godzilla-sim-issue-tracker#448).
The host keeps the match's log as it was broadcast (`_sent_log`, hidden cards'
ids blanked, so the same for every seat) until the rematch. A delta carries the
new entries, a full state the whole log; `ln` in the envelope is the first
one's place in it. The client counts the entries it has (`_take_log`), across a
reconnect too, and takes only those after them: a returning client gets what it
missed, a new process everything, and one that missed nothing no entry twice.
Entries that come ahead of missing ones are left to the resync's answer. Missed
entries follow the client's own "Reconnected!" line. A screen's connection lines
are its own (`LogChat.append_local_entry`) and are never sent, and chat said
while a player was away is not sent again.

## The send port (`MatchCommands`)

Every game action (GLOSSARY) and engine-choice answer the board side sends
goes through `GameSession.commands: MatchCommands` (ADR 0009,
hunterdurbin/godzilla-sim-issue-tracker#177): `submit_action(action,
params)`, `resolve_confirmation(seat)`, `resolve_first_player(chosen)` and one
`resolve_<kind>(seat, …)` per PlayerInput prompt. Callers (GameBoard,
ActionOffers, FirstPlayerUI, EffectUIRouter) keep their UI
bookkeeping (`action_pending`, button disabling, "is this prompt mine")
and never ask who runs the engine.

Every answer names the seat answering (the ANSWER intent's seat), and
SignalPlayerInput takes an answer only from the seat its pending prompt of
that kind was asked of — a late answer from another seat (a bot's after its
delay, a stale overlay) is dropped with a warning, never matched by kind
alone (hunterdurbin/godzilla-sim-issue-tracker#336). The other answer paths
pass their seat the same way: BotPlayer its `bot_player_id`, the host's
`_rpc_<kind>_resolved` the sender's seat (a client sends none), the router's
reveal auto-dismiss the asked seat, the sims the turn player for a
confirmation. When the engine takes an answer it emits
`decision_settled(kind, seat)`; a host / solo board closes an ask
(BoardAsks) or gallery overlay (EffectUIRouter's `register_closer`) still
open for it a frame later, so nothing the engine moved past stays on screen.
A client board needs no such close: it has no engine, and the host takes
only the asked seat's answer from the seat's own peer, so nothing else can
settle a prompt shown there.

| Adapter | Installed | Sends to |
|---|---|---|
| `LocalMatchCommands` | GameSession's default; GameBoard re-installs it on a host / solo board with its FirstPlayerUI as the first-player sink | `session.turn_manager.submit_action`, `session.player_input.resolve_*` (read per call; an answer with no live PlayerInput is dropped) |
| `RemoteMatchCommands` | GameBoard `_ready` on a client | `MultiplayerSync.send_to_host(_rpc_X, args)`: `_rpc_submit_action` / `_rpc_<kind>_resolved`, wire format as the host decodes it (a dismissed reveal sends nothing) |

`resolve_opponent_choice(seat)` (All Together's `choose_opponent`,
OpponentChoiceAsk; hunterdurbin/godzilla-sim-issue-tracker#232) has no
remote adapter yet: the table is host / solo only
(hunterdurbin/godzilla-sim-issue-tracker#211 row 5), so
`RemoteMatchCommands` keeps the base no-op and no RPC carries it.

On the board, nothing calls the port but `BoardInputRouter`
(`scenes/board/modules/board_input_router.gd`, ADR 0009,
hunterdurbin/godzilla-sim-issue-tracker#178): input handlers build a
`BoardIntent` (`PLAY`, `END_MAIN`, `ANSWER` with the `resolve_<kind>` name
as `prompt`, `CONFIRM_ADVANCE`, `CHOOSE_FIRST_PLAYER`, `CONCEDE`) and
`submit` it; the router's executor resolves hand indices from the card ids,
runs the board's `before_action_sent` bookkeeping for a game action and
calls the port. The steps toward one — an action button (`BEGIN_ACTION`),
a hand pick or a drag pickup (`PICK_HAND_CARD`; the drag's drop on a target
is its `PLAY`, hunterdurbin/godzilla-sim-issue-tracker#181), a prompt's zone /
strategy pick
(`PICK_ZONE`, `PICK_STRATEGY`; also the strategy zone a strategy card is
played into, sent as the action's `strategy_index` and validated by the host,
rule 10.5.2.1.3, hunterdurbin/godzilla-sim-issue-tracker#189), a multi-pick
toggle (`TOGGLE_PICK`),
`CANCEL`, `BEGIN_END_MAIN` — are staging intents through the same policy,
run by the board's open ask (BoardAsks: the play stages and engine prompts,
hunterdurbin/godzilla-sim-issue-tracker#179,
hunterdurbin/godzilla-sim-issue-tracker#260; a drag pickup by
ActionOffers).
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
for that reveal auto-dismiss). Adapters are unit-tested in
`tests/unit/session/test_match_commands.gd`.

### Sending an RPC

Outside MultiplayerSync every match RPC goes out through one of its helpers,
each of which logs the send to RpcLogger and can be overridden by a test that
records the wire:

| Helper | To |
|---|---|
| `send_to_host(rpc, args)` | the host (a client's actions, answers, concede, resync, claim win) |
| `send_to_seat(seat, rpc, args)` | the client(s) seated there; nobody while the seat is disconnected |
| `send_to_peers(rpc, args)` | every connected peer (chat, rematch, effect highlights and stack) |
| `send_to_peer(peer_id, rpc, args)` | that one peer (a re-send to a returning client, a reveal per player) |

The game end goes through `send_game_ended` (recorded for a resync after
game over, whose re-send to the one returning peer is `send_to_peer`) and the
replays through `hold_replay` and `hand_over_replays`.
`scripts/tools/check_direct_rpc_sends.py` fails on a direct
`_sync._rpc_X.rpc(...)` / `.rpc_id(...)` under `scripts/` and `scenes/`
outside `multiplayer_sync.gd`.

## Conventions

- Signals on the bus/forwarding shims carry
  `@warning_ignore("unused_signal")`.
- Scene contract (validated by `scripts/tools/check_designer_contract.gd`):
  a board scene's root is named `GameBoard` with a `GameSession` child
  containing `MultiplayerSync` (+ `EffectUIRouter` recommended).
