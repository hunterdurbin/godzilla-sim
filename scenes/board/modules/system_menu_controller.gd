class_name SystemMenuController
extends Node
## System-menu buttons: sound/music toggles, bug report, log export, save game, concede, return to main menu;
## in a lesson, Restart and Exit lesson instead. Public as `GameBoard.system_menu`
## (scenes/board/modules/README.md, `system_menu_controller.gd` row).

var _board: GameBoard
## The board's session (BoardModule.find_session, kept from _ready): the
## engine a save and a concede read (`turn_manager`, null on a client).
var _session: GameSession
var _table: TableView
## The leave's decline and concede sends.
var _sync: MultiplayerSync

## This screen's player pressed Main Menu in an online match; a second press
## does nothing.
var _leaving: bool = false
var _leave_started_ms: int = 0
## While the leave waits: when the handover last moved on, in ticks; -1 when
## nothing is waited for.
var _handover_moved_ms: int = -1
## The buttons that leave the match: they say what the wait is for.
var _leave_buttons: Array[Button] = []

## The Save Game button (solo/bot games, not a lesson), or null: built by `setup`.
var save_game_button: Button
## LESSON mode only (null otherwise): emits GameBoard.lesson_restart_requested.
var restart_lesson_button: Button


func _ready() -> void:
	_board = get_parent() as GameBoard
	_session = BoardModule.find_session(self)
	_table = BoardModule.find_table(self)
	_sync = BoardModule.find_multiplayer_sync(self)


## Once per board, before the rematch deck pick is built (it is placed below
## Save Game): wires the desktop system buttons and the end panel's menu
## button, then builds the lesson menu in a lesson, else Save Game at a
## table with no remote seats.
func setup() -> void:
	_board.btn_bug_report.pressed.connect(on_bug_report_pressed)
	_board.btn_concede.pressed.connect(on_concede_pressed)
	_board.btn_main_menu.pressed.connect(on_main_menu_pressed)
	_board.btn_sound_toggle.gui_input.connect(_on_sound_gui_input)
	_board.btn_music_toggle.gui_input.connect(_on_music_gui_input)
	_board.btn_export_log.pressed.connect(on_export_log_pressed)
	_board.btn_end_menu.pressed.connect(on_main_menu_pressed)
	add_leave_button(_board.btn_main_menu)
	add_leave_button(_board.btn_end_menu)
	_update_sound_button_text()
	_update_music_button_text()
	if _table.is_lesson():
		_setup_lesson_menu()
	elif not _table.has_remote_seats():
		_build_save_button()


func _build_save_button() -> void:
	save_game_button = Button.new()
	save_game_button.text = tr("STR_GB_SAVE_GAME")
	save_game_button.custom_minimum_size = Vector2(120, 36)
	save_game_button.add_theme_font_size_override("font_size", 14)
	save_game_button.pressed.connect(_on_save_game_pressed)
	_board.add_child(save_game_button)
	# Top-left corner, above the log panel (mapped as sys_save in BoardNavGraph).
	save_game_button.position = Vector2(10, 90)


## LESSON mode (hunterdurbin/godzilla-sim-issue-tracker#152 rows 4, 14 and
## its LESSON-mode amendment; ADR 0009):
## Save Game (never built), Concede, Export Log and rematch are hidden, Main
## Menu (and the end-game menu button) read Exit lesson, and a Restart
## button takes Concede's place. Exit and Restart only emit the board's
## lesson signals: the lesson runner decides where they lead.
func _setup_lesson_menu() -> void:
	_board.btn_concede.visible = false
	_board.btn_export_log.visible = false
	_board.end_game.withdraw_rematch()
	_board.btn_main_menu.text = tr("STR_GB_EXIT_LESSON")
	_board.btn_end_menu.text = tr("STR_GB_EXIT_LESSON")
	var concede: Button = _board.btn_concede
	restart_lesson_button = Button.new()
	restart_lesson_button.name = "RestartLessonButton"
	restart_lesson_button.text = tr("STR_GB_RESTART_LESSON")
	restart_lesson_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	restart_lesson_button.offset_left = concede.offset_left
	restart_lesson_button.offset_top = concede.offset_top
	restart_lesson_button.offset_right = concede.offset_right
	restart_lesson_button.offset_bottom = concede.offset_bottom
	restart_lesson_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	restart_lesson_button.add_theme_font_size_override("font_size", 11)
	restart_lesson_button.pressed.connect(on_restart_lesson_pressed)
	_board.add_child(restart_lesson_button)
	_board.move_child(restart_lesson_button, concede.get_index())


## LESSON mode's Restart: asks the lesson runner to start over.
func on_restart_lesson_pressed() -> void:
	SfxManager.play("ui_click")
	_board.lesson_restart_requested.emit()


func _on_save_game_pressed() -> void:
	if not _session.turn_manager or not _session.turn_manager.game_state:
		return
	SfxManager.play("ui_click")
	var mode_str: String
	match NetworkManager.mode:
		NetworkManager.Mode.SOLO: mode_str = "solo"
		NetworkManager.Mode.SOLO_BOT: mode_str = "solo_bot"
		_: mode_str = "solo"
	var diff_str: String = BotConfig.Difficulty.keys()[NetworkManager.bot_difficulty] if _table.has_kind(TableView.SeatKind.BOT) else ""
	var d_names := DecklistManager.get_player_deck_names(_session.turn_manager.game_state.seat_count())
	# Capture a seed from the current RNG state so loading this save produces
	# deterministic bot behavior (the original seed is stale — RNG has advanced).
	var save_seed: int = randi()
	print("[Save] Capturing game_seed=%d for save file" % save_seed)
	var data := GameSerializer.serialize_game_state(_session.turn_manager.game_state, _session.first_player_id, mode_str, diff_str, d_names, save_seed, _session.turn_manager.session_config, _table.viewer())
	var path := GameSerializer.save_game_to_file(data)
	if not path.is_empty():
		save_game_button.text = tr("STR_GB_SAVED")
		save_game_button.disabled = true
		# Re-enable after 2 seconds
		get_tree().create_timer(2.0).timeout.connect(func():
			if is_instance_valid(save_game_button):
				save_game_button.text = tr("STR_GB_SAVE_GAME")
				save_game_button.disabled = false
		)


func _on_sound_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			GameSettings.sound_volume = VolumeLevels.step(GameSettings.sound_volume, 1)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			GameSettings.sound_volume = VolumeLevels.step(GameSettings.sound_volume, -1)
		else:
			return
		GameSettings.save()
		_update_sound_button_text()
		SfxManager.play("ui_click")


## A press on a Sound button: one notch up, wrapping to Off.
func on_sound_toggle_pressed() -> void:
	GameSettings.sound_volume = VolumeLevels.step(GameSettings.sound_volume, 1)
	GameSettings.save()
	_update_sound_button_text()


## The Sound button's text at the current volume (desktop and mobile).
func sound_label() -> String:
	return _volume_label("STR_GB_SOUND_FMT", GameSettings.sound_volume)


func _volume_label(fmt_key: String, level: int) -> String:
	return tr(fmt_key).replace("{VAL}", VolumeLevels.label(level))


func _update_sound_button_text() -> void:
	var label := sound_label()
	if _board.btn_sound_toggle:
		_board.btn_sound_toggle.text = label
	_board.mobile.set_sound_label(label)


# --- Music toggle ---


func _on_music_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			GameSettings.music_volume = VolumeLevels.step(GameSettings.music_volume, 1)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			GameSettings.music_volume = VolumeLevels.step(GameSettings.music_volume, -1)
		else:
			return
		SfxManager.play("ui_click")
		GameSettings.save()
		MusicManager.set_volume(GameSettings.music_volume)
		_update_music_button_text()


## A press on a Music button: one notch up, wrapping to Off.
func on_music_toggle_pressed() -> void:
	GameSettings.music_volume = VolumeLevels.step(GameSettings.music_volume, 1)
	GameSettings.save()
	MusicManager.set_volume(GameSettings.music_volume)
	_update_music_button_text()


## The Music button's text at the current volume (desktop and mobile).
func music_label() -> String:
	return _volume_label("STR_GB_MUSIC_FMT", GameSettings.music_volume)


func _update_music_button_text() -> void:
	var label := music_label()
	if _board.btn_music_toggle:
		_board.btn_music_toggle.text = label
	_board.mobile.set_music_label(label)


# --- Menu items ---


## The system menu as `[label, press]` pairs, in order: in a lesson Report
## Bug, Restart and Exit lesson; else Report Bug, Concede, Main Menu and
## Export Log. Sound and Music are not in it (their labels change).
func menu_items() -> Array:
	if _table.is_lesson():
		return [[tr("STR_GB_REPORT_BUG"), on_bug_report_pressed],
				[tr("STR_GB_RESTART_LESSON"), on_restart_lesson_pressed],
				[tr("STR_GB_EXIT_LESSON"), on_main_menu_pressed]]
	return [[tr("STR_GB_REPORT_BUG"), on_bug_report_pressed],
			[tr("STR_GB_CONCEDE"), on_concede_pressed],
			[tr("STR_GB_MAIN_MENU"), on_main_menu_pressed],
			[tr("STR_GB_EXPORT_LOG"), on_export_log_pressed]]


# --- Bug report ---


## Opens a prefilled GitHub bug report (after the external-link confirm).
func on_bug_report_pressed() -> void:
	var body := BugReport.build_body(_board)
	var url := "https://github.com/hunterdurbin/godzilla-sim/issues/new?labels=bug&title=Bug+Report&body=" + body.uri_encode()
	ExternalConfirm.open_url(_board, url)


# --- Export game log ---


## Writes the game log, as this screen's viewer sees it, to a file under
## user://game_logs/ and posts the file's name to this board's log only
## (never sent to the other players); a failed write posts the failure line.
func on_export_log_pressed() -> void:
	SfxManager.play("ui_click")
	var path := GameLogExport.export_log(_board.log_chat.log_tokens, _board.log_view.viewer_seat,
			_board.translated_text)
	if path.is_empty():
		_board.log_chat.append_local_entry("STR_LOG_EXPORT_FAILED")
		return
	# Local-only notification: append_local_entry never enters the MP
	# broadcast buffer, so the opponent's log is unaffected.
	_board.log_chat.append_local_entry(GameLog.log_exported(_table.viewer(), path.get_file()))


# --- Concede / Main Menu ---


## The viewer's acting seat concedes (never refused by an IntentPolicy).
func on_concede_pressed() -> void:
	_board.input_router.submit(BoardIntent.concede(_table.acting_seat(), &"concede_button"))


## A button that runs on_main_menu_pressed: while this player waits to leave
## it is disabled and says the replay is being saved.
func add_leave_button(button: Button) -> void:
	_leave_buttons.append(button)


func is_leaving() -> bool:
	return _leaving


## Leave the match: in a lesson, asks the lesson runner to exit; else back to
## the main menu (a lobby-bot game to PublicLobby). In a match hosted by a
## player, a mid-match exit concedes, any exit declines the rematch, and
## leaving waits until the client has its replays
## (EndGameController.start_handover), or until none got across for
## EndGameController.HANDOVER_STALL_S. A press while leaving does nothing.
func on_main_menu_pressed() -> void:
	if _leaving:
		return
	if _table.is_lesson():
		_board.lesson_exit_requested.emit()
		return
	_board.reconnect.stand_down()
	# Lobby-bot mode: keep the relay alive and return to PublicLobby instead of MainMenu.
	if _table.is_lobby_bot():
		NetworkManager.exit_lobby_bot_game()
		NetworkManager.change_scene("res://scenes/lobby/PublicLobby.tscn")
		return
	if _table.has_remote_seats():
		_leaving = true
		_board.end_game.lock_for_leaving()
		if multiplayer.multiplayer_peer and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_tell_the_others(_board.end_game)
			if _board.end_game.start_handover():
				_wait_for_handover()
				return
	_leave()


## Concede a live match, then decline the rematch. A client of the dedicated
## server says nothing mid-match: its seat is held until the grace runs out.
func _tell_the_others(end_game: EndGameController) -> void:
	if not end_game.is_end_showing():
		if NetworkManager.is_host():
			if _session.turn_manager and not _session.turn_manager.is_game_over:
				_session.turn_manager.concede(_table.viewer())
		elif end_game.is_player_hosted_client():
			_sync.send_to_host(_sync._rpc_concede)
		else:
			return
	_sync.send_to_peers(_sync._rpc_rematch_declined)


func _wait_for_handover() -> void:
	_leave_started_ms = Time.get_ticks_msec()
	for button: Button in _leave_buttons:
		button.disabled = true
		button.text = tr("STR_GB_SAVING_REPLAY")
	# Deferred: it can come from inside an RPC, and leaving closes the
	# connection that is delivering it.
	_board.end_game.handover_finished.connect(_finish_waiting, CONNECT_DEFERRED | CONNECT_ONE_SHOT)
	_board.end_game.handover_progressed.connect(_note_progress)
	_note_progress()


func _note_progress() -> void:
	_handover_moved_ms = Time.get_ticks_msec()


## The clock, not a Timer: a frame that saves a big replay is long, and a
## Timer would count it after the progress it made.
func _process(_delta: float) -> void:
	if _handover_moved_ms >= 0 and Time.get_ticks_msec() - _handover_moved_ms >= int(EndGameController.HANDOVER_STALL_S * 1000.0):
		_finish_waiting()


## The handover is done, or stopped moving: leave, once.
func _finish_waiting() -> void:
	if _handover_moved_ms < 0:
		return
	_handover_moved_ms = -1
	_board.end_game.handover_progressed.disconnect(_note_progress)
	print("[Replay] Left after waiting %d ms" % (Time.get_ticks_msec() - _leave_started_ms))
	_leave()


func _leave() -> void:
	if _table.has_remote_seats():
		GameSettings.clear_reconnect_session()
		NetworkManager.is_in_game = false
		NetworkManager.disconnect_game()
	NetworkManager.change_scene("res://scenes/menus/MainMenu.tscn")
