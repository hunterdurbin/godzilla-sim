class_name MatchHost
extends RefCounted

## The host's match flow (GLOSSARY: MatchHost; ADR 0014,
## hunterdurbin/godzilla-sim-issue-tracker#275): build the match, bind its
## TurnManager, flip for the first player, broadcast and announce each change,
## route every seat-addressed event to the seat's screen, run the rematch
## negotiation and restart the match. Owned by GameSession, which creates it
## only on a host (`GameSession.host_match`) and tears it down with the
## TurnManager (`discard_match`); a client has none.
##
## Seat-addressed events (the action context, the step confirmation, a
## cancelled play, the first-player choice) are routed by
## `TableView.kind(seat)`: REMOTE sends the RPC through MultiplayerSync
## (`send_to_seat`), LOCAL calls the board's LocalSeats adapter, BOT and
## SCRIPTED go to nobody (BotPlayer / the lesson's input answer the engine
## directly).
##
## Driven by signals: the engine's, and the first-player answer arriving
## through first_player_chosen (no per-frame poll). The board keeps its
## local-seat UI and its own wiring (the dedicated server's stall watchdog,
## stats, log, flight and game-end wiring; GameBoard's board modules).
##
## Today the dedicated server's HeadlessBoard is its one adapter. GameBoard's
## host start, its local-seat adapter and the local starts (a bot game's
## chooser, solo, All Together's drawn first player, a loaded save) come in
## the issue's PR 2; the board's own rematch through restart() in PR 3.

## The match changed: a phase began or ended, a sub-phase changed, or a
## player's hand, zones, rage, monster, discard, deck or strategy zones did.
## The state broadcast for it is already queued; boards redraw here.
signal match_changed
## A system log entry of the flow (the coin flip, the first-player choice);
## the board hands it to its log sink, as it does the engine's.
signal log_message(token: Dictionary)
## The first player is decided; the first turn starts right after.
signal first_player_decided(seat: int)
## A player's rematch deck passed the format check: the board stores it for
## the next match's SessionConfig before the rematch is agreed.
signal rematch_deck_changed(seat: int, deck_name: String, monster_entries: Array, main_entries: Array)
## Every player has asked for a rematch: the board builds the next match's
## config and calls restart().
signal rematch_agreed
## Resumes the first-player wait: the chosen seat, or -1 when the match was
## discarded mid-wait.
signal _first_player_answered(seat: int)

var _session: GameSession
var _sync: MultiplayerSync
var _local_seats: LocalSeats
## The board's answer to "may this seat claim the win now" (the dedicated
## server: its opponent's reconnect grace ran out), asked only while the
## match is live. Signature: (seat: int) -> bool.
var _claim_win_check: Callable
## The running match's config (its format checks a rematch deck).
var _config: SessionConfig
## Bumped by teardown: a first-player wait from a discarded match ends there.
var _match_serial: int = 0
## The seat the coin flip chose, while its answer is awaited; -1 otherwise.
var _chooser: int = -1
## The seats that asked for a rematch since the match ended.
var _rematch_wants: Dictionary[int, bool] = {}


func _init(session: GameSession, sync: MultiplayerSync, local_seats: LocalSeats, claim_win_check: Callable) -> void:
	_session = session
	_sync = sync
	_local_seats = local_seats
	_claim_win_check = claim_win_check


# --- Start ---

## Build the match from `config` (seen from the table's viewer), bind its
## TurnManager and flip for the first player. Returns once the first-player
## choice is offered; the first turn starts when the chooser answers.
func start(config: SessionConfig) -> void:
	_config = config
	var tm := _session.start_host_session(CardData, _session.table.viewer(), {}, config)
	_bind(tm)
	_flip_for_first_player()


func _bind(tm: TurnManager) -> void:
	tm.phase_started.connect(_on_match_changed.unbind(1))
	tm.phase_ended.connect(_on_match_changed.unbind(1))
	tm.sub_phase_changed.connect(_on_match_changed.unbind(1))
	tm.awaiting_player_action.connect(_route_action_context)
	tm.turn_started.connect(_on_turn_started)
	tm.events.play_cancelled.connect(_route_play_cancelled)
	if tm.player_input is SignalPlayerInput:
		(tm.player_input as SignalPlayerInput).confirmation_requested.connect(_route_confirmation)
	for player in tm.game_state.players:
		player.hand_changed.connect(_on_match_changed)
		player.zones_changed.connect(_on_match_changed)
		player.rage_changed.connect(_on_match_changed.unbind(1))
		player.monster_changed.connect(_on_match_changed)
		player.discard_changed.connect(_on_match_changed)
		player.deck_changed.connect(_on_match_changed)
		player.strategy_zones_changed.connect(_on_match_changed)


## Head-to-head's coin flip: the winner chooses who goes first, the other
## seat waits. Every seat's screen is told, then the flow waits for the
## chooser's answer (first_player_chosen).
func _flip_for_first_player() -> void:
	var serial := _match_serial
	var chooser := randi() % 2
	log_message.emit(GameLog.coin_flip_won(chooser))
	_chooser = chooser
	# Fresh state before the prompt: the clients answer against it.
	_sync.broadcast_state()
	_sync.flush_broadcast()
	for seat in range(_session.table.seat_count()):
		var prompt: Callable = _sync._rpc_first_player_choice_requested if seat == chooser else _sync._rpc_first_player_waiting
		_route(seat,
			func() -> void: _sync.send_to_seat(seat, prompt),
			func() -> void: _local_seats.offer_first_player_choice(seat, chooser))

	var first: int = await _first_player_answered
	if serial != _match_serial or first < 0:
		return # the match was discarded while the chooser thought
	_sync.send_to_peers(_sync._rpc_cleanup_first_player)
	_session.first_player_id = first
	log_message.emit(GameLog.first_player_chose(first, true))
	first_player_decided.emit(first)
	_session.turn_manager.start_game(first)


## The chooser's answer (HostBoard port: a client's; the board's own seat in
## PR 2). Taken only from the seat the flip chose, only while it is awaited,
## and only for seat 0 or 1.
func first_player_chosen(sender_seat: int, chosen_seat: int) -> void:
	if _chooser < 0:
		return
	if sender_seat != _chooser:
		push_warning("[MatchHost] Rejected first-player choice: seat %d is not the chooser" % sender_seat)
		return
	if chosen_seat != 0 and chosen_seat != 1:
		return
	_chooser = -1
	_first_player_answered.emit(chosen_seat)


# --- Changes ---

func _on_match_changed() -> void:
	_sync.broadcast_state()
	match_changed.emit()


func _on_turn_started(seat: int) -> void:
	_session.match_clock.turn_started(seat, Time.get_ticks_msec())


# --- Seat routing ---

## Route one seat-addressed event by the seat's kind: REMOTE runs `remote`
## (its RPC through MultiplayerSync, with any pre-work), LOCAL runs `local`
## (the board's LocalSeats adapter), BOT and SCRIPTED nothing (what drives
## the seat answers the engine itself).
func _route(seat: int, remote: Callable, local: Callable) -> void:
	match _session.table.kind(seat):
		TableView.SeatKind.REMOTE:
			remote.call()
		TableView.SeatKind.LOCAL:
			local.call()


## The engine awaits the turn seat's game action. A remote seat gets fresh
## state first, then its action context (also the replay target for a resync,
## MultiplayerSync.resync_client).
func _route_action_context(valid_actions: Array) -> void:
	if not _is_live():
		return
	var seat := _session.current_seat()
	var remote := func() -> void:
		_sync.broadcast_state()
		_sync.flush_broadcast()
		var actions_json := JSON.stringify(valid_actions)
		var playable_json := JSON.stringify(_sync.compute_playable_data())
		_sync.record_pending_interaction("action_context", [actions_json, playable_json], seat)
		_sync.send_to_seat(seat, _sync._rpc_receive_action_context, [actions_json, playable_json])
	_route(seat, remote, func() -> void: _local_seats.prompt_action(seat, valid_actions))


func _route_confirmation(prompt: String, setting: String) -> void:
	if not _is_live():
		return
	var seat := _session.current_seat()
	var remote := func() -> void:
		_sync.flush_broadcast()
		_sync.record_pending_interaction("confirmation", [prompt, setting], seat)
		_sync.send_to_seat(seat, _sync._rpc_confirmation_requested, [prompt, setting])
	_route(seat, remote, func() -> void: _local_seats.request_confirmation(seat, prompt, setting))


## The acting player's dragged card lives on their screen; the board state
## itself arrives with the next broadcast.
func _route_play_cancelled(seat: int) -> void:
	_route(seat,
		func() -> void: _sync.send_to_seat(seat, _sync._rpc_play_cancelled, [seat]),
		func() -> void: _local_seats.restore_cancelled_play(seat))


## A resync with no prompt pending (HostBoard port): re-offer the turn's
## actions.
func resume_action_prompt(valid_actions: Array) -> void:
	_route_action_context(valid_actions)


# --- Concede and claim-win ---

## `seat` concedes; nothing once the match is over.
func concede(seat: int) -> void:
	if not _is_live():
		return
	_session.turn_manager.concede(seat)


## Whether `seat` may claim the win now: the match is live and the board's
## claim-win check (its constructor argument) allows it.
func can_claim_win(seat: int) -> bool:
	return _is_live() and _claim_win_check.call(seat)


# --- Rematch ---
# Every player asks once the match is over (GLOSSARY: Rematch); a decline
# resets the negotiation. A player is a seat played on a screen (LOCAL or
# REMOTE); BOT and SCRIPTED seats never ask.

func rematch_requested(seat: int) -> void:
	if not _rematch_open(seat):
		return
	_rematch_wants[seat] = true
	for s in range(_session.table.seat_count()):
		if _is_player_seat(s) and not _rematch_wants.get(s, false):
			return
	_rematch_wants.clear()
	rematch_agreed.emit()


## A rematch request with a changed deck ({deck_name, monster, main}): checked
## against the match's format, handed to the board, then counted as a request.
## Mid-match a deck change would stick for the next rematch even if the
## player never asked for one: it is ignored.
func rematch_with_deck(seat: int, payload: Dictionary) -> void:
	if not _rematch_open(seat):
		push_warning("[MatchHost] Ignored rematch deck from seat %d: the match is not over" % seat)
		return
	var monster_entries: Array = payload.get("monster", [])
	var main_entries: Array = payload.get("main", [])
	var errors := FormatValidator.validate(_config.format if _config else "", monster_entries, main_entries)
	if not errors.is_empty():
		push_warning("[MatchHost] Rejected rematch deck from seat %d: %s" % [seat, str(errors)])
		return
	rematch_deck_changed.emit(seat, str(payload.get("deck_name", "")), monster_entries, main_entries)
	rematch_requested(seat)


func rematch_declined(_seat: int) -> void:
	_rematch_wants.clear()


## Start the next match from `config` over the finished one: the clients
## reset their boards first (the ordered RPC stream lands it before the new
## match's first-player prompts). The dedicated server's rematch; GameBoard's
## comes in the issue's PR 3.
func restart(config: SessionConfig) -> void:
	_rematch_wants.clear()
	_sync.clear_broadcast_buffers()
	_session.reset_match_facts()
	_sync.reset_for_rematch()
	_sync.send_to_peers(_sync._rpc_execute_rematch)
	start(config)


func _rematch_open(seat: int) -> bool:
	return _is_player_seat(seat) and _session.turn_manager != null and _session.turn_manager.is_game_over


func _is_player_seat(seat: int) -> bool:
	if seat < 0 or seat >= _session.table.seat_count():
		return false
	var seat_kind := _session.table.kind(seat)
	return seat_kind == TableView.SeatKind.REMOTE or seat_kind == TableView.SeatKind.LOCAL


# --- Teardown ---

## Let go of the current match (GameSession.discard_match, before its
## TurnManager is torn down): a first-player wait ends without starting it,
## and the rematch negotiation is forgotten. The MatchHost stays for the next
## start.
func teardown() -> void:
	_match_serial += 1
	_rematch_wants.clear()
	if _chooser >= 0:
		_chooser = -1
		_first_player_answered.emit(-1)


func _is_live() -> bool:
	return _session.turn_manager != null and not _session.turn_manager.is_game_over
