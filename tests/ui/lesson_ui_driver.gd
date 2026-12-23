extends Node

## Shared driver for the lesson UI tests (tests/ui/Lesson*Test.tscn): a
## LessonScene played with real pointer and joypad events, screenshots and
## the pass / fail protocol. A test sets `_scene` (and `_test_name`, the
## "<NAME>: PASS" / "<NAME> FAIL" prefix) and calls `_finish` at the end.

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

var _scene: LessonScene
## Printed as "<_test_name>: PASS" / "<_test_name> FAIL: <why>".
var _test_name: String = "LESSON TEST"
var _settings: Dictionary = {} # SettingsOverride snapshot
var _locale_before: String = ""
## LESSON_TEST_INPUT=pad plays the steps with the controller.
var _pad: bool = OS.get_environment("LESSON_TEST_INPUT") == "pad"
## A check failed: the run is ending, so the helpers stop driving.
var _failed: bool = false


## Card flights Off, hermetic pad bindings, the layout LESSON_TEST_MOBILE
## asks for and the locale LESSON_TEST_LOCALE names (e.g. `ja`; in memory
## only, never saved to settings; `_finish` restores both).
func _setup_input() -> void:
	# Card flights Off (hunterdurbin/godzilla-sim-issue-tracker#239 row 6):
	# the driver acts as soon as the board offers, not after the queue.
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map()
	_settings = SettingsOverride.enter_memory_only()
	GameSettings.use_mobile_layout = OS.get_environment("LESSON_TEST_MOBILE") == "1"
	_locale_before = TranslationServer.get_locale()
	var locale := OS.get_environment("LESSON_TEST_LOCALE")
	if not locale.is_empty():
		TranslationServer.set_locale(locale)


# --- Helpers ---

func _step() -> int:
	return _scene.runner.current_index() + 1


## Pass the current explain step: Next clicked, or pad A.
func _next() -> void:
	if _pad:
		await _press_physical(JOY_BUTTON_A)
	else:
		await _click(_scene.layer.next_button.get_global_rect().get_center())


## Walk the pad cursor onto `target` with the dpad, toward its centre.
## `cursor` returns the control the pad is on: the board's pad cursor by
## default; a gallery passes the GUI focus owner.
func _pad_to(target: Control, cursor: Callable = Callable()) -> void:
	var on := cursor if cursor.is_valid() else _scene.board.nav.cursor_control
	for i in range(30):
		var current: Control = on.call()
		if current == target:
			return
		var to := PlayerBoardScript.drawn_rect(target).abs().get_center()
		var from := PlayerBoardScript.drawn_rect(current).abs().get_center() if current else to + Vector2(0, -1)
		var d := to - from
		var button: JoyButton
		if absf(d.y) > 30.0:
			button = JOY_BUTTON_DPAD_DOWN if d.y > 0 else JOY_BUTTON_DPAD_UP
		else:
			button = JOY_BUTTON_DPAD_RIGHT if d.x > 0 else JOY_BUTTON_DPAD_LEFT
		await _press_physical(button)
	_check(false, "the pad cursor never reached %s (on %s)" % [target, on.call()])


## Press the board element `target_name` the way a player reaches it (on
## mobile the "+" menu first).
func _press_named(target_name: String) -> void:
	var targets := _scene.board.board_targets
	var first := targets.press_target(target_name)
	await _click(PlayerBoardScript.drawn_rect(first).abs().get_center())
	var element := targets.control_of(target_name)
	if first != element:
		await get_tree().create_timer(0.6).timeout # the menu's open tween
		await _shot("press_named_open")
		await _click(PlayerBoardScript.drawn_rect(element).abs().get_center())


func _settle_pulse() -> void:
	await get_tree().create_timer(LessonLayer.PULSE_DEDUPE_MSEC / 1000.0 + 0.1).timeout


func _until(cond: Callable, what: String) -> void:
	for i in range(300):
		if cond.call():
			return
		await _tick(1)
	_check(false, "timed out waiting for " + what)


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame
	while _failed: # park the driving coroutine until the quit
		await get_tree().process_frame


func _screen(canvas_pos: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * canvas_pos


## A click as a pointer makes it: arrive, rest a moment, press. A press
## sent on the frame the pointer jumps from far away was sometimes lost
## (a tooltip or hover from the old spot still standing).
func _click(at: Vector2) -> void:
	await _mouse_move(at - Vector2(4, 0), at - Vector2(2, 0), false)
	await _mouse_move(at - Vector2(2, 0), at, false)
	await _tick(2)
	await _mouse_button(at, true)
	await _mouse_button(at, false)


func _mouse_move(from: Vector2, to: Vector2, held: bool) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = _screen(to)
	ev.global_position = ev.position
	ev.relative = _screen(to) - _screen(from)
	ev.velocity = ev.relative * 60.0
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(ev)
	await _tick(1)


func _mouse_button(at: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	ev.position = _screen(at)
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	await _tick(2)


## A point on `card`'s own top-left part (a fanned hand card's right part
## lies under its neighbour).
func _card_grip_point(card: Control) -> Vector2:
	return card.get_global_transform() * Vector2(card.size.x * 0.12, card.size.y * 0.3)


func _drag_press(card: Control) -> Vector2:
	var at := _card_grip_point(card)
	await _mouse_move(at - Vector2(8.0, 0.0), at, false)
	at = _card_grip_point(card)
	await _mouse_button(at, true)
	return at


func _drag_drop(from: Vector2, target: Control) -> void:
	var to: Vector2 = target.get_global_rect().get_center()
	var last := from
	for i in range(1, 7):
		var at: Vector2 = from.lerp(to, i / 6.0)
		await _mouse_move(last, at, true)
		last = at
	await _tick(2)
	await _mouse_button(to, false)
	await _tick(2)


func _press_physical(button_index: JoyButton) -> void:
	var down := InputEventJoypadButton.new()
	down.button_index = button_index
	down.pressed = true
	Input.parse_input_event(down)
	await _tick(3)
	var release := InputEventJoypadButton.new()
	release.button_index = button_index
	release.pressed = false
	Input.parse_input_event(release)
	await _tick(3)


## Pull and release an analog trigger (`JOY_AXIS_TRIGGER_LEFT` / `_RIGHT`):
## GamepadInput turns the deadzone crossings into its logical action.
func _press_trigger(axis: JoyAxis) -> void:
	for value: float in [1.0, 0.0]:
		var motion := InputEventJoypadMotion.new()
		motion.axis = axis
		motion.axis_value = value
		Input.parse_input_event(motion)
		await _tick(3)


func _shot(shot_name: String) -> void:
	var dir := OS.get_environment("VERIFY_SHOT_DIR")
	if dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await _tick(2)
	var prefix := ("mobile_" if GameSettings.use_mobile_layout else "") + ("pad_" if _pad else "") \
			+ (OS.get_environment("LESSON_TEST_LOCALE") + "_" if OS.has_environment("LESSON_TEST_LOCALE") else "")
	get_viewport().get_texture().get_image().save_png(dir.path_join(prefix + shot_name + ".png"))


func _check(ok: bool, msg: String) -> void:
	if ok or _failed:
		return
	_failed = true
	push_error("%s FAIL: %s" % [_test_name, msg])
	print("%s FAIL: %s" % [_test_name, msg])
	_finish(1)


func _finish(code: int) -> void:
	SettingsOverride.restore(_settings)
	TranslationServer.set_locale(_locale_before)
	if is_instance_valid(_scene):
		_scene.queue_free()
		_scene = null
	# Let the click / draw SFX finish so their playbacks don't count as leaks.
	await get_tree().create_timer(1.0).timeout
	get_tree().quit(code)
