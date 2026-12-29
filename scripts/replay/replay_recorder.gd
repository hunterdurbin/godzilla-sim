class_name ReplayRecorder
extends RefCounted

## Records state snapshots during gameplay for replay viewing.
## Captures a snapshot on every board state change (debounced per-frame)
## so the viewer can step through each interaction.
## Boundary snapshots are captured synchronously when a sub-phase starts,
## before any effects modify state. Only boundary snapshots allow "Play From Here".
##
## Runs on the host side only. In multiplayer, the host sends the client its
## copy (export_compressed) once there is no rematch, so both players get a
## full one.
##
## It takes log tokens before start(): MatchHost creates it before it builds
## the match (GameSession.open_replay_recorder), so the seed line it
## announces first lands in the first snapshot with the engine's
## (hunterdurbin/godzilla-sim-issue-tracker#344). At an All Together table it
## records every seat, the table and the counter opponent (ReplayData's
## class comment).
##
## Each snapshot holds every seat's real totals (counter power, threat level;
## hunterdurbin/godzilla-sim-issue-tracker#359), summed from the Total
## breakdowns the live board shows. Reading them changes nothing in the match
## (EffectQueries is side-effect free). A total that changes while no player's
## area does (a "for the rest of the turn" counter power increase, or its end)
## gets a snapshot too, unless another one that frame shows it
## (TOTAL_CHANGE_TOKENS).

## The log entries after which a total may have changed with no area signal:
## a rule 5.19.1 double (ValueChange) or a lasting modifier (LastingModifier)
## applied, and the turn's end, where lasting modifiers end (7.5.6).
const TOTAL_CHANGE_TOKENS: Array[String] = ["counter_power_increased", "turn_end"]

## The match's engine, which the totals are read from. The owner sets it with
## start() (GameSession.setup_replay_recorder). Without one, or once the match
## is torn down (a snapshot still due that frame), a snapshot has no totals.
var effect_handler: EffectHandler = null

var _replay: ReplayData
var _game_state: GameState
var _pending_logs: Array = []
var _pending_flights: Array = []
var _snapshot_pending: bool = false  # Debounce flag — at most one snapshot per frame
var _total_change_due: bool = false  # A total may have changed since the last snapshot
var _scene_tree: SceneTree  # Needed for deferred frame callback


## Start recording `game_state`'s match. `deck_names` holds one per seat;
## at an All Together table `config` (the match's SessionConfig) gives the
## format and each seat's bot difficulty, and `bot_difficulty` is unused;
## `human_seat` (the screen's seat, TableView.viewer()) is recorded there as
## the seat the human played (-1: none).
func start(game_state: GameState, seed_val: int, mode: String, bot_difficulty: String, deck_names: Array[String], scene_tree: SceneTree, config: SessionConfig = null, human_seat: int = -1) -> void:
	_game_state = game_state
	_scene_tree = scene_tree
	_replay = ReplayData.new()
	_replay.game_version = ProjectSettings.get_setting("application/config/version", "")
	_replay.timestamp = Time.get_datetime_string_from_system(false, true).replace("T", " ")
	_replay.timestamp_unix = Time.get_unix_time_from_system()
	_replay.game_seed = seed_val
	_replay.mode = mode
	_replay.bot_difficulty = bot_difficulty
	_replay.deck_names = deck_names
	_replay.player_names = game_state.player_names.duplicate()
	if game_state.is_all_together():
		_replay.table = game_state.table
		_replay.seat_count = game_state.seat_count()
		_replay.bot_difficulty = ""
		_replay.format = config.format if config != null else ""
		var difficulties: Array[int] = []
		var saved: Array[int] = config.bot_difficulties if config != null else ([] as Array[int])
		for seat in range(game_state.seat_count()):
			difficulties.append(saved[seat] if seat < saved.size() else LocalTableSetup.NO_BOT)
		_replay.bot_difficulties = difficulties
		if human_seat >= 0 and human_seat < game_state.seat_count():
			_replay.human_seat = human_seat


## Whether start() ran (a recorder opened early takes log tokens before).
func is_started() -> bool:
	return _replay != null


func on_state_changed() -> void:
	## Connected to each player's area signals
	## (GameSession.setup_replay_recorder). Debounces to one snapshot per
	## frame so a single game action that fires multiple signals (hand_changed +
	## deck_changed, etc.) produces only one snapshot.
	if _snapshot_pending or _replay == null:
		return
	_snapshot_pending = true
	_scene_tree.process_frame.connect(_capture_snapshot, CONNECT_ONE_SHOT)


func on_log_message(token: Dictionary) -> void:
	_pending_logs.append(token)
	if _replay != null and token.get("type", "") in TOTAL_CHANGE_TOKENS:
		_total_change_due = true
		if not _scene_tree.process_frame.is_connected(_capture_total_change):
			_scene_tree.process_frame.connect(_capture_total_change, CONNECT_ONE_SHOT)


## A card flight (GameEvents.card_flight, full ids: the replay keeps every
## card, like its log). Stored on the snapshot that shows where it landed,
## under "flights" (hunterdurbin/godzilla-sim-issue-tracker#239 row 14).
func on_card_flight(flight: Dictionary) -> void:
	_pending_flights.append(flight)


func on_phase_boundary(_sub_index: int) -> void:
	## Capture an immediate boundary snapshot when a sub-phase starts,
	## before any effects run. These are the only snapshots that allow
	## "Play From Here" since there are no pending effects in the queue.
	## Not one when a load comes back to the pause after a sub-phase's work
	## (GameState.sub_phase_done): Play From Here would run that work again.
	if _replay != null:
		_do_capture(not _game_state.sub_phase_done)


func _capture_snapshot() -> void:
	_snapshot_pending = false
	_do_capture(false)


## The snapshot of a total that changed with no area signal: none when a
## snapshot since the change shows it, one is due this frame, or the totals
## are the last snapshot's.
func _capture_total_change() -> void:
	if not _total_change_due or _snapshot_pending:
		return
	_total_change_due = false
	if effect_handler == null or effect_handler.queries == null or _replay.snapshots.is_empty():
		return
	if _totals() != _replay.snapshots[-1].get("totals", []):
		_do_capture(false)


func _do_capture(is_boundary: bool) -> void:
	if _replay == null:
		return # not started: no match to snapshot yet
	var snap := {
		"turn_number": _game_state.turn_number,
		"current_player_id": _game_state.current_player_id,
		"phase": int(_game_state.current_phase),
		"sub_phase": _game_state.current_sub_phase,
		"is_boundary": is_boundary,
		"players": _game_state.players.map(GameSerializer.serialize_player_state),
		"log_lines": Array(_pending_logs),
		"flights": Array(_pending_flights),
	}
	if _game_state.is_all_together():
		# The isolation of the other opponents is derived from it, never
		# stored (GameState.opponent_pool).
		snap["counter_opponent_id"] = _game_state.counter_opponent_id
	if effect_handler != null and effect_handler.queries != null:
		# The counter phase's first step comes before its "at the beginning"
		# abilities: the board has projected EBP02-029's doubling until now
		# and applies it next, so this step keeps the projection.
		if is_boundary and _game_state.current_phase == CardEnums.GamePhase.COUNTER \
				and _game_state.current_sub_phase == 0:
			snap["totals"] = effect_handler.queries.before_counter_phase_start(_totals)
		else:
			snap["totals"] = _totals()
	_total_change_due = false
	_pending_logs = [] as Array
	_pending_flights = [] as Array
	_replay.snapshots.append(snap)


## Every seat's [counter power, threat level] as its board's labels show them
## now (MatchView.shown_total of its Total breakdowns): plain ints, not the
## Shares, to keep the file small.
func _totals() -> Array:
	var shares := ModifierBreakdown.board_totals(effect_handler.queries, _game_state.players.size())
	var out: Array = []
	for seat in range(_game_state.players.size()):
		var player := _game_state.players[seat]
		out.append([MatchView.shown_total(shares["cp"][seat], player, false),
				MatchView.shown_total(shares["threat"][seat], player, true)])
	return out


## The finished replay; null for a recorder never started.
func finish(winner_id: int, reason: String, first_player_id: int) -> ReplayData:
	if _replay == null:
		return null
	# Flush any pending snapshot
	if _snapshot_pending:
		_snapshot_pending = false
		_capture_snapshot()

	# Capture a final snapshot with any remaining logs
	_do_capture(false)

	_replay.winner_id = winner_id
	_replay.win_reason = reason
	_replay.first_player_id = first_player_id
	_replay.total_turns = _game_state.turn_number
	_replay.player_names = _game_state.player_names.duplicate()
	return _replay


## The finished replay as the client receives it: gzip-compressed JSON of
## ReplayData.to_dict(); empty when there is none (never started).
func export_compressed() -> PackedByteArray:
	if _replay == null:
		return PackedByteArray()
	return JSON.stringify(_replay.to_dict()).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)


## Save the finished replay; "" when there is none (never started).
func save() -> String:
	if _replay == null:
		return ""
	var ver := ReplayData._get_game_version()
	var fname := "replay_%s.json" % _replay.timestamp.replace(" ", "_").replace(":", "").replace("-", "")
	var path := ReplayData.get_version_recent_dir(ver) + fname
	var err := ReplayData.save_to_file(_replay, path)
	if err != OK:
		push_warning("ReplayRecorder: Failed to save replay to %s (error %d)" % [path, err])
		return ""
	print("[Replay] Saved to %s (%d snapshots)" % [path, _replay.snapshots.size()])
	ReplayData.prune_recent(ver)
	return path
