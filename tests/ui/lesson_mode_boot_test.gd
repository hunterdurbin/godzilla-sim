extends Node

## LESSON match mode boot (hunterdurbin/godzilla-sim-issue-tracker#186;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 4, 14, ADR 0009). Boots a real GameBoard with
## NetworkManager.Mode.LESSON and checks what the human sees:
##   - the scripted seat (P2) has no bot and its hand is face down; the
##     human's hand is face up;
##   - the log hides the scripted seat's hidden cards (viewer = seat 0);
##   - no replay is recorded (row 14);
##   - the system menu: Save Game, Concede and Export Log hidden, rematch
##     hidden, Main Menu reads "Exit lesson", a Restart button shows;
##   - Exit lesson and Restart only emit the board's lesson signals (the
##     lesson runner wires them) — the board stays put.
##
##   - a lesson snapshot loaded outside LessonScene (Extras -> Load Game, F4
##     Load: GameSerializer.load_mode) boots a running SOLO board.
##
## Set VERIFY_SHOT_DIR to capture a screenshot (headful runs only).
##
## Run:
##   godot --headless --quit-after 3000 res://tests/ui/LessonModeBootTest.tscn

const LESSON_SNAPSHOT := "res://assets/tutorial/boards/lesson_05_battle_card.json"


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	var dir := OS.get_environment("VERIFY_SHOT_DIR")
	if dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(dir.path_join(shot_name + ".png"))


func _hand_face_down(hand: Node) -> Array[bool]:
	var out: Array[bool] = []
	for card in hand.get_cards():
		out.append(card.is_face_down)
	return out


func _ready() -> void:
	# Card flights Off (hunterdurbin/godzilla-sim-issue-tracker#300): the test
	# ignores settings.cfg, and no input lands mid-flight (BoardInputRouter holds it).
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	NetworkManager.mode = NetworkManager.Mode.LESSON
	NetworkManager.local_player_id = NetworkManager.LESSON_HUMAN_SEAT
	await get_tree().process_frame
	var board: GameBoard = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(board)
	await _tick(30) # solo-style boot + layout settle

	# --- Scripted seat: no bot, hand face down; the human's face up ---
	assert(board.session.table.is_lesson(), "board did not boot as a lesson")
	assert(board.session.bot_player == null, "a lesson started a bot")
	var p2_hand := _hand_face_down(board.hand_for(1))
	assert(not p2_hand.is_empty() and not p2_hand.has(false),
		"scripted seat's hand is not face down: %s" % str(p2_hand))
	var p1_hand := _hand_face_down(board.hand_for(0))
	assert(not p1_hand.is_empty() and not p1_hand.has(true),
		"human's hand is not face up: %s" % str(p1_hand))
	assert(board.session.is_automated_seat(1), "seat 1 is not automated")
	assert(not board.session.is_automated_seat(0), "the human's seat is automated")
	assert(board.log_view.viewer_seat == 0, "log shows the scripted seat's hidden cards")
	assert(board.session.replay_recorder == null, "a lesson recorded a replay")

	# --- System menu ---
	assert(board.system_menu.save_game_button == null, "Save Game shown in a lesson")
	assert(not board.btn_concede.visible, "Concede shown in a lesson")
	assert(not board.btn_export_log.visible, "Export Log shown in a lesson")
	assert(not board.btn_rematch.visible, "rematch shown in a lesson")
	assert(board._leave_dialog.dialog_text == tr("STR_GB_LEAVE_LESSON_PROMPT"),
		"leave dialog still reads Leave game")
	assert(board.btn_main_menu.text == tr("STR_GB_EXIT_LESSON"),
		"Main Menu not renamed: %s" % board.btn_main_menu.text)
	var restart: Button = board.system_menu.restart_lesson_button
	assert(restart != null and restart.visible, "no Restart button in a lesson")
	assert(restart.text == tr("STR_GB_RESTART_LESSON"), "Restart label: %s" % restart.text)
	await _shot("lesson_boot")

	# --- Exit and Restart emit the lesson signals and leave the board up ---
	var fired: Array[String] = []
	board.lesson_exit_requested.connect(func() -> void: fired.append("exit"))
	board.lesson_restart_requested.connect(func() -> void: fired.append("restart"))
	restart.pressed.emit()
	board.btn_main_menu.pressed.emit()
	await _tick(2)
	assert(fired == (["restart", "exit"] as Array[String]), "lesson signals: %s" % str(fired))
	assert(is_instance_valid(board) and board.is_inside_tree(), "Exit lesson left the board")
	board.queue_free()
	await _tick(2)

	# --- A lesson snapshot loaded outside LessonScene (Extras -> Load Game,
	# F4 Load) plays as a running SOLO board, not a frozen lesson ---
	var snap := GameSerializer.load_save_file(LESSON_SNAPSHOT)
	assert(str(snap.get("mode", "")) == GameSerializer.MODE_LESSON, "not a lesson snapshot")
	NetworkManager.mode = GameSerializer.load_mode(str(snap.get("mode", "")), NetworkManager.Mode.LESSON)
	GameSerializer.pending_load = snap
	var loaded: GameBoard = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(loaded)
	await _tick(30)
	assert(not loaded.session.table.is_lesson(), "a loaded lesson snapshot booted as a lesson")
	var loaded_restart: Button = loaded.system_menu.restart_lesson_button
	assert(loaded_restart == null or not loaded_restart.visible,
		"a loaded lesson snapshot shows the lesson's Restart")
	assert(loaded.session.turn_manager.flow_state == TurnManager.FlowState.AWAITING_ACTION,
		"a loaded lesson snapshot never resumed: flow %d" % loaded.session.turn_manager.flow_state)

	print("LESSON_MODE_BOOT_TEST_PASS")
	NetworkManager.mode = NetworkManager.Mode.SOLO
	loaded.queue_free()
	# Let the click / draw SFX finish so their playbacks don't count as leaks.
	await get_tree().create_timer(1.0).timeout
	get_tree().quit(0)
