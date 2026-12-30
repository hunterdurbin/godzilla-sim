extends Node

## The board's Sound and Music buttons step once per press
## (hunterdurbin/godzilla-sim-issue-tracker#471), with real input events:
##   - desktop: the controller's A and a left click step one notch up, a
##     double click two, a right click one down; the label follows;
##   - mobile: A and a left click on the "..." menu's rows step one up.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> VolumeButtonsTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const START := 2

var _failures: Array[String] = []
var _board: GameBoard


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map()
	var settings := SettingsOverride.enter_memory_only()
	var sound := GameSettings.sound_volume
	var music := GameSettings.music_volume

	await _boot(false)
	await _check_desktop()
	await _close()
	await _boot(true)
	await _check_mobile()
	await _close()

	GameSettings.sound_volume = sound
	GameSettings.music_volume = music
	SettingsOverride.restore(settings)
	for failure in _failures:
		printerr("VOLUME_BUTTONS_TEST_FAIL: " + failure)
	if _failures.is_empty():
		print("VOLUME_BUTTONS_TEST_PASS")
	AppQuit.quit(get_tree(), 0 if _failures.is_empty() else 1)


func _check_desktop() -> void:
	var nav: GamepadBoardNav = _board.nav
	var sound: Button = _board.btn_sound_toggle
	var music: Button = _board.btn_music_toggle
	await _press_pad(JOY_BUTTON_A) # wakes the controller cursor only
	nav.place_cursor("sys_sound")
	_reset()
	await _press_pad(JOY_BUTTON_A)
	_expect("desktop Sound, A", 1, 0)
	await _press_pad(JOY_BUTTON_A)
	_expect("desktop Sound, A twice", 2, 0)
	_expect_label(sound, _board.system_menu.sound_label())
	await _press_pad(JOY_BUTTON_DPAD_DOWN)
	_reset()
	await _press_pad(JOY_BUTTON_A)
	_expect("desktop Music, A", 0, 1)
	await _press_pad(JOY_BUTTON_A)
	_expect("desktop Music, A twice", 0, 2)
	_expect_label(music, _board.system_menu.music_label())

	for button: Button in [sound, music]:
		var is_sound := button == sound
		_reset()
		await _click(button, MOUSE_BUTTON_LEFT)
		_expect("desktop %s, left click" % button.name, int(is_sound), int(not is_sound))
		_reset()
		await _click(button, MOUSE_BUTTON_LEFT)
		await _click(button, MOUSE_BUTTON_LEFT, true)
		_expect("desktop %s, double click" % button.name, 2 * int(is_sound), 2 * int(not is_sound))
		_reset()
		await _click(button, MOUSE_BUTTON_RIGHT)
		_expect("desktop %s, right click" % button.name, -int(is_sound), -int(not is_sound))
		_expect_label(button, _board.system_menu.sound_label() if is_sound else _board.system_menu.music_label())


func _check_mobile() -> void:
	var mobile: MobileLayout = _board.mobile
	mobile.menu_button().pressed.emit()
	await _tick(3)
	for row: Button in [mobile._mobile_sound_button, mobile._mobile_music_button]:
		var is_sound := row == mobile._mobile_sound_button
		var what := "mobile %s row" % ("Sound" if is_sound else "Music")
		_reset()
		await _click(row, MOUSE_BUTTON_LEFT)
		_expect(what + ", left click", int(is_sound), int(not is_sound))
		await _press_pad(JOY_BUTTON_DPAD_DOWN) # back to the controller
		row.grab_focus()
		_reset()
		await _press_pad(JOY_BUTTON_A)
		_expect(what + ", A", int(is_sound), int(not is_sound))


func _boot(mobile: bool) -> void:
	GameSettings.use_mobile_layout = mobile
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	add_child(_board)
	await _tick(40)


func _close() -> void:
	_board.queue_free()
	await _tick(5)


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _reset() -> void:
	GameSettings.sound_volume = START
	GameSettings.music_volume = START


## How far the two volumes moved since `_reset`.
func _expect(what: String, sound: int, music: int) -> void:
	var got := [GameSettings.sound_volume - START, GameSettings.music_volume - START]
	if got != [sound, music]:
		_failures.append("%s: sound and music moved by %s, wanted %s" % [what, got, [sound, music]])


func _expect_label(button: Button, wanted: String) -> void:
	if button.text != wanted:
		_failures.append("%s reads '%s', wanted '%s'" % [button.name, button.text, wanted])


## One press and its release, through the whole GamepadInput chain.
func _press_pad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		Input.parse_input_event(event)
		await _tick(3)


func _click(on: Control, mouse_button: MouseButton, double: bool = false) -> void:
	# Window pixels, as the OS sends them (headless opens a tiny window).
	var at := get_viewport().get_final_transform() * on.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	Input.parse_input_event(motion)
	await _tick(1)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = mouse_button
		event.pressed = pressed
		event.double_click = double and pressed
		event.position = at
		event.global_position = at
		Input.parse_input_event(event)
		await _tick(2)
