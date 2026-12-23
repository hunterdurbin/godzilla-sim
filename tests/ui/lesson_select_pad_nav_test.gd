extends Node

## Lesson select with the controller only
## (hunterdurbin/godzilla-sim-issue-tracker#159;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 9, 10, 12, 22, 23),
## driven by PHYSICAL joypad events (the full GamepadInput chain). The
## course is a test registry: the fixture lesson
## (tests/fixtures/lessons/every_step_kind.json) as lessons 1 and 3, a
## lesson whose file has not landed as lesson 2; progress goes to a
## throwaway file (never the player's).
##   - The pointer->gamepad flip lands on lesson 1 without starting it; the
##     dpad walks the list (the missing lesson takes focus but is disabled,
##     "Coming soon"; A on it starts nothing); ←/→ cross the two columns,
##     Back sits below them.
##   - A on lesson 1 hosts it on the real board ("Lesson 1 of 3"); played to
##     its goal with the pad, the checkmark is saved; Lesson complete offers
##     Continue, and A on it skips the missing lesson to lesson 3 (the last:
##     no Continue).
##   - Exit partway returns to lesson select with focus on that lesson:
##     lesson 1 shows its checkmark, lesson 3 none, and a reload agrees.
##
## Run (prints LESSON_SELECT_PAD_NAV_TEST_PASS):
##   tests/ui/run_ui_tests.sh <godot> LessonSelectPadNavTest
## Leak check (off in the runner): the scene headless with --verbose; no
## "Leaked instance" line. Headful shots:
## VERIFY_SHOT_DIR=<dir>; LESSON_TEST_MOBILE=1 for the mobile layout.

const FIXTURE := "res://tests/fixtures/lessons/every_step_kind.json"
const SELECT_SCENE := preload("res://scenes/tutorial/LessonSelect.tscn")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

var _select: LessonSelect
var _progress_path := "user://test_lesson_select_progress.cfg"
var _mobile_before: bool = false
var _saves_disabled_before: bool = false
## A check failed: the run is ending, so the helpers stop driving.
var _failed: bool = false


func _ready() -> void:
	# Card flights Off (hunterdurbin/godzilla-sim-issue-tracker#300): an
	# input sent mid-flight is held by BoardInputRouter, so the driver must
	# not race the queue (LessonUIDriver does the same).
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings (in memory)
	_mobile_before = GameSettings.use_mobile_layout
	_saves_disabled_before = GameSettings.saves_disabled
	# The layout override is in memory only: no save during the run may
	# persist it (hunterdurbin/godzilla-sim-issue-tracker#314).
	GameSettings.saves_disabled = true
	GameSettings.use_mobile_layout = OS.get_environment("LESSON_TEST_MOBILE") == "1"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_progress_path))
	await _tick(2)
	_select = SELECT_SCENE.instantiate()
	_select.lessons = [
		{"id": "test_first", "title": "STR_TUTORIAL_L01_TITLE", "path": FIXTURE},
		{"id": "test_missing", "title": "STR_TUTORIAL_L02_TITLE", "path": "res://lessons/no_such_lesson.json"},
		{"id": "test_last", "title": "STR_TUTORIAL_L03_TITLE", "path": FIXTURE},
	]
	_select.progress = LessonProgress.new(_progress_path)
	get_tree().root.add_child(_select)
	await _tick(5)
	await _browse()
	await _play_first_and_continue()
	await _exit_last()
	print("LESSON_SELECT_PAD_NAV_TEST_PASS")
	_finish(0)


func _browse() -> void:
	_check(_select.rows.size() == 3, "three rows: %d" % _select.rows.size())
	_check(not _select.rows[0].disabled and _select.rows[1].disabled and not _select.rows[2].disabled,
			"only the missing lesson is disabled")
	_check(_select.status_text(1) == "STR_TUTORIAL_COMING_SOON", "the missing lesson says Coming soon")
	for i in range(3):
		_check(not _select.is_checked(i), "nothing completed yet (%d)" % i)
	await _shot("01_select_pointer")

	await _press(JOY_BUTTON_A) # flips to the pad; must not start a lesson
	_check(GamepadHelper.is_using_gamepad(), "joypad press did not enter gamepad mode")
	await _tick(2)
	_check(_select.lesson_scene == null, "the mode-flipping press started a lesson")
	_check(_select.rows[0].has_focus(), "focus did not land on lesson 1: %s" % get_viewport().gui_get_focus_owner())
	await _shot("02_select_pad")

	await _press(JOY_BUTTON_DPAD_DOWN)
	_check(_select.rows[1].has_focus(), "dpad down did not reach lesson 2")
	await _press(JOY_BUTTON_A)
	await _tick(3)
	_check(_select.lesson_scene == null, "A on a lesson that has not landed started it")
	# Two columns (lessons 1-2 | 3): → keeps the line, clamped to the end;
	# ↓ off a column's last row is Back, ↑ from Back its first column's last.
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_check(_select.rows[2].has_focus(), "dpad right from lesson 2 did not reach lesson 3: %s" \
			% get_viewport().gui_get_focus_owner())
	await _press(JOY_BUTTON_DPAD_LEFT)
	_check(_select.rows[0].has_focus(), "dpad left from lesson 3 did not reach lesson 1")
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_DPAD_DOWN)
	_check(_select.back_button.has_focus(), "dpad down past lesson 2 did not reach Back")
	await _press(JOY_BUTTON_DPAD_UP)
	await _press(JOY_BUTTON_DPAD_UP)
	_check(_select.rows[0].has_focus(), "dpad up from Back did not walk back to lesson 1")


func _play_first_and_continue() -> void:
	await _press(JOY_BUTTON_A)
	await _until(func() -> bool: return _select.lesson_scene != null and _select.lesson_scene.board != null,
			"lesson 1 hosted")
	await _tick(30)
	var scene := _select.lesson_scene
	_check(not _select.screen.visible, "lesson select stayed visible over the board")
	_check(scene.layer.lesson_number == 1 and scene.layer.lesson_count == 3, "Lesson 1 of 3")
	_check(scene.layer.has_next, "lesson 1 has a next lesson")
	await _shot("03_lesson_1")
	await _play_fixture_with_pad(scene)
	_check(_select.progress.is_completed("test_first"), "completion was not recorded")
	_check(LessonProgress.new(_progress_path).is_completed("test_first"), "completion was not saved")
	_check(scene.layer.continue_button.visible, "Continue missing on lesson 1")
	await _shot("04_lesson_complete")

	var first_id := scene.get_instance_id() # lesson 1's scene is freed: never capture it
	await _press(JOY_BUTTON_A) # Continue has the focus
	await _until(func() -> bool: return _select.lesson_scene != null \
			and _select.lesson_scene.get_instance_id() != first_id \
			and _select.lesson_scene.board != null, "lesson 3 hosted")
	await _tick(30)
	scene = _select.lesson_scene
	_check(scene.layer.lesson_number == 3, "Continue skipped the missing lesson: %d" % scene.layer.lesson_number)
	_check(not scene.layer.has_next, "the last lesson offers Continue")
	_check(not _select.screen.visible, "lesson select showed between lessons")


func _exit_last() -> void:
	var scene := _select.lesson_scene
	await _click(scene.layer.exit_button.get_global_rect().get_center())
	await _until(func() -> bool: return _select.lesson_scene == null and _select.screen.visible,
			"back on lesson select")
	await _tick(5)
	_check(NetworkManager.mode != NetworkManager.Mode.LESSON, "the lesson mode outlived the lesson")
	_check(_select.is_checked(0), "lesson 1 shows no checkmark")
	_check(not _select.is_checked(2), "exiting lesson 3 partway checked it")
	var reloaded := LessonProgress.new(_progress_path)
	_check(reloaded.is_completed("test_first") and not reloaded.is_completed("test_last"),
			"the saved progress does not match")
	# Back on the pad: focus returns to the lesson just left (the flipping
	# press only lands the focus).
	await _press(JOY_BUTTON_DPAD_UP)
	await _tick(2)
	_check(_select.rows[2].has_focus(),
			"focus did not return to the lesson just left: %s" % get_viewport().gui_get_focus_owner())
	await _shot("05_select_checkmark")


## Steps 1-11 of the fixture with the controller (LessonLayerTest's pad path).
func _play_fixture_with_pad(scene: LessonScene) -> void:
	var board := scene.board
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_A)
	_check(_step(scene) == 3, "pad A, A -> step 3: %d" % _step(scene))
	await _pad_to(board, board.board_targets.control_of("card ESD02-009 @ Player1Hand"))
	await _press(JOY_BUTTON_A)
	await _pad_to(board, board.board_targets.control_of("P1.Zone2"))
	await _press(JOY_BUTTON_A)
	await _tick(5)
	_check(_step(scene) == 4, "Super-X into zone 2 did not pass step 3: %d" % _step(scene))
	await _press(JOY_BUTTON_A)
	_check(_step(scene) == 5, "step 5")
	await _press(JOY_BUTTON_X) # End Main
	await _tick(3)
	if board.btn_confirm.visible and not board.btn_confirm.disabled:
		await _press(JOY_BUTTON_X)
	await _until(func() -> bool: return _step(scene) == 6 and scene.runner.can_next(), "step 6 ready")
	for n in [7, 8, 9]:
		await _until(func() -> bool: return scene.runner.can_next(), "Next on step %d" % (n - 1))
		await _press(JOY_BUTTON_A)
		_check(_step(scene) == n, "step %d: %d" % [n, _step(scene)])
	await _until(func() -> bool: return board.board_targets.control_of("card ESD01-016 @ Player1Hand") != null \
			and board.btn_confirm.visible, "the discard prompt")
	await _pad_to(board, board.board_targets.control_of("card ESD01-016 @ Player1Hand"))
	await _press(JOY_BUTTON_A)
	await _press(JOY_BUTTON_X) # Confirm
	await _until(func() -> bool: return _step(scene) == 10 and scene.runner.can_next(), "step 10 ready")
	await _press(JOY_BUTTON_A)
	await _until(func() -> bool: return scene.runner.is_complete(), "completion")
	await _tick(3)
	_check(scene.layer.complete_panel.visible, "Lesson complete shown")


# --- Helpers ---

func _step(scene: LessonScene) -> int:
	return scene.runner.current_index() + 1


## Walk the board's pad cursor onto `target` (LessonLayerTest's `_pad_to`).
func _pad_to(board: GameBoard, target: Control) -> void:
	for i in range(30):
		var cursor: Control = board.nav.cursor_control()
		if cursor == target:
			return
		var to := PlayerBoardScript.drawn_rect(target).abs().get_center()
		var from := PlayerBoardScript.drawn_rect(cursor).abs().get_center() if cursor else to + Vector2(0, -1)
		var d := to - from
		var button := JOY_BUTTON_DPAD_DOWN
		if absf(d.y) > 30.0:
			button = JOY_BUTTON_DPAD_DOWN if d.y > 0 else JOY_BUTTON_DPAD_UP
		else:
			button = JOY_BUTTON_DPAD_RIGHT if d.x > 0 else JOY_BUTTON_DPAD_LEFT
		await _press(button)
	_check(false, "the pad cursor never reached %s (on %s)" % [target, board.nav.cursor_control()])


func _press(button_index: JoyButton) -> void:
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


## A left click at canvas point `at` (moved there first: back to the pointer).
func _click(at: Vector2) -> void:
	var screen_at := get_viewport().get_final_transform() * at
	var move := InputEventMouseMotion.new()
	move.position = screen_at
	move.global_position = screen_at
	move.relative = Vector2(2, 0)
	Input.parse_input_event(move)
	await _tick(1)
	for pressed: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		ev.position = screen_at
		ev.global_position = screen_at
		Input.parse_input_event(ev)
		await _tick(2)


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


func _shot(shot_name: String) -> void:
	var dir := OS.get_environment("VERIFY_SHOT_DIR")
	if dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await _tick(2)
	var prefix := "mobile_" if GameSettings.use_mobile_layout else ""
	get_viewport().get_texture().get_image().save_png(dir.path_join(prefix + "select_" + shot_name + ".png"))


func _check(ok: bool, msg: String) -> void:
	if ok or _failed:
		return
	_failed = true
	push_error("LESSON SELECT PAD NAV TEST FAIL: " + msg)
	print("LESSON SELECT PAD NAV TEST FAIL: " + msg)
	_finish(1)


func _finish(code: int) -> void:
	GameSettings.use_mobile_layout = _mobile_before
	GameSettings.saves_disabled = _saves_disabled_before
	if is_instance_valid(_select):
		_select.queue_free()
		_select = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_progress_path))
	await get_tree().create_timer(1.0).timeout
	get_tree().quit(code)
