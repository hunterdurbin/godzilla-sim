extends Node

## Every text the Confirm button carries, on the desktop layout in English and
## Japanese, at 1280x720 and on a 16:10 canvas (SteamOS fills one: GameSettings),
## Head-to-head and at a four-seat All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#425): Confirm and Cancel cover none
## of the turn tracker's texts and lie on the screen, and each one's text fits
## its button, no smaller than MIN_FONT_SIZE. The other action buttons, and
## Cancel, keep their place whatever Confirm says.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> ConfirmLabelTest
## Done = CONFIRM_LABEL_TEST_PASS. Prints one line per label.

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const ScenarioDriver := preload("res://.claude/skills/verify/scenario_driver.gd")
const LOCALES: Array[String] = ["en", "ja"]
const CANVASES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1280, 800)]
const SEATS: Array[int] = [2, 4]
## The least a label may shrink to (BoardTextScale.FLOOR).
const MIN_FONT_SIZE := 12
## A turn number with as many digits as a long match has: it sets the tracker's left edge.
const LONG_TURN := 99

var _board: GameBoard
var _failures: PackedStringArray = []


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	SettingsOverride.enter_memory_only()
	GameSettings.use_mobile_layout = false
	NetworkManager.mode = NetworkManager.Mode.SOLO
	for locale in LOCALES:
		GameSettings.set_locale(locale)
		for seats in SEATS:
			for canvas in CANVASES:
				get_window().content_scale_size = canvas
				await _check_table("%s %d seats %s" % [locale, seats, canvas], seats)
	for failure in _failures:
		print("FAIL ", failure)
	assert(_failures.is_empty(), "%d labels out of place" % _failures.size())
	print("CONFIRM_LABEL_TEST_PASS")
	AppQuit.quit(get_tree())


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


## The texts Confirm can show: AskContext's two and every phase step's prompt
## (TurnManager._await_confirmation's callers).
func _prompts() -> Array[String]:
	return ["STR_GB_CONFIRM", "STR_GB_SKIP", PromptText.of("STR_STEP_DRAW_FMT", [1]),
			PromptText.of("STR_STEP_DRAW_FMT", [10]), "STR_GB_PHASE_SUB_DISCARD_STRATEGIES",
			"STR_GB_PHASE_SUB_RESET_RAGE", "STR_PHASE_MAIN", "STR_PHASE_COUNTER",
			"STR_GB_PHASE_SUB_COUNTER_CHECK", "STR_PHASE_END", "STR_GB_PHASE_SUB_ADVANCE", "STR_STEP_NEXT_TURN"]


func _check_table(table: String, seats: int) -> void:
	_board = ScenarioDriver.mount_board(self, false, seats)
	await _tick(30)
	var seat := _board.session.match.current_seat()
	_board.session.game_state.turn_number = LONG_TURN
	# Every step stopping draws the tracker's widest texts, the phases alone
	# its tallest lines in Japanese.
	for stops: String in ["", "auto_phase_advance"]:
		for settings: Dictionary in _board.turn_tracker.player_settings:
			for key: String in settings:
				settings[key] = (key == "confirm_main_phase_pass") if stops.is_empty() else key != stops
		_board.turn_tracker._update_all_setting_indicators()
		_board.turn_tracker.apply_turn_tracker(seat, CardEnums.GamePhase.END, 2)
		await _tick(2)
		await _check_labels("%s %s" % [table, stops if stops else "every stop"], seat)
	_board.free()
	await _tick(2)


func _check_labels(table: String, seat: int) -> void:
	var others: Array[Button] = [_board.btn_play_battle, _board.btn_play_strategy, _board.btn_gain_rage,
			_board.btn_play_monster, _board.btn_invade, _board.btn_end_main]
	var places: Array = others.map(func(b: Button) -> Rect2: return b.get_global_rect())
	# Their top edge rises with a step's larger font, or a second line.
	var confirm := _board.btn_confirm.get_global_rect()
	var cancel := _board.btn_cancel.get_global_rect()
	for prompt in _prompts():
		if prompt in ["STR_GB_CONFIRM", "STR_GB_SKIP"]:
			_board.asks.ctx.show_skip_button(prompt == "STR_GB_SKIP", true)
		else:
			_board.show_advance_confirmation(prompt, seat)
		await _tick(2)
		var what := "%s '%s'" % [table, _shown_text(_board.btn_confirm).c_escape()]
		_check_label(what)
		_expect(_board.layout.confirm_text == PromptText.shown(prompt).strip_edges(),
				"%s: the text is '%s'" % [what, _board.layout.confirm_text])
		for i in range(others.size()):
			_expect(others[i].get_global_rect() == places[i], "%s: %s moved from %s to %s" % [
					what, others[i].name, places[i], others[i].get_global_rect()])
		_expect_place(what, _board.btn_confirm, confirm)
		_expect_place(what, _board.btn_cancel, cancel)
		await _check_reach(what)
		_board.close_advance_confirmation()
		await _tick(1)
		_check_label(what + " answered") # it still says so, greyed out


## The mouse finds both buttons up to their top edge, and the lesson
## targets and the pad cursor go to the same two.
func _check_reach(what: String) -> void:
	var targets := {
		"ActionPanel/Row0/Confirm": _board.btn_confirm,
		"ActionPanel/Row0/Cancel": _board.btn_cancel,
	}
	for target: String in targets:
		var button: Button = targets[target]
		var rect := button.get_global_rect()
		_expect(_board.board_targets.rect_of(target) == rect, "%s: %s is at %s, drawn at %s" % [
				what, target, _board.board_targets.rect_of(target), rect])
		var motion := InputEventMouseMotion.new()
		motion.position = get_viewport().get_screen_transform() * Vector2(rect.get_center().x, rect.position.y + 2)
		motion.global_position = motion.position
		Input.parse_input_event(motion)
		await _tick(2)
		_expect(get_viewport().gui_get_hovered_control() == button, "%s: the mouse over %s finds %s" % [
				what, target, get_viewport().gui_get_hovered_control()])
	for pressed: bool in [true, false]:
		var pad := InputEventJoypadButton.new()
		pad.button_index = JOY_BUTTON_DPAD_UP
		pad.pressed = pressed
		Input.parse_input_event(pad)
	await _tick(2)
	for id: String in ["ap_cancel", "ap_confirm"]:
		_board.nav.place_cursor(id)
		_expect(_board.nav.cursor_control() == _board.board_targets.ui_button(id), "%s: the pad cursor on %s finds %s" % [
				what, id, _board.nav.cursor_control()])


## `button` keeps its left, right and bottom edges.
func _expect_place(what: String, button: Button, place: Rect2) -> void:
	var rect := button.get_global_rect()
	_expect(rect.position.x == place.position.x and rect.end == place.end,
			"%s: %s moved from %s to %s" % [what, button.name, place, rect])


func _check_label(what: String) -> void:
	var confirm := _board.btn_confirm.get_global_rect()
	var cancel := _board.btn_cancel.get_global_rect()
	print("%s: Confirm %s font %d, Cancel %s" % [what, confirm, _font_size(_board.btn_confirm), cancel])
	for button: Button in [_board.btn_confirm, _board.btn_cancel]:
		var rect := button.get_global_rect()
		_expect(get_viewport().get_visible_rect().encloses(rect), "%s: %s off the screen, %s" % [what, button.name, rect])
		_expect(_font_size(button) >= MIN_FONT_SIZE, "%s: %s's text is %d px" % [what, button.name, _font_size(button)])
		var inner := rect.size - button.get_theme_stylebox("normal").get_minimum_size()
		var text := _text_size(button)
		_expect(text.x <= inner.x and text.y <= inner.y, "%s: %s's text %s does not fit %s" % [
				what, button.name, text, inner])
		for label: Label in _tracker_labels():
			_expect(not rect.intersects(_drawn(label)), "%s: %s %s covers '%s' %s" % [
					what, button.name, rect, _shown_text(label).strip_edges(), _drawn(label)])
	_expect(not confirm.intersects(cancel), "%s: Confirm %s over Cancel %s" % [what, confirm, cancel])


func _expect(ok: bool, failure: String) -> void:
	if not ok:
		_failures.append(failure)


func _tracker_labels() -> Array[Node]:
	return _board.turn_tracker._tracker_root.find_children("*", "Label", true, false)


static func _font_size(control: Control) -> int:
	return control.get_theme_font_size("font_size")


static func _shown_text(control: Control) -> String:
	var text: String = control.get("text")
	return text if control.auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED else control.tr(text)


## The size `button`'s text is drawn at.
static func _text_size(button: Button) -> Vector2:
	return button.get_theme_font("font").get_multiline_string_size(
			_shown_text(button), HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size(button))


## Where `label`'s text is drawn: its box is as wide as the tracker's widest.
static func _drawn(label: Label) -> Rect2:
	var rect := label.get_global_rect()
	var width := label.get_theme_font("font").get_string_size(
			_shown_text(label), HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size(label)).x
	if label.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
		rect.position.x += (rect.size.x - width) / 2.0
	rect.size.x = width
	return rect
