extends Node

## A step the player set to automatic waits for the card flights on the real
## board (AutoSteps; hunterdurbin/godzilla-sim-issue-tracker#432), at Normal
## animation speed, hotseat:
##   - a turn end with nobody acting never speeds the flights up, shows no
##     Confirm button and reaches the next main phase;
##   - a person's Confirm while a step waits goes on at once, one step;
##   - the setting turned off while a step waits shows the step instead;
##   - a client's confirmation (GameBoardClientPort) waits the same way, and is
##     let go when the link drops or the host offers actions;
##   - a save made while a step waits loads at that pause;
##   - conceded while a step waits, nothing goes on, in the rematch either;
##   - quitting while a step waits leaks nothing (run with --verbose).
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> AutoStepsTest
## Done = AUTO_STEPS_TEST_PASS.

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const MONSTER := "ESD01-001" # no abilities
const NORMAL := GameSettings.AnimationSpeed.NORMAL
## Longer than any turn end here, headless frames being short.
const TIMEOUT_MS := 15000
const AWAITING := TurnManager.FlowState.AWAITING_ACTION

var _board: GameBoard
var _tm: TurnManager
var _ed: BoardEditor
var _steps: int = 0


func _ready() -> void:
	FlightQueue.forced_mode = NORMAL
	SettingsOverride.enter_memory_only()
	GameSettings.use_mobile_layout = false
	NetworkManager.mode = NetworkManager.Mode.SOLO
	await _boot()
	await _check_turn_end()
	await _check_person_confirms()
	await _check_setting_turned_off()
	await _check_client_step()
	await _check_save()
	await _check_concede_and_rematch()
	await _until_waiting()
	print("AUTO_STEPS_TEST_PASS")
	AppQuit.quit(get_tree())


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _boot() -> void:
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	add_child(_board)
	await _tick(20)
	await _take_match()


## The board's present match, once its first turn awaits an action and the
## board is quiet, with every step automatic.
func _take_match() -> void:
	_tm = _board.session.turn_manager
	_ed = BoardEditor.new(_tm)
	for settings: Dictionary in _board.turn_tracker.player_settings:
		for key: String in settings:
			settings[key] = key != "confirm_main_phase_pass"
	(_tm.player_input as SignalPlayerInput).confirmation_requested.connect(
			func(_seat: int, _prompt: String, _setting: String) -> void: _steps += 1)
	await _until_quiet_action()


func _until_quiet_action() -> void:
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		if _tm.flow_state == AWAITING and not _board.flight_queue.is_busy():
			return
		await _tick(1)
	assert(false, "no action awaited on a quiet board: turn %d, %s" % [
			_tm.game_state.turn_number, _tm.player_input.pending_kinds()])


## Ends the turn with an advance, a refill, then a draw and a rage reset.
func _end_turn() -> void:
	await _until_quiet_action()
	var seat := _tm.game_state.current_player_id
	for pid in range(2):
		_ed.set_current_monster(pid, _ed.mint_card(MONSTER), "")
		_ed.set_monster_zone(pid, 3)
		_ed.set_rage(pid, 3)
	while _tm.game_state.players[seat].hand.size() > 2:
		_ed.remove_from_hand(seat, 0)
	await _until_quiet_action()
	_board.btn_end_main.pressed.emit()


## Ends the turn and returns while a step waits for flights.
func _until_waiting() -> void:
	await _end_turn()
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		if _board.auto_steps.is_waiting():
			return
		await _tick(1)
	assert(false, "no automatic step waited")


func _check_turn_end() -> void:
	var turn := _tm.game_state.turn_number
	await _end_turn()
	var fastest := 1.0
	var flew := false
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		await _tick(1) # queued flights start at the end of their frame
		fastest = maxf(fastest, _board.flight_queue.catch_up_factor())
		flew = flew or _board.flight_queue.is_busy()
		assert(_board.btn_confirm.disabled and not _board.awaiting_confirmation, "an automatic step showed Confirm")
		if _tm.flow_state == AWAITING and _tm.game_state.turn_number > turn:
			break
	assert(flew, "fixture: no flights at the turn end")
	assert(is_equal_approx(fastest, 1.0), "nobody acted, but the flights played at %.1fx" % fastest)
	assert(_tm.game_state.turn_number > turn, "the turn never ended")
	assert(_board.auto_steps.ceiling_hits == 0, "a step gave up waiting")


func _check_person_confirms() -> void:
	await _until_waiting()
	var before := _steps
	var seat := _tm.game_state.current_player_id
	assert(_board.input_router.submit(BoardIntent.confirm_advance(seat, &"confirm_button")), "refused")
	assert(_steps == before + 1 or _tm.flow_state == AWAITING, "the person's Confirm did not go on at once")
	var asked := _steps
	if _board.auto_steps.is_waiting():
		await _tick(1)
		assert(_steps == asked or not _board.flight_queue.is_busy(), "the old wait confirmed the next step")


func _check_setting_turned_off() -> void:
	await _until_waiting()
	var seat := _tm.game_state.current_player_id
	var settings: Dictionary = _board.turn_tracker.player_settings[seat]
	for key: String in settings:
		settings[key] = false
	var before := _steps
	await _tick(2)
	assert(_board.awaiting_confirmation and not _board.btn_confirm.disabled, "turned off, the step was not shown")
	await get_tree().create_timer(1.0).timeout
	assert(_steps == before, "turned off, the step went on by itself")
	for key: String in settings:
		settings[key] = key != "confirm_main_phase_pass"
	_board.btn_confirm.pressed.emit()
	assert(_steps > before or _tm.flow_state == AWAITING, "Confirm did not go on")


func _check_client_step() -> void:
	await _until_quiet_action()
	if _tm.game_state.current_player_id != _board.session.table.viewer():
		await _end_turn()
		await _until_quiet_action()
	await _until_waiting()
	var before := _steps
	GameBoardClientPort.new(_board).show_confirmation("STR_STEP_NEXT_TURN", "auto_advance")
	assert(_board.auto_steps.is_waiting() and _steps == before, "a client's step did not wait")

	# The link drops: the step goes unanswered until the resync asks it again.
	var reconnect := _board.reconnect
	reconnect._build_overlay()
	for mode: NetworkManager.Mode in [NetworkManager.Mode.ONLINE, NetworkManager.Mode.ONLINE_CLIENT]:
		NetworkManager.mode = mode
		reconnect.attempting = true # no reconnect loop
		reconnect._on_opponent_disconnected(0)
		NetworkManager.mode = NetworkManager.Mode.SOLO
		reconnect.hide_overlay()
		assert(not _board.auto_steps.is_waiting(), "the step still waits with the link down")
		GameBoardClientPort.new(_board).show_confirmation("STR_STEP_NEXT_TURN", "auto_advance")
		assert(_board.auto_steps.is_waiting() and _steps == before, "asked again, the step did not wait")
	# The host offers actions: whatever it asked before is answered.
	_board.offer_remote_actions([] as Array[int], {})
	assert(not _board.auto_steps.is_waiting(), "the step still waits on the player's action")
	GameBoardClientPort.new(_board).show_confirmation("STR_STEP_NEXT_TURN", "auto_advance")
	await _until_quiet_action()


func _check_save() -> void:
	await _until_waiting()
	var asked: Array = _tm.player_input.pending_kinds()
	assert(asked == ["confirmation"], "fixture: %s" % [asked])
	var step: Array = _step_of(_tm)
	var data: Dictionary = JSON.parse_string(JSON.stringify(_board.session.save_data()))
	assert(not data.is_empty(), "no save while a step waits")
	_ed = null
	_tm = null
	_board.queue_free()
	await _tick(5)
	for key: String in ["auto_phase_advance", "auto_draw", "auto_advance", "auto_reset_rage",
			"auto_discard_strategies", "auto_counter_check"]:
		GameSettings.set(key, false)
	GameSerializer.pending_load = data
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	add_child(_board)
	await _tick(20)
	assert(_board.awaiting_confirmation, "the save did not load at the pause")
	assert(_step_of(_board.session.turn_manager) == step, "loaded at %s, saved at %s" % [
			_step_of(_board.session.turn_manager), step])
	for key: String in ["auto_phase_advance", "auto_draw", "auto_advance", "auto_reset_rage",
			"auto_discard_strategies", "auto_counter_check"]:
		GameSettings.set(key, true)
	_board.btn_confirm.pressed.emit()
	for i in range(200):
		if _board.session.turn_manager.flow_state == AWAITING:
			break
		if _board.awaiting_confirmation:
			_board.btn_confirm.pressed.emit()
		await _tick(1)
	await _take_match()


func _step_of(tm: TurnManager) -> Array:
	var state := tm.game_state
	return [state.turn_number, state.current_player_id, int(state.current_phase), state.current_sub_phase]


func _check_concede_and_rematch() -> void:
	await _until_waiting()
	var before := _steps
	_board.end_game.concede(0)
	await get_tree().create_timer(1.5).timeout
	assert(not _board.auto_steps.is_waiting(), "a step still waits after the match ended")
	assert(_steps == before, "the ended match went on")
	_board.btn_rematch.pressed.emit()
	await _tick(20)
	await _take_match()
	assert(_tm.game_state.turn_number == 1, "the rematch went on by itself")
