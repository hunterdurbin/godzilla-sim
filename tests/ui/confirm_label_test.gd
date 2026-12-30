extends Node

## Every text the Confirm button carries, on the desktop layout in English and
## Japanese, at 1280x720 and on a 16:10 canvas (SteamOS fills one: GameSettings),
## Head-to-head and at a four-seat All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#425): Confirm and Cancel cover none
## of the turn tracker's texts and lie on the screen, and each one's text fits
## its button, no smaller than MIN_FONT_SIZE. The other action buttons, and
## Cancel, keep their place whatever Confirm says. All of it with the mouse
## and with a controller.
##
## With a controller, on both layouts, every action button's label is drawn
## clear of the button's glyph, and the buttons lie where they do without one;
## back at the mouse everything is as it was
## (hunterdurbin/godzilla-sim-issue-tracker#444).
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
## Who writes Confirm's texts: the call before each, and where it is made.
const PROMPT_WRITERS := {
	"res://scripts/core/turn_manager.gd": "await _await_confirmation(",
	"res://scenes/board/modules/asks/ask_context.gd": "layout.set_confirm_text(",
}

var _board: GameBoard
var _failures: PackedStringArray = []
var _prompts: Array[String] = []


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	SettingsOverride.enter_memory_only()
	_prompts = _read_prompts()
	GameSettings.use_mobile_layout = false
	NetworkManager.mode = NetworkManager.Mode.SOLO
	for locale in LOCALES:
		GameSettings.set_locale(locale)
		for seats in SEATS:
			for canvas in CANVASES:
				get_window().content_scale_size = canvas
				await _check_table("%s %d seats %s" % [locale, seats, canvas], seats)
	GameSettings.use_mobile_layout = true
	get_window().content_scale_size = CANVASES[0]
	for locale in LOCALES:
		GameSettings.set_locale(locale)
		await _check_mobile("%s mobile" % locale)
	for failure in _failures:
		print("FAIL ", failure)
	assert(_failures.is_empty(), "%d labels out of place" % _failures.size())
	print("CONFIRM_LABEL_TEST_PASS")
	AppQuit.quit(get_tree())


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


## The texts Confirm can show, read from the calls that write them: a new
## phase step is checked without a line here. A drawn-cards text is taken
## with one digit and with two.
func _read_prompts() -> Array[String]:
	var found: Array[String] = []
	var key := RegEx.create_from_string("\"(STR_\\w+)\"")
	for path: String in PROMPT_WRITERS:
		var calls := 0
		for line in FileAccess.get_file_as_string(path).split("\n"):
			var at := line.find(PROMPT_WRITERS[path])
			if at < 0:
				continue
			calls += 1
			var keys := key.search_all(line.substr(at))
			_expect(not keys.is_empty(), "%s: no text key in '%s'" % [path, line.strip_edges()])
			for hit in keys:
				var name_key := hit.get_string(1)
				var texts: Array[String] = [name_key]
				if name_key.ends_with("_FMT"):
					texts = [PromptText.of(name_key, [1]), PromptText.of(name_key, [10])]
				for text in texts:
					if text not in found:
						found.append(text)
		_expect(calls > 0, "%s: no '%s'" % [path, PROMPT_WRITERS[path]])
	return found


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
		var what := "%s %s" % [table, stops if stops else "every stop"]
		await _check_labels(what, seat, false)
		await _check_glyph_room(what, seat)
		await _check_labels(what, seat, true)
	_board.free()
	await _tick(2)


## The mobile layout: the glyphs beside the pills' labels.
func _check_mobile(table: String) -> void:
	_board = ScenarioDriver.mount_board(self, false, 2)
	await _tick(40)
	_expect(_board.mobile.is_mobile_layout, "%s: not the mobile layout" % table)
	await _use_pad(false)
	var seat := _board.session.match.current_seat()
	var places := _look()
	await _use_pad(true)
	for prompt in _prompts:
		_show(prompt, seat)
		await _tick(2)
		_check_glyphs("%s '%s'" % [table, prompt.c_escape()])
		_board.close_advance_confirmation()
	await _use_pad(false)
	_board.layout.set_confirm_text(tr("STR_GB_CONFIRM"))
	await _tick(2)
	var back := _look()
	for button: Button in places:
		_expect(back[button]["rect"] == places[button]["rect"], "%s: %s moved from %s to %s" % [
				table, button.name, places[button]["rect"], back[button]["rect"]])
	_board.free()
	await _tick(2)


## From the mouse to a controller and back, at each label: with a controller
## every label is clear of its glyph and each button where the mouse has it;
## back at the mouse nothing has changed.
func _check_glyph_room(table: String, seat: int) -> void:
	await _use_pad(false)
	for prompt in _prompts:
		_show(prompt, seat)
		await _tick(2)
		var mouse := _look()
		await _use_pad(true)
		var what := "%s pad '%s'" % [table, prompt.c_escape()]
		_check_glyphs(what)
		var pad := _look()
		for button: Button in mouse:
			var was: Rect2 = mouse[button]["rect"]
			var now: Rect2 = pad[button]["rect"]
			if button == _board.btn_confirm:
				_expect_place(what, button, was)
			else:
				_expect(now == was, "%s: %s moved from %s to %s" % [what, button.name, was, now])
		await _use_pad(false)
		var back := _look()
		for button: Button in mouse:
			_expect(back[button] == mouse[button], "%s: %s is not as before at the mouse: %s, was %s" % [
					what, button.name, back[button], mouse[button]])
		_board.close_advance_confirmation()
		await _tick(1)


## Each action button's place, and its text's: {rect, text, font_size, drawn}.
func _look() -> Dictionary:
	var looks := {}
	for button in _buttons():
		looks[button] = {"rect": button.get_global_rect(), "text": button.text,
				"font_size": _font_size(button), "drawn": _drawn_text(button)}
	return looks


## Every enabled button with a glyph: the whole text, on the button and clear
## of the glyph.
func _check_glyphs(what: String) -> void:
	var seen := 0
	for button in _buttons():
		var glyphs := button.find_children("*", "ControllerGlyph", false, false)
		if glyphs.is_empty():
			continue
		seen += 1
		var was_disabled := button.disabled
		button.disabled = false
		var glyph: ControllerGlyph = glyphs[0]
		glyph._process(0.0)
		_expect(glyph.visible, "%s: %s shows no glyph" % [what, button.name])
		var text := _drawn_text(button)
		print("%s: %s glyph %s text %s font %d" % [what, button.name, glyph.get_global_rect(), text, _font_size(button)])
		_expect(not text.intersects(glyph.get_global_rect()), "%s: %s's glyph %s covers its text %s" % [
				what, button.name, glyph.get_global_rect(), text])
		_expect(button.get_global_rect().encloses(text), "%s: %s's text %s leaves the button %s" % [
				what, button.name, text, button.get_global_rect()])
		button.disabled = was_disabled
		glyph._process(0.0)
	_expect(seen == 3, "%s: %d buttons with a glyph" % [what, seen])


func _buttons() -> Array[Button]:
	return [_board.btn_play_battle, _board.btn_play_strategy, _board.btn_gain_rage, _board.btn_play_monster,
			_board.btn_invade, _board.btn_end_main, _board.btn_confirm, _board.btn_cancel]


## Makes the controller, or the mouse, the device in use.
func _use_pad(on: bool) -> void:
	await _tick(3) # past GamepadHelper's skipped mouse frames
	if on:
		for pressed: bool in [true, false]:
			var pad := InputEventJoypadButton.new()
			pad.button_index = JOY_BUTTON_DPAD_UP
			pad.pressed = pressed
			Input.parse_input_event(pad)
	else:
		var motion := InputEventMouseMotion.new()
		motion.position = Vector2(4, 4)
		motion.global_position = motion.position
		motion.relative = Vector2(20, 0)
		motion.velocity = Vector2(400, 0)
		Input.parse_input_event(motion)
	await _tick(2)
	_expect(GamepadHelper.is_using_gamepad() == on, "the device in use did not change (controller: %s)" % on)


func _show(prompt: String, seat: int) -> void:
	if prompt in ["STR_GB_CONFIRM", "STR_GB_SKIP"]:
		_board.asks.ctx.show_skip_button(prompt == "STR_GB_SKIP", true)
	else:
		_board.show_advance_confirmation(prompt, seat)


## Every label in turn, at the mouse or (`pad`) with a controller.
func _check_labels(table: String, seat: int, pad: bool) -> void:
	await _use_pad(pad)
	table += " pad" if pad else " mouse"
	var others: Array[Button] = [_board.btn_play_battle, _board.btn_play_strategy, _board.btn_gain_rage,
			_board.btn_play_monster, _board.btn_invade, _board.btn_end_main]
	var places: Array = others.map(func(b: Button) -> Rect2: return b.get_global_rect())
	# Their top edge rises with a step's larger font, or a second line.
	var confirm := _board.btn_confirm.get_global_rect()
	var cancel := _board.btn_cancel.get_global_rect()
	for prompt in _prompts:
		_show(prompt, seat)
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
		await _use_pad(pad) # that took the controller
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


## Where `button`'s text is drawn: in the middle of what its margins leave.
static func _drawn_text(button: Button) -> Rect2:
	var box := button.get_theme_stylebox("disabled" if button.disabled else "normal")
	var inner := button.get_global_rect()
	inner.position += box.get_offset()
	inner.size -= box.get_minimum_size()
	var text := _text_size(button)
	return Rect2(inner.get_center() - text / 2.0, text)


## Where `label`'s text is drawn: its box is as wide as the tracker's widest.
static func _drawn(label: Label) -> Rect2:
	var rect := label.get_global_rect()
	var width := label.get_theme_font("font").get_string_size(
			_shown_text(label), HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size(label)).x
	if label.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
		rect.position.x += (rect.size.x - width) / 2.0
	rect.size.x = width
	return rect
