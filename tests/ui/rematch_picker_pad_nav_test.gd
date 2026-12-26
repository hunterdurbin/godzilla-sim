extends Node

## Controller regression test for the end panel's rematch deck pick
## (hunterdurbin/godzilla-sim-issue-tracker#356). Boots a solo GameBoard, ends
## the match, and drives PHYSICAL joypad events: from the Rematch button dpad
## up or left reaches the picker and down or right comes back, A opens the
## deck list, A on a row picks that deck and focus returns to the picker.
## Saves a throwaway deck and restores user://deck_select.cfg.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> RematchPickerPadNavTest

const SELECT_CFG := "user://deck_select.cfg"
const TEMP_DECK := "zz_rematch_pad_test"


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


func _focus_owner() -> Control:
	return get_viewport().gui_get_focus_owner()


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	# A connected controller loads the user's rebinds; the walk assumes the
	# default map (in memory only).
	GamepadInput._map = GlyphDB.default_map()
	var cfg_backup: PackedByteArray = FileAccess.get_file_as_bytes(SELECT_CFG) \
			if FileAccess.file_exists(SELECT_CFG) else PackedByteArray()
	var had_cfg := FileAccess.file_exists(SELECT_CFG)
	var source := DecklistManager.load_decklist(DecklistManager.get_all_decklists()[0])
	DecklistManager.save_decklist(TEMP_DECK, source["monster"], source["main"])

	var error := await _drive()

	DecklistManager.delete_decklist(TEMP_DECK)
	if had_cfg:
		var file := FileAccess.open(SELECT_CFG, FileAccess.WRITE)
		file.store_buffer(cfg_backup)
		file.close()
	elif FileAccess.file_exists(SELECT_CFG):
		DirAccess.remove_absolute(SELECT_CFG)
	if error.is_empty():
		print("REMATCH_PICKER_PAD_NAV_TEST_PASS")
		AppQuit.quit(get_tree(), 0)
	else:
		print("REMATCH_PICKER_PAD_NAV_TEST_FAIL: " + error)
		AppQuit.quit(get_tree(), 1)


func _drive() -> String:
	await get_tree().process_frame
	var board: Node = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(board)
	await _tick(30)
	await _press_button(JOY_BUTTON_A)
	if not GamepadHelper.is_using_gamepad():
		return "joypad press did not enter gamepad mode"

	board.end_game.concede(0)
	await _tick(10)
	if not board.end_game_panel.visible:
		return "conceding did not show the end panel"
	var select: Node = board.end_game.rematch_deck_select
	if not select.visible:
		return "the rematch deck pick is not offered"
	var picker: Control = select.pad_focus_targets()[0]
	var rematch: Button = board.btn_rematch
	if _focus_owner() != rematch:
		return "Rematch is not focused at the match end: %s" % str(_focus_owner())

	# Reach the picker with the dpad, from Rematch.
	await _press_button(JOY_BUTTON_DPAD_UP)
	if _focus_owner() != picker:
		return "dpad up from Rematch did not reach the picker: %s" % str(_focus_owner())
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	if _focus_owner() != rematch:
		return "dpad down from the picker did not return to Rematch: %s" % str(_focus_owner())
	# Left reaches it too, and right comes back.
	await _press_button(JOY_BUTTON_DPAD_LEFT)
	if _focus_owner() != picker:
		return "dpad left from Rematch did not reach the picker: %s" % str(_focus_owner())
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	if _focus_owner() != rematch:
		return "dpad right from the picker did not return to Rematch: %s" % str(_focus_owner())
	await _press_button(JOY_BUTTON_DPAD_UP)
	if _focus_owner() != picker:
		return "dpad up from Rematch did not reach the picker again: %s" % str(_focus_owner())

	# A opens the list; A on a row picks it and focus comes back.
	await _press_button(JOY_BUTTON_A)
	await _tick(5)
	var row := _focus_owner() as DeckRow
	if row == null:
		return "A on the picker did not focus a deck row: %s" % str(_focus_owner())
	var picked := row.deck_name
	await _press_button(JOY_BUTTON_A)
	await _tick(5)
	if select.current_selection != picked:
		return "A on a row did not pick it: '%s', not '%s'" % [select.current_selection, picked]
	if _focus_owner() != picker:
		return "focus did not return to the picker: %s" % str(_focus_owner())
	board.end_game.withdraw_rematch()
	await _tick(2)
	if rematch.visible or select.visible:
		return "withdraw_rematch left the rematch controls up"
	return ""
