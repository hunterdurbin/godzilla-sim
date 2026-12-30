extends Node

## Controller navigation regression test for the Extras menu — drives the
## screen with PHYSICAL joypad events (so the full GamepadInput chain runs:
## logical pad_* plus the mirrored ui_* that Godot's focus traversal uses):
##   - the pointer->gamepad flip lands on Watch Replay without the flipping
##     press activating anything; the dpad walks all five menu buttons;
##   - the replay list opens as a focus context landing on the first row's
##     info button; ←/→ wraps within a row (star/info/label/delete), ↑/↓
##     changes rows at the clamped column and reaches the toolbar and Cancel;
##     B closes on the leading pad_cancel and restores the opener focus;
##   - in a build that does not offer All Together, the save list with its
##     line under the title walks the same, greyed-out row included;
##   - the online save list walks star/info in a row, and A on the star toggles
##     it with the cursor staying put;
##   - over an open list, the confirm dialog lands on Cancel (never the destructive Confirm) and
##     B closes it without firing the callback;
##   - the label dialog lands on Cancel with its meshed LineEdit idle; A
##     starts editing, the editing escape keeps the cursor on the field, B
##     closes; each time back to the list, and no engine error is logged.
## Destructive row buttons are never pressed; the online list's files are a
## list in memory.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> ExtrasPadNavTest

const BuildKind := preload("res://tests/fixtures/build_kind.gd")


## The engine errors logged while it is registered.
class ErrorLog extends Logger:
	var errors: PackedStringArray = []

	func _log_error(_function: String, _file: String, _line: int, code: String,
			rationale: String, _editor_notify: bool, error_type: int,
			_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			errors.append(rationale if not rationale.is_empty() else code)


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


func _fake_replays(count: int) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for i in range(count):
		entries.append({
			"path": "user://fake_replay_%d.zst" % i,
			"player_names": ["Alice", "Bob"],
			"winner_id": 0,
			"turns": 3 + i,
			"timestamp": "2026-01-01 00:0%d" % i,
			"deck_names": ["DeckA", "DeckB"],
			"label": "",
			"game_version": "",
			"is_favorite": false,
		})
	return entries


func _last_popup(extras: Node) -> PopupPanel:
	var popup: PopupPanel = null
	for child in extras.get_children():
		if child is PopupPanel and not child.is_queued_for_deletion():
			popup = child
	assert(popup != null, "no popup opened")
	return popup


func _row_button(list: SavedMatchList, row_idx: int, col: int) -> Button:
	return PadRowList._buttons_of(list._rows._live_rows()[row_idx])[col]


## Load Game with an All Together save in the first row, in a `kind` build:
## the same landing and the same way from the toolbar to Cancel, with or
## without the line under the title. A on a greyed-out row does nothing.
func _walk_save_list(extras: Control, kind: String, greyed: bool) -> void:
	var build := BuildKind.enter(kind)
	var entries := _fake_replays(2)
	entries[0]["table"] = int(GameState.Table.ALL_TOGETHER)
	var chosen: Array[Dictionary] = []
	extras._show_saved_matches(SavedMatchKind.saves(), entries,
			func(entry: Dictionary) -> void: chosen.append(entry))
	await _tick(4)
	var list: SavedMatchList = _last_popup(extras)
	var row_button := _row_button(list, 0, 1)
	assert(list._notice.visible == greyed, "line under the title, %s" % kind)
	assert(row_button.disabled == greyed, "All Together row, %s" % kind)
	assert(GamepadHelper.gui_focus_owner() == row_button,
		"save list focus not on the first row: %s" % str(GamepadHelper.gui_focus_owner()))
	if greyed:
		await _press_button(JOY_BUTTON_A)
		assert(list.visible and chosen.is_empty(), "A chose a greyed-out row")
	await _press_button(JOY_BUTTON_DPAD_UP)
	assert(GamepadHelper.gui_focus_owner() == list._rows._toolbar[1],
		"dpad up did not reach the toolbar: %s" % str(GamepadHelper.gui_focus_owner()))
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(GamepadHelper.gui_focus_owner() == row_button, "dpad down did not return to the first row")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(GamepadHelper.gui_focus_owner() == _row_button(list, 1, 1),
		"dpad down did not reach the second row")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(list._cancel.has_focus(), "dpad down did not reach Cancel")
	await _press_button(JOY_BUTTON_B)
	await _tick(3)
	assert(not list.visible, "B did not close the save list")
	BuildKind.restore(build)


## Load Game Online over saves in memory: an All Together one is not listed, a
## row is star and info, and A on the star toggles it in place.
func _walk_online_list(extras: Control) -> void:
	var files := _fake_replays(3)
	files[0]["table"] = int(GameState.Table.ALL_TOGETHER)
	var kind := SavedMatchKind.saves_to_host()
	kind.store.read = func() -> Array[Dictionary]: return files.duplicate(true)
	kind.store.toggle_favorite = func(path: String) -> void:
		for file in files:
			if file["path"] == path:
				file["is_favorite"] = not file["is_favorite"]
	extras._show_saved_matches(kind, files.duplicate(true), extras._host_save)
	await _tick(4)
	var list: SavedMatchList = _last_popup(extras)
	assert(list._rows._live_rows().size() == 2, "online list rows")
	assert(GamepadHelper.gui_focus_owner() == _row_button(list, 0, 1),
		"online list focus not on the first row: %s" % str(GamepadHelper.gui_focus_owner()))
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	await _press_button(JOY_BUTTON_DPAD_LEFT)
	assert(GamepadHelper.gui_focus_owner() == _row_button(list, 1, 0), "dpad left did not reach the star")
	await _press_button(JOY_BUTTON_A)
	await _tick(2)
	assert(files[2]["is_favorite"], "A did not toggle the favorite")
	assert(_row_button(list, 1, 0).text == "*", "the star does not show the favorite")
	assert(GamepadHelper.gui_focus_owner() == _row_button(list, 1, 0), "the cursor left the star")
	await _press_button(JOY_BUTTON_DPAD_LEFT)
	assert(GamepadHelper.gui_focus_owner() == _row_button(list, 1, 1), "dpad left did not wrap to the info button")
	await _press_button(JOY_BUTTON_B)
	await _tick(3)
	assert(not list.visible, "B did not close the online list")


func _ready() -> void:
	# Hermetic bindings: a connected controller loads the USER'S persisted
	# rebinds (user://settings.cfg) — the walk assumes the default map.
	# In-memory only; never touches the saved config.
	GamepadInput._map = GlyphDB.default_map()
	await get_tree().process_frame
	var extras: Control = load("res://scenes/menus/Extras.tscn").instantiate()
	get_tree().root.add_child(extras)
	await _tick(5)

	# Flip to gamepad mode with a synthetic physical press. The flipping press
	# must not activate anything (focus is released before the mirrored twin
	# lands).
	await _press_button(JOY_BUTTON_A)
	assert(GamepadHelper.is_using_gamepad(), "joypad press did not enter gamepad mode")
	for child in extras.get_children():
		assert(not (child is PopupPanel and (child as PopupPanel).visible),
			"the mode-flipping press opened a popup")
	await _tick(2)
	assert(extras.watch_replay_button.has_focus(),
		"provider did not land on Watch Replay: %s" % str(get_viewport().gui_get_focus_owner()))

	# The plain VBox relies on geometric traversal: down walks all five buttons.
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(extras.load_game_button.has_focus(), "dpad down did not reach Load Game")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(extras.load_game_online_button.has_focus(), "dpad down did not reach Load Game Online")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(extras.game_logs_button.has_focus(), "dpad down did not reach Game Logs")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(extras.back_button.has_focus(), "dpad down did not reach Back")

	# Replay list: modal context, provider lands on the first row's INFO button.
	extras._show_saved_matches(SavedMatchKind.replays(), _fake_replays(3), extras._launch_replay)
	await _tick(4)
	var list_popup: SavedMatchList = _last_popup(extras)
	assert(list_popup.visible, "replay list did not open")
	assert(GamepadHelper.is_top_context(list_popup), "replay list did not take the focus context")
	assert(GamepadHelper.gui_focus_owner() == _row_button(list_popup, 0, 1),
		"list focus not on the first row's info button: %s" % str(GamepadHelper.gui_focus_owner()))

	# Row mesh: right walks star/info/label/delete with wrap; down changes rows
	# at the clamped column; up from the first row reaches the toolbar.
	await _press_button(JOY_BUTTON_DPAD_RIGHT)
	assert(GamepadHelper.gui_focus_owner() == _row_button(list_popup, 0, 2),
		"dpad right did not reach the label button")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(GamepadHelper.gui_focus_owner() == _row_button(list_popup, 1, 2),
		"dpad down did not keep the column on the next row")
	await _press_button(JOY_BUTTON_DPAD_LEFT)
	await _press_button(JOY_BUTTON_DPAD_LEFT)
	assert(GamepadHelper.gui_focus_owner() == _row_button(list_popup, 1, 0),
		"dpad left did not walk back to the star button")
	await _press_button(JOY_BUTTON_DPAD_LEFT)
	assert(GamepadHelper.gui_focus_owner() == _row_button(list_popup, 1, 3),
		"dpad left did not wrap to the delete button")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(list_popup._cancel.has_focus(),
		"dpad down past the last row did not reach Cancel: %s" % str(GamepadHelper.gui_focus_owner()))
	# Cancel is a one-button band: up re-enters the last row at its column 0.
	await _press_button(JOY_BUTTON_DPAD_UP)
	assert(GamepadHelper.gui_focus_owner() == _row_button(list_popup, 2, 0),
		"dpad up from Cancel did not re-enter the last row")

	# B closes on the leading pad_cancel; the mirrored twin is swallowed so it
	# can't leak into the screen's back handler (which would change scene to
	# the main menu), and the pop restores the opener focus (Back held it).
	await _press_button(JOY_BUTTON_B)
	await _tick(3)
	assert(not list_popup.visible, "B did not close the replay list")
	assert(is_instance_valid(extras) and extras.is_inside_tree(),
		"the B that closed the list leaked into the Extras back handler")
	assert(GamepadHelper.is_top_context(extras), "close did not return the context to Extras")
	assert(extras.back_button.has_focus(),
		"close did not restore the opener focus: %s" % str(get_viewport().gui_get_focus_owner()))

	await _walk_save_list(extras, BuildKind.EDITOR, false)
	await _walk_save_list(extras, BuildKind.STABLE, true)
	await _walk_save_list(extras, BuildKind.UNSTABLE, true)

	await _walk_online_list(extras)

	# The dialogs open over an open list.
	var error_log := ErrorLog.new()
	OS.add_logger(error_log)
	extras._show_saved_matches(SavedMatchKind.replays(), _fake_replays(3), extras._launch_replay)
	await _tick(4)
	list_popup = _last_popup(extras)

	# Confirm dialog: lands on Cancel, B closes without confirming.
	var confirmed := [false]
	list_popup._confirm("really?", func(): confirmed[0] = true)
	await _tick(4)
	var confirm_popup := _last_popup(list_popup)
	var confirm_cancel: Button = confirm_popup.find_children("*", "Button", true, false)[0]
	assert(GamepadHelper.gui_focus_owner() == confirm_cancel,
		"confirm dialog focus not on Cancel: %s" % str(GamepadHelper.gui_focus_owner()))
	await _press_button(JOY_BUTTON_B)
	await _tick(3)
	assert(not is_instance_valid(confirm_popup), "B did not close the confirm dialog")
	assert(list_popup.visible and GamepadHelper.is_top_context(list_popup),
		"closing the confirm dialog did not return to the list")
	assert(not confirmed[0], "pad B fired the destructive confirm callback")

	# Label dialog: pad lands on Cancel; the meshed LineEdit sits idle above —
	# A starts editing, the editing escape keeps the cursor on the field.
	list_popup._ask_label("user://fake_replay_0.zst", "")
	await _tick(4)
	var label_popup := _last_popup(list_popup)
	var line_edit: LineEdit = label_popup.find_children("*", "LineEdit", true, false)[0]
	var label_cancel: Button = label_popup.find_children("*", "Button", true, false)[0]
	assert(GamepadHelper.gui_focus_owner() == label_cancel,
		"label dialog focus not on Cancel: %s" % str(GamepadHelper.gui_focus_owner()))
	assert(not line_edit.is_editing(), "the label field started editing on open")
	await _press_button(JOY_BUTTON_DPAD_UP)
	assert(GamepadHelper.gui_focus_owner() == line_edit,
		"dpad up did not reach the label field: %s" % str(GamepadHelper.gui_focus_owner()))
	assert(not line_edit.is_editing(), "pad focus arrival left the label field editing")
	await _press_button(JOY_BUTTON_A)
	assert(line_edit.is_editing(), "A did not start editing the label field")
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert(line_edit.has_focus() and not line_edit.is_editing(),
		"editing escape did not keep the cursor on the label field")
	await _press_button(JOY_BUTTON_B)
	await _tick(3)
	assert(not is_instance_valid(label_popup), "B did not close the label dialog")
	assert(list_popup.visible and GamepadHelper.is_top_context(list_popup),
		"closing the label dialog did not return to the list")
	assert(GamepadHelper.gui_focus_owner() == _row_button(list_popup, 0, 1),
		"closing the dialogs did not restore the list focus: %s" % str(GamepadHelper.gui_focus_owner()))
	OS.remove_logger(error_log)
	assert(error_log.errors.is_empty(), "opening the dialogs logged: %s" % "; ".join(error_log.errors))

	print("EXTRAS_PAD_NAV_TEST_PASS")
	get_tree().quit(0)
