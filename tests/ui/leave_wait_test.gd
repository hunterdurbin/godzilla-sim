extends Node

## Main Menu after an online match, on the real GameBoard
## (hunterdurbin/godzilla-sim-issue-tracker#378): a LAN host whose client is
## a bare ENet peer that never confirms. While the replay is on its way the
## button is disabled and says so, keeps the pad's focus, and a second press,
## Escape and pad B are harmless; the receipt, or 2 s without one,
## leads to the main menu.
## After the match on the desktop layout (no receipt, then a receipt), then
## mid-match on both layouts. Three replays confirmed 1.5 s apart keep the
## wait going. Then a match that ends before the first player
## is chosen (the client concedes, the client drops, this player leaves): the
## choice goes from the board and a late press starts nothing.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> LeaveWaitTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const PORT := 28377

var _client: ENetMultiplayerPeer
var _board: GameBoard


func _process(_delta: float) -> void:
	if _client == null:
		return
	if _client.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return # the host left
	_client.poll()
	while _client.get_available_packet_count() > 0:
		_client.get_packet()


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _send(event: InputEvent) -> void:
	for pressed: bool in [true, false]:
		var each: InputEvent = event.duplicate()
		each.set("pressed", pressed)
		Input.parse_input_event(each)
		await _tick(2)


func _pad(button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	await _send(event)


func _escape() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	await _send(event)


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map()
	var settings := SettingsOverride.enter_memory_only()
	await get_tree().process_frame
	# The board becomes the current scene, so leaving it does not free this node.
	get_tree().current_scene = null

	var error := ""
	GameSettings.use_mobile_layout = false
	for confirmed: bool in [false, true]:
		if error.is_empty():
			error = await _leave_once(confirmed)
	if error.is_empty():
		error = await _leave_while_replays_get_across()
	if error.is_empty():
		error = await _leave_mid_match()
	GameSettings.use_mobile_layout = true
	if error.is_empty():
		error = await _leave_from_the_mobile_menu()
	for mobile: bool in [false, true]:
		GameSettings.use_mobile_layout = mobile
		for ending: String in ["the client conceding", "the client dropping", "this player leaving"]:
			if error.is_empty():
				error = await _end_during_the_choice(ending)
	SettingsOverride.restore(settings)

	if error.is_empty():
		print("LEAVE_WAIT_TEST_PASS")
		AppQuit.quit(get_tree(), 0)
	else:
		print("LEAVE_WAIT_TEST_FAIL: " + error)
		AppQuit.quit(get_tree(), 1)


## A LAN host's GameBoard with a client that reads and never answers, past
## the coin flip unless `at_the_choice`.
func _open_board(at_the_choice: bool = false) -> String:
	if get_tree().current_scene != null:
		get_tree().current_scene.free()
	if NetworkManager.host_game(PORT) != OK:
		return "port %d is taken" % PORT
	_client = ENetMultiplayerPeer.new()
	_client.create_client("127.0.0.1", PORT)
	var tries := 0
	while not NetworkManager.opponent_connected:
		tries += 1
		if tries > 300:
			return "the bare client never connected"
		await _tick(1)
	NetworkManager.version_verified = true # the bare client sends none
	for seat in range(2):
		DecklistManager.select_deck_for_player(seat, DecklistManager.get_all_decklists()[0])
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(_board)
	get_tree().current_scene = _board
	await _tick(20)
	if at_the_choice:
		return ""
	# Past the coin flip, whoever won it.
	var host: MatchHost = _board.session.match_host
	host.first_player_chosen(host.chooser(), 0)
	await _tick(20)
	return ""


func _on_main_menu() -> bool:
	return get_node_or_null("/root/MainMenu") != null


func _close_client() -> void:
	_client.close()
	_client = null


func _leave_once(confirmed: bool) -> String:
	var error := await _open_board()
	if not error.is_empty():
		return error
	_board.end_game.concede(1)
	await _tick(5)
	if not GamepadHelper.is_using_gamepad():
		await _pad(JOY_BUTTON_DPAD_RIGHT) # wakes the pad mode
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	var button: Button = _board.btn_end_menu
	if get_viewport().gui_get_focus_owner() != button:
		return "the pad did not reach Main Menu: %s" % str(get_viewport().gui_get_focus_owner())

	var start := Time.get_ticks_msec()
	await _pad(JOY_BUTTON_A)
	if _on_main_menu():
		return "left without waiting for the client's receipt"
	if not button.disabled or button.text != tr("STR_GB_SAVING_REPLAY"):
		return "Main Menu does not say it is saving: '%s' disabled=%s" % [button.text, button.disabled]
	if not _board.btn_rematch.disabled:
		return "Rematch can still be pressed while leaving"
	await _pad(JOY_BUTTON_A)
	await _pad(JOY_BUTTON_B)
	await _escape()
	if get_viewport().gui_get_focus_owner() != button:
		return "the pad lost its focus while waiting: %s" % str(get_viewport().gui_get_focus_owner())
	if _board._leave_dialog.visible:
		return "Escape opened the leave dialog while leaving"
	_board.system_menu.on_main_menu_pressed()

	if confirmed:
		_board.end_game.on_replay_saved(1)
		await _tick(5)
		if not _on_main_menu():
			return "the receipt did not lead to the main menu"
	else:
		while not _on_main_menu():
			if Time.get_ticks_msec() - start > 4000:
				return "no receipt, and still waiting after 4 s"
			await _tick(1)
		if Time.get_ticks_msec() - start < 1900:
			return "left within 2 s without a receipt"
	_close_client()
	return ""


## Three replays, one confirmed every 1.5 s: the wait outlasts 2 s as long as
## they get across, and ends with the last.
func _leave_while_replays_get_across() -> String:
	var error := await _open_board()
	if not error.is_empty():
		return error
	_board.end_game.concede(1)
	await _tick(5)
	var sync: MultiplayerSync = _board.session.get_node("MultiplayerSync")
	for i in range(2):
		sync.hold_replay(PackedByteArray([0]))
	_board.system_menu.on_main_menu_pressed()
	for i in range(3):
		await get_tree().create_timer(1.5).timeout
		if _on_main_menu():
			return "left after %d of 3 replays" % i
		_board.end_game.on_replay_saved(1)
	await _tick(5)
	if not _on_main_menu():
		return "the last receipt did not lead to the main menu"
	_close_client()
	return ""


## Mid-match with a pad: the end panel that comes up has no Rematch, so its
## Main Menu, waiting, takes the focus.
func _leave_mid_match() -> String:
	var error := await _open_board()
	if not error.is_empty():
		return error
	_board.btn_main_menu.pressed.emit()
	await _tick(3)
	for button: Button in [_board.btn_main_menu, _board.btn_end_menu]:
		if not button.disabled or button.text != tr("STR_GB_SAVING_REPLAY"):
			return "mid-match, %s does not say it is saving: '%s'" % [button.name, button.text]
	if get_viewport().gui_get_focus_owner() != _board.btn_end_menu:
		return "mid-match, the pad has no focus: %s" % str(get_viewport().gui_get_focus_owner())
	_board.end_game.on_replay_saved(1)
	await _tick(5)
	if not _on_main_menu():
		return "mid-match, the receipt did not lead to the main menu"
	_close_client()
	return ""


## Mid-match, from the "..." menu: the menu stays up and its item says why.
func _leave_from_the_mobile_menu() -> String:
	var error := await _open_board()
	if not error.is_empty():
		return error
	_board.mobile._open_mobile_menu()
	await _tick(3)
	var item: Button = null
	for child: Node in _board.mobile._mobile_menu_panel.get_children():
		if child is Button and (child as Button).text == tr("STR_GB_MAIN_MENU"):
			item = child
	if item == null:
		return "no Main Menu in the mobile menu"
	item.pressed.emit()
	await _tick(3)
	if not item.is_visible_in_tree() or not item.disabled or item.text != tr("STR_GB_SAVING_REPLAY"):
		return "the mobile menu does not say it is saving: '%s'" % item.text
	if not _board.session.is_match_over():
		return "leaving mid-match did not end the match"
	_board.end_game.on_replay_saved(1)
	await _tick(5)
	if not _on_main_menu():
		return "the receipt did not lead from the mobile menu to the main menu"
	_close_client()
	return ""


## The match ends while this player chooses who goes first.
func _end_during_the_choice(ending: String) -> String:
	var error := await _open_board(true)
	if not error.is_empty():
		return error
	var host: MatchHost = _board.session.match_host
	if host.chooser() != 0: # the client won the flip: offer it here instead
		_board._first_player.finish()
		await _tick(2)
		host._chooser = 0
		_board._first_player.start_choice(0)
		await _tick(2)
	var go_first: Button = _choice_container().get_child(0)
	var decided: Array[int] = []
	host.first_player_decided.connect(func(seat: int) -> void: decided.append(seat))
	match ending:
		"the client conceding":
			host.concede(1)
		"the client dropping":
			_close_client()
			var tries := 0
			while not _board.end_game_panel.visible:
				tries += 1
				if tries > 600:
					return "the drop never showed"
				await _tick(1)
		"this player leaving":
			_board.system_menu.on_main_menu_pressed()
	if is_instance_valid(go_first):
		go_first.pressed.emit()
	await _tick(5)
	if not decided.is_empty() or host.chooser() >= 0:
		return "%s during the choice: a press still starts the match" % ending
	if _choice_container() != null or _board._first_player.choosing or _board.action_prompt_panel.visible:
		return "%s during the choice: the choice is still up" % ending
	if ending == "this player leaving":
		_board.end_game.on_replay_saved(1)
		await _tick(5)
		if not _on_main_menu():
			return "leaving during the choice did not reach the main menu"
	if _client != null:
		_close_client()
	NetworkManager.disconnect_game() # the drop and the concession left it open
	return ""


## The go first / go second buttons, or null.
func _choice_container() -> Node:
	var container := _board.action_panel.get_node_or_null("FirstPlayerContainer")
	return container if container != null else _board.get_node_or_null("FirstPlayerContainer")
