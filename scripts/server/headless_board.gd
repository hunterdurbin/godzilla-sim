class_name HeadlessBoard
extends Node

## Server-side stand-in for game_board.gd. Sits on the room's node named
## "GameBoard" (the name is part of the cross-scene RPC contract) and runs the
## host game-flow logic ported from game_board.gd — with every UI concern
## removed. Both human players run the regular client code path; this board
## only ever executes the host path, so MultiplayerSync gets its HostPort and
## keeps the no-op ClientBoard (hunterdurbin/godzilla-sim-issue-tracker#44).
##
## TODO(M2): sound-event buffering (BoardSfx parity), stats upload, replay
## send, rematch flow.

## Set by GameRoom right after instantiation.
var room: Node

# The one `_board` field MultiplayerSync and EffectUIRouter read.
var local_player_id: int = -1 # No local player — every prompt routes remote

var _session: GameSession
var _sync: MultiplayerSync
var _first_player_result: int = -1
var _first_player_chooser_id: int = -1


## What the server receives from its clients, with the sender's seat
## (MultiplayerSync drops seatless senders).
class HostPort extends HostBoard:
	var _board: HeadlessBoard

	func _init(board: HeadlessBoard) -> void:
		_board = board

	func first_player_chosen(sender_player_id: int, chosen_id: int) -> void:
		_board._first_player_chosen(sender_player_id, chosen_id)

	func concede(sender_player_id: int) -> void:
		_board._concede(sender_player_id)

	func can_claim_win(sender_player_id: int) -> bool:
		return _board.room != null and _board.room.can_claim_win(sender_player_id)

	func rematch_requested(sender_player_id: int) -> void:
		_board._mark_rematch_want(sender_player_id)

	func rematch_with_deck(sender_player_id: int, payload: Dictionary) -> void:
		_board._rematch_with_deck(sender_player_id, payload)

	func rematch_declined(_sender_player_id: int) -> void:
		_board._reset_rematch_wants()

	func resume_action_prompt(valid_actions: Array) -> void:
		_board._on_awaiting_action(valid_actions)


const BOARD_SFX := preload("res://scenes/board/modules/board_sfx.gd")


func _ready() -> void:
	_session = get_node("GameSession")
	_sync = get_node("GameSession/MultiplayerSync")
	_sync.host_board = HostPort.new(self)
	# Sound concern: SfxManager is inert headless, but BoardSfx queues each
	# sound on MultiplayerSync so clients hear opponent actions.
	var board_sfx: Node = BOARD_SFX.new()
	board_sfx.name = "BoardSfx"
	add_child(board_sfx)


## Build the authoritative session and run the match. Called by GameRoom once
## both seats are filled and decks are in.
func start_match(config: SessionConfig) -> void:
	# Router hooks (the presentation scene sets these in production): flush
	# buffered state before each prompt RPC so the client answers against
	# fresh state, and record router prompts for resync replay.
	var router: EffectUIRouter = get_node("GameSession/EffectUIRouter")
	router.on_pre_remote_dispatch = func() -> void:
		_sync.broadcast_state()
		_sync.flush_broadcast()
	router.on_pending_interaction = func(method: String, args: Array, player_id: int) -> void:
		_sync._pending_interaction = {"method": method, "args": args, "player": player_id}

	# Every seat is played on a client; the server watches from none.
	_session.bind_server_table(config.seat_count)
	var tm := _session.start_host_session(CardData, -1, {}, config)

	tm.phase_started.connect(_on_phase_started)
	tm.phase_ended.connect(_on_phase_ended)
	tm.sub_phase_changed.connect(_on_sub_phase_changed)
	tm.awaiting_player_action.connect(_on_awaiting_action)
	tm.turn_started.connect(_on_turn_started)
	tm.player_input.confirmation_requested.connect(_on_confirmation_requested)
	tm.game_ended.connect(_on_game_ended)
	# Both log sources, as the board's LogChat binds them: the turn flow's
	# and the engine's (plays, effects, rule actions, counters).
	tm.log_message.connect(_on_log_message)
	tm.effect_handler.log_message.connect(_on_log_message)
	# Card flights ride the broadcast, blanked per seat (ADR 0012).
	tm.events.card_flight.connect(_sync.queue_flight)

	for player in tm.game_state.players:
		player.hand_changed.connect(_on_state_changed)
		player.zones_changed.connect(_on_state_changed)
		player.rage_changed.connect(_on_state_changed.unbind(1))
		player.monster_changed.connect(_on_state_changed)
		player.discard_changed.connect(_on_state_changed)
		player.deck_changed.connect(_on_state_changed)
		player.strategy_zones_changed.connect(_on_state_changed)

	_start_stall_watchdog()
	await _start_first_player_flow()


## Diagnostics: if the engine goes quiet for a long stretch mid-match, log
## its await-state flags so a stuck await is identifiable from server logs.
var _last_activity_ms: int = 0

var _stall_watchdog_started := false

func _start_stall_watchdog() -> void:
	_last_activity_ms = Time.get_ticks_msec()
	if _stall_watchdog_started:
		return # rematch re-enters start_match; one timer is enough
	_stall_watchdog_started = true
	var timer := Timer.new()
	timer.wait_time = 30.0
	timer.timeout.connect(_check_stall)
	add_child(timer)
	timer.start()


func _check_stall() -> void:
	var tm: TurnManager = _session.turn_manager
	if tm == null or tm.is_game_over:
		return
	var quiet_s := (Time.get_ticks_msec() - _last_activity_ms) / 1000.0
	if quiet_s < 60.0:
		return
	var pin: SignalPlayerInput = tm.player_input
	print("[HeadlessBoard %s] Quiet %.0fs: phase=%d flow=%s awaiting_decisions=%s pending=%s" % [
		room.code if room else "?", quiet_s,
		int(tm.game_state.current_phase),
		TurnManager.FlowState.keys()[tm.flow_state], str(pin.pending_kinds()),
		str(_sync._pending_interaction).left(160)])


## Coin flip + remote first-player choice (ported from game_board's
## multiplayer branch — the server is never the chooser).
func _start_first_player_flow() -> void:
	var chooser_id := randi() % 2
	_on_log_message(GameLog.coin_flip_won(chooser_id))
	_first_player_result = -1

	_sync.broadcast_state()
	_sync.flush_broadcast()
	var chooser_peer: int = room.peer_for_player(chooser_id)
	var other_peer: int = room.peer_for_player(1 - chooser_id)
	_first_player_chooser_id = chooser_id
	if other_peer > 0:
		_sync._rpc_first_player_waiting.rpc_id(other_peer)
	if chooser_peer > 0:
		_sync._rpc_first_player_choice_requested.rpc_id(chooser_peer)

	while _first_player_result < 0:
		await get_tree().process_frame

	_sync._rpc_cleanup_first_player.rpc()
	_session.first_player_id = _first_player_result
	_on_log_message(GameLog.first_player_chose(_first_player_result, true))
	_session.turn_manager.start_game(_first_player_result)


# --- TurnManager signal handlers (host flow, broadcast-only) ---

func _on_phase_started(_phase: CardEnums.GamePhase) -> void:
	_sync.broadcast_state()


func _on_phase_ended(_phase: CardEnums.GamePhase) -> void:
	_sync.broadcast_state()


func _on_sub_phase_changed(_sub_index: int) -> void:
	_sync.broadcast_state()


func _on_turn_started(player_id: int) -> void:
	_session.match_clock.turn_started(player_id, Time.get_ticks_msec())


func _on_state_changed() -> void:
	_last_activity_ms = Time.get_ticks_msec()
	_sync.broadcast_state()


func _on_log_message(token: Dictionary) -> void:
	_sync.queue_log_token(token)


## Action context must arrive at the active player after fresh state.
## Also the replay target for resync_client() when no prompt is pending.
func _on_awaiting_action(valid_actions: Array) -> void:
	_sync.broadcast_state()
	_sync.flush_broadcast()
	var active_id: int = _session.turn_manager.game_state.current_player_id
	var playable := _sync.compute_playable_data()
	var actions_json := JSON.stringify(valid_actions)
	var playable_json := JSON.stringify(playable)
	_sync._pending_interaction = {"method": "action_context", "args": [actions_json, playable_json], "player": active_id}
	var peer: int = room.peer_for_player(active_id)
	print("[HeadlessBoard %s] action context -> player %d (peer %d)" % [room.code, active_id, peer])
	if peer > 0:
		RpcLogger.log_send("receive_action_context", actions_json.length() + playable_json.length())
		_sync._rpc_receive_action_context.rpc_id(peer, actions_json, playable_json)


func _on_confirmation_requested(prompt: String, setting: String) -> void:
	_sync.flush_broadcast()
	var current_pid: int = _session.turn_manager.game_state.current_player_id
	_sync._pending_interaction = {"method": "confirmation", "args": [prompt, setting], "player": current_pid}
	var peer: int = room.peer_for_player(current_pid)
	if peer > 0:
		RpcLogger.log_send("confirmation_requested", prompt.length() + setting.length())
		_sync._rpc_confirmation_requested.rpc_id(peer, prompt, setting)


func _on_game_ended(winner_id: int, reason_key: String) -> void:
	_sync._pending_interaction = {}
	_sync.broadcast_state()
	_sync.flush_broadcast()
	_sync._rpc_receive_game_ended.rpc(winner_id, reason_key)
	_upload_stats(winner_id, reason_key)
	if room and room.has_method("on_match_ended"):
		room.on_match_ended(winner_id, reason_key)


## Server-side stats report (the clients' upload paths are relay-only).
## Per-room context goes in via overrides — the singletons the uploader
## falls back to are per-process and would bleed across rooms.
func _upload_stats(winner_id: int, reason_key: String) -> void:
	if room == null or not room.stats_enabled:
		return
	var now := Time.get_ticks_msec()
	var clock: MatchClock = _session.match_clock
	clock.close_turn(_session.turn_manager.game_state.current_player_id, now)
	var cfg: SessionConfig = _session.turn_manager.session_config
	var deck_names: Array = []
	var decklists: Array = []
	for i in range(2):
		deck_names.append(str(cfg.deck_names[i]) if cfg else "")
		var dl = cfg.decklists[i] if cfg else null
		if dl != null:
			decklists.append({
				"monster": StatsUploader._entries_from_monster_deck(dl.get("monster_deck", [])),
				"main": dl.get("main_entries", []),
			})
		else:
			decklists.append({"monster": [], "main": []})
	StatsUploader.upload_game_result(
		_session.turn_manager.game_state,
		winner_id,
		reason_key,
		_session.first_player_id,
		clock.elapsed_ms,
		clock.total_ms(now),
		reason_key == "STR_LOG_REASON_OPPONENT_DISCONNECTED",
		{
			"format": room.format,
			"is_public": room.is_public,
			"reporter": "server",
			"deck_names": deck_names,
			"decklists": decklists,
		},
	)


# --- Host-received events (HostPort) ---

## The chooser's client answered the first-player prompt.
func _first_player_chosen(sender_player_id: int, chosen_id: int) -> void:
	if sender_player_id != _first_player_chooser_id:
		push_warning("[HeadlessBoard] Rejected first-player choice: sender is not the chooser")
		return
	if chosen_id == 0 or chosen_id == 1:
		_first_player_result = chosen_id
		_first_player_chooser_id = -1


## A client conceded mid-game.
func _concede(loser_id: int) -> void:
	if _session.turn_manager == null or _session.turn_manager.is_game_over:
		return
	_session.turn_manager.concede(loser_id)


# --- Rematch (server-mediated) ---
# Clients broadcast their rematch request (the opposing client shows it as a
# peer signal); the server tracks both seats and restarts the match when both
# have asked. A decline resets the negotiation.

var _rematch_wants: Array[bool] = [false, false]


func _rematch_with_deck(pid: int, payload: Dictionary) -> void:
	# Mid-match a deck change would stick for the next rematch even if the
	# player never asked for one at game end: ignore it, as _mark_rematch_want does.
	if not _rematch_open(pid):
		push_warning("[HeadlessBoard] Ignored rematch deck from player %d: the match is not over" % pid)
		return
	var monster_entries: Array = payload.get("monster", [])
	var main_entries: Array = payload.get("main", [])
	var errors := FormatValidator.validate(room.format, monster_entries, main_entries)
	if not errors.is_empty():
		push_warning("[HeadlessBoard] Rejected rematch deck from player %d: %s" % [pid, str(errors)])
		return
	room.update_seat_deck(pid, str(payload.get("deck_name", "")), monster_entries, main_entries)
	_mark_rematch_want(pid)


## A decline resets the negotiation.
func _reset_rematch_wants() -> void:
	_rematch_wants = [false, false]


## A seated player may ask for a rematch (and change deck for it) only once
## the match is over.
func _rematch_open(pid: int) -> bool:
	return pid >= 0 and pid <= 1 and _session.turn_manager != null and _session.turn_manager.is_game_over


func _mark_rematch_want(pid: int) -> void:
	if not _rematch_open(pid):
		return
	_rematch_wants[pid] = true
	if _rematch_wants[0] and _rematch_wants[1]:
		_execute_server_rematch()


func _execute_server_rematch() -> void:
	print("[HeadlessBoard %s] Rematch: rebuilding session" % room.code)
	_rematch_wants = [false, false]
	_sync.clear_broadcast_buffers()
	_session.reset_match_facts()
	_first_player_result = -1
	_sync.reset_for_rematch()
	room.match_over = false
	# Clients reset their boards first (ordered RPC stream guarantees this
	# lands before the new match's first-player prompts).
	_sync._rpc_execute_rematch.rpc()
	start_match(room.build_session_config())

