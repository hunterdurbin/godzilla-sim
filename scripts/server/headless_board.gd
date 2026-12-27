class_name HeadlessBoard
extends Node

## Server-side stand-in for game_board.gd. Sits on the room's node named
## "GameBoard" (the name is part of the cross-scene RPC contract). The host's
## match flow is MatchHost's (ADR 0014,
## hunterdurbin/godzilla-sim-issue-tracker#275): this board is its first
## adapter, and seats nobody, so it keeps the no-op LocalSeats. Both human
## players run the regular client code path; this board only ever executes
## the host path, so MultiplayerSync gets its HostPort and keeps the no-op
## ClientBoard (hunterdurbin/godzilla-sim-issue-tracker#44). What stays here
## is the server's own: the stall watchdog, the stats upload, and the log,
## flight and game-end wiring.
##
## TODO(M2): sound-event buffering (BoardSfx parity), stats upload, replay
## send.

## Set by GameRoom right after instantiation.
var room: Node

var _session: GameSession
var _sync: MultiplayerSync
var _match_host: MatchHost


## What the server receives from its clients, with the sender's seat
## (MultiplayerSync drops seatless senders). The match flow's calls go to
## MatchHost.
class HostPort extends HostBoard:
	var _host: MatchHost

	func _init(host: MatchHost) -> void:
		_host = host

	func first_player_chosen(sender_player_id: int, chosen_id: int) -> void:
		_host.first_player_chosen(sender_player_id, chosen_id)

	func concede(sender_player_id: int) -> void:
		_host.concede(sender_player_id)

	func can_claim_win(sender_player_id: int) -> bool:
		return _host.can_claim_win(sender_player_id)

	func rematch_requested(sender_player_id: int) -> void:
		_host.rematch_requested(sender_player_id)

	func rematch_with_deck(sender_player_id: int, payload: Dictionary) -> void:
		_host.rematch_with_deck(sender_player_id, payload)

	func rematch_declined(sender_player_id: int) -> void:
		_host.rematch_declined(sender_player_id)

	func resume_action_prompt(valid_actions: Array) -> void:
		_host.resume_action_prompt(valid_actions)


const BOARD_SFX := preload("res://scenes/board/modules/board_sfx.gd")


func _ready() -> void:
	_session = get_node("GameSession")
	_sync = get_node("GameSession/MultiplayerSync")
	_match_host = _session.host_match(LocalSeats.new(), _room_allows_claim_win)
	_match_host.log_message.connect(_on_log_message)
	_match_host.match_changed.connect(_note_activity)
	_match_host.rematch_deck_changed.connect(_on_rematch_deck_changed)
	_match_host.rematch_agreed.connect(_on_rematch_agreed)
	_session.session_started.connect(_on_match_built)
	_sync.host_board = HostPort.new(_match_host)
	# Sound concern: BoardSfx queues each sound on MultiplayerSync so clients
	# hear opponent actions. It also plays it here, through SfxManager: the
	# headless Dummy audio driver still mixes, so the server quits through
	# AppQuit like the app.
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
	router.on_pending_interaction = _sync.record_pending_interaction

	# Every seat is played on a client; the server watches from none.
	_session.bind_server_table(config.seat_count)
	_start_stall_watchdog()
	_match_host.start(config)


## Each match's own wiring, once its TurnManager is built (the first match
## and every rematch; before MatchHost flips for the first player).
func _on_match_built() -> void:
	var tm: TurnManager = _session.turn_manager
	tm.game_ended.connect(_on_game_ended)
	# Both log sources, as the board's LogChat binds them: the turn flow's
	# and the engine's (plays, effects, rule actions, counters).
	tm.log_message.connect(_on_log_message)
	tm.effect_handler.log_message.connect(_on_log_message)
	# Card flights ride the broadcast, blanked per seat (ADR 0012).
	tm.events.card_flight.connect(_sync.queue_flight)


func _room_allows_claim_win(seat: int) -> bool:
	return room != null and room.can_claim_win(seat)


## Diagnostics: if the engine goes quiet for a long stretch mid-match, log
## its await-state flags so a stuck await is identifiable from server logs.
var _last_activity_ms: int = 0

var _stall_watchdog_started := false

func _start_stall_watchdog() -> void:
	_note_activity()
	if _stall_watchdog_started:
		return # one timer for every match of the room
	_stall_watchdog_started = true
	var timer := Timer.new()
	timer.wait_time = 30.0
	timer.timeout.connect(_check_stall)
	add_child(timer)
	timer.start()


func _note_activity() -> void:
	_last_activity_ms = Time.get_ticks_msec()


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


# --- Match wiring ---

func _on_log_message(token: Dictionary) -> void:
	_sync.queue_log_token(token)


func _on_game_ended(winner_id: int, reason_key: String) -> void:
	_sync.clear_pending_interaction()
	_sync.broadcast_state()
	_sync.flush_broadcast()
	_sync.send_game_ended(winner_id, reason_key)
	_upload_stats(winner_id, reason_key)
	if room and room.has_method("on_match_ended"):
		room.on_match_ended(winner_id, reason_key)


## Server-side stats report (GameBoard's own, EndGameController.upload_stats,
## is a relay host's only).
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
		reason_key == TurnManager.REASON_OPPONENT_DISCONNECTED,
		{
			"format": room.format,
			"is_public": room.is_public,
			"reporter": "server",
			"deck_names": deck_names,
			"decklists": decklists,
		},
	)


# --- Rematch (server-mediated) ---
# Clients broadcast their rematch request (the opposing client shows it as a
# peer signal; a changed deck itself comes here alone); MatchHost tracks
# every seat's and announces when all have asked. A changed deck lives on the
# room's seat, which builds the config.

func _on_rematch_deck_changed(seat: int, deck_name: String, monster_entries: Array, main_entries: Array) -> void:
	room.update_seat_deck(seat, deck_name, monster_entries, main_entries)


func _on_rematch_agreed() -> void:
	print("[HeadlessBoard %s] Rematch: rebuilding session" % room.code)
	room.match_over = false
	_note_activity()
	_match_host.restart(room.build_session_config())
