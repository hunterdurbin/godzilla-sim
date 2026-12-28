extends Node

## Controller navigation of the replay viewer at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#346) — PHYSICAL joypad events
## over a synthetic 4-seat replay watched from seat 3 (the seat no bot
## played):
##   - ↑ from the transport row reaches the one hand panel's cards (the
##     watched seat's), ↑ again the seat picker row;
##   - A on another seat's button watches from that seat (board, hand) and
##     the cursor stays on the picker;
##   - the picker row walks right into Exit.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> ReplayViewerAtPadNavTest

func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _press_button(button: JoyButton) -> void:
	var down := InputEventJoypadButton.new()
	down.button_index = button
	down.pressed = true
	Input.parse_input_event(down)
	await _tick(3)
	var up := InputEventJoypadButton.new()
	up.button_index = button
	up.pressed = false
	Input.parse_input_event(up)
	await _tick(2)


func _press_trigger(axis: JoyAxis) -> void:
	var down := InputEventJoypadMotion.new()
	down.axis = axis
	down.axis_value = 1.0
	Input.parse_input_event(down)
	await _tick(3)
	var up := InputEventJoypadMotion.new()
	up.axis = axis
	up.axis_value = 0.0
	Input.parse_input_event(up)
	await _tick(2)


func _ids_of_type(card_type: int, count: int) -> Array[String]:
	var ids: Array = CardData.CARD_TEMPLATES.keys()
	ids.sort()
	var found: Array[String] = []
	for id: String in ids:
		if CardData.CARD_TEMPLATES[id].get("card_type", -1) == card_type:
			found.append(id)
			if found.size() == count:
				return found
	assert(false, "fewer than %d cards of type %d in CardData" % [count, card_type])
	return found


func _first_id_of_type(card_type: int) -> String:
	return _ids_of_type(card_type, 1)[0]


func _make_player_dict(pid: int, hand_size: int) -> Dictionary:
	var ps := PlayerState.new(pid)
	var battle_id := _first_id_of_type(CardEnums.CardType.BATTLE)
	for i in range(hand_size):
		ps.hand.append(GameSerializer.id_to_card("%s_%d_%d" % [battle_id, pid, i]))
	return GameSerializer.serialize_player_state(ps)


func _make_replay() -> ReplayData:
	var replay := ReplayData.new()
	replay.table = GameState.Table.ALL_TOGETHER
	replay.seat_count = 4
	replay.player_names = ["Bot 1", "Bot 2", "Ann", "Bot 3"] as Array[String]
	replay.bot_difficulties = [2, 2, LocalTableSetup.NO_BOT, 2] as Array[int]
	var players := [_make_player_dict(0, 1), _make_player_dict(1, 2),
			_make_player_dict(2, 3), _make_player_dict(3, 4)]
	for i in range(2):
		replay.snapshots.append({
			"turn_number": 1, "current_player_id": 0, "phase": 0,
			"players": players, "log_lines": [], "is_boundary": true,
			"counter_opponent_id": -1,
		})
	return replay


func _live_cards(grid: HBoxContainer) -> int:
	return grid.get_children().filter(func(c: Node) -> bool: return not c.is_queued_for_deletion()).size()


func _ready() -> void:
	GamepadInput._map = GlyphDB.default_map()
	await get_tree().process_frame
	ReplayData.pending_replay = _make_replay()
	var viewer: Control = load("res://scenes/replay/ReplayViewer.tscn").instantiate()
	get_tree().root.add_child(viewer)
	await _tick(10)
	assert(viewer.watched_seat() == 2, "did not open from the recorder's seat")

	await _press_button(JOY_BUTTON_A)
	assert(GamepadHelper.is_using_gamepad(), "joypad press did not enter gamepad mode")
	await _tick(2)
	assert(viewer.play_pause_button.has_focus(),
		"provider did not land on Play/Pause: %s" % str(get_viewport().gui_get_focus_owner()))

	await _press_button(JOY_BUTTON_DPAD_UP)
	var hand_card: Control = get_viewport().gui_get_focus_owner()
	assert(hand_card != null and hand_card.get_parent() == viewer.p1_hand_grid,
		"dpad up did not enter the watched seat's hand: %s" % str(hand_card))
	await _press_button(JOY_BUTTON_DPAD_UP)
	var top: Control = get_viewport().gui_get_focus_owner()
	assert(top in viewer.seat_buttons,
		"dpad up did not reach the seat picker: %s" % str(top))

	# Walk to seat 1's button and pick it.
	var target: Button = viewer.seat_buttons[0]
	for _i in range(4):
		if target.has_focus():
			break
		await _press_button(JOY_BUTTON_DPAD_LEFT)
	assert(target.has_focus(), "dpad left did not reach Seat 1: %s" % str(get_viewport().gui_get_focus_owner()))
	await _press_button(JOY_BUTTON_A)
	await _tick(3)
	assert(viewer.watched_seat() == 0, "A on Seat 1 did not switch the watched seat")
	assert(_live_cards(viewer.p1_hand_grid) == 1, "the hand panel did not follow the seat")
	assert(viewer.board_for(0).get_parent() == viewer.board_column, "seat 1's board is not at the bottom")
	assert(target.has_focus(), "picking a seat moved the pad focus: %s" % str(get_viewport().gui_get_focus_owner()))

	for _i in range(5):
		if viewer.exit_button.has_focus():
			break
		await _press_button(JOY_BUTTON_DPAD_RIGHT)
	assert(viewer.exit_button.has_focus(), "the picker row did not walk into Exit")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	var below: Control = get_viewport().gui_get_focus_owner()
	assert(below != null and below.get_parent() == viewer.p1_hand_grid,
		"dpad down from Exit did not reach the hand: %s" % str(below))

	print("REPLAY_VIEWER_AT_PAD_NAV_TEST_PASS")
	AppQuit.quit(get_tree(), 0)
