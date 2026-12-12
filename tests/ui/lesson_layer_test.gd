extends Node

## The lesson on the real board (hunterdurbin/godzilla-sim-issue-tracker#190):
## the fixture lesson (tests/fixtures/lessons/every_step_kind.json) played
## end to end through LessonScene with real pointer and joypad events.
##   - Dialog Back / Next (buttons, pad A / B) and the step counter.
##   - The LessonPolicy narrows the board (only the step's button lit).
##   - The pulse rule (maintainer decision, option (a)): a refused click, a
##     refused drag and an off-target pad A each pulse the dialog once; the
##     allowed gesture (button, card, zone) pulses nothing.
##   - Completion: the "Lesson complete" panel, never the end-game panel.
##   - Restart (back to step 1 on a fresh board) and Exit (board freed).
##
## Leak check (Exit, Restart and completion all run): no "Leaked instance"
## line may appear, and the run prints "LESSON LAYER TEST: PASS":
##   godot --headless --verbose --path . res://tests/ui/LessonLayerTest.tscn
## Headful with screenshots: VERIFY_SHOT_DIR=<dir>; LESSON_TEST_MOBILE=1 for
## the mobile layout (in memory only).

const FIXTURE := "res://tests/fixtures/lessons/every_step_kind.json"
const SCENE := preload("res://scenes/tutorial/LessonScene.tscn")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

var _scene: LessonScene
var _mobile_before: bool = false
## LESSON_TEST_INPUT=pad plays the steps with the controller.
var _pad: bool = OS.get_environment("LESSON_TEST_INPUT") == "pad"


func _ready() -> void:
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings (in memory)
	_mobile_before = GameSettings.use_mobile_layout
	GameSettings.use_mobile_layout = OS.get_environment("LESSON_TEST_MOBILE") == "1"
	await _tick(2)
	_scene = SCENE.instantiate()
	get_tree().root.add_child(_scene)
	_check(_scene.start(FIXTURE, 5, 16), "the lesson did not start")
	await _tick(30)
	await _explain_steps()
	await _action_step_pulses()
	await _play_to_completion()
	await _restart_and_exit()
	print("LESSON LAYER TEST: PASS")
	_finish(0)


# --- Explain steps: dialog, Back / Next, pad A / B ---

func _explain_steps() -> void:
	var layer := _scene.layer
	_check(_step() == 1, "starts at step 1")
	_check(layer.dialog.visible and layer.next_button.visible and not layer.next_button.disabled, "step 1: Next")
	_check(layer.back_button.disabled, "step 1: no Back")
	_check(GamepadHelper.is_top_context(layer), "explain step: the layer is the pad context")
	_check(_scene.board.btn_play_battle.disabled and _scene.board.btn_end_main.disabled,
			"explain step: the board offers no action")
	await _shot("01_explain_spotlight")
	# A refused game action (a disabled button still runs its handler when
	# pressed by code: the router refuses it) pulses the dialog.
	var pulses := layer.pulse_count
	_scene.board.btn_play_battle.pressed.emit()
	await _tick(2)
	_check(layer.pulse_count == pulses + 1, "a refused intent did not pulse")
	await _settle_pulse()

	await _click(layer.next_button.get_global_rect().get_center())
	_check(_step() == 2, "Next (click) -> step 2: %d" % _step())
	_check(layer._callouts.has_card(), "step 2 shows the enlarged card")
	await _tick(3)
	await _shot("02_card_callouts")
	await _click(layer.back_button.get_global_rect().get_center())
	_check(_step() == 1, "Back (click) -> step 1")

	# Controller: A = Next (once per press: its ui_accept twin is
	# ignored), B = Back.
	await _press_physical(JOY_BUTTON_A)
	_check(_step() == 2, "pad A -> step 2 (once, not twice): %d" % _step())
	await _press_physical(JOY_BUTTON_B)
	_check(_step() == 1, "pad B -> step 1: %d" % _step())
	await _press_physical(JOY_BUTTON_A)
	await _press_physical(JOY_BUTTON_A)
	_check(_step() == 3, "pad A, A -> step 3: %d" % _step())
	_check(not GamepadHelper.is_top_context(layer), "action step: the board has the pad")


# --- The action step: the pulse rule ---

func _action_step_pulses() -> void:
	var layer := _scene.layer
	var board := _scene.board
	_check(not layer.next_button.visible, "an action step has no Next")
	_check(not board.btn_play_battle.disabled, "Play Battle lit")
	_check(board.btn_gain_rage.disabled and board.btn_end_main.disabled, "other actions narrowed")
	await _shot("03_action_step_pad")

	# Pad A off the step's targets: the cursor moved from its landing (P1
	# zone 2, the step's zone) onto P1's empty zone 3.
	var pulses := layer.pulse_count
	await _press_physical(JOY_BUTTON_DPAD_RIGHT)
	var cursor: Control = board.pad_cursor_control()
	_check(cursor == board.board_targets.control_of("P1.Zone3"), "pad cursor on P1 zone 3: %s" % cursor)
	await _press_physical(JOY_BUTTON_A)
	_check(layer.pulse_count == pulses + 1, "pad A on a narrowed control did not pulse")
	await _settle_pulse()

	# Back to the pointer.
	await _mouse_move(Vector2(5, 5), Vector2(640, 360), false)
	# A click off the targets: an empty zone the dialog does not cover.
	pulses = layer.pulse_count
	var off_target := Vector2.ZERO
	for zone_name in ["P1.Zone3", "P1.Zone4", "P2.Zone3", "P2.Zone2"]:
		var at := board.board_targets.rect_of(zone_name).get_center()
		if not layer.dialog.get_global_rect().has_point(at):
			off_target = at
			break
	_check(off_target != Vector2.ZERO, "no empty zone outside the dialog")
	await _click(off_target)
	_check(layer.pulse_count == pulses + 1, "a click off the targets did not pulse")
	await _shot("04_refused_click_pulse")
	await _settle_pulse()
	# A click on the dialog never pulses.
	pulses = layer.pulse_count
	await _click(layer.dialog.get_global_rect().position + Vector2(20, 20))
	_check(layer.pulse_count == pulses, "a click on the dialog pulsed")
	# A refused drag: another hand card dragged onto zone 2 (one pulse for
	# the press and the refused pickup together).
	var other := _other_hand_card("ESD02-009")
	var from := await _drag_press(other)
	await _drag_drop(from, board.board_targets.control_of("P1.Zone2"))
	_check(layer.pulse_count == pulses + 1, "a refused drag pulsed %d times" % (layer.pulse_count - pulses))
	_check(_step() == 3, "the refused drag played a card")
	await _settle_pulse()
	# A drag that ends in the hand reorders it (hand sort is looking): no pulse.
	pulses = layer.pulse_count
	other = _other_hand_card("ESD02-009")
	from = await _drag_press(other)
	var last := _scene.board.player1_hand.managed_cards[-1] as Control
	await _drag_drop(from, last)
	_check(layer.pulse_count == pulses, "a reorder drag pulsed")
	await _settle_pulse()
	# A click on a hand card the step does not name pulses (on release).
	# The fan's last card is drawn on top: its right part is its own.
	var cards: Array = _scene.board.player1_hand.managed_cards
	other = cards[-1] if CardUtils.base_id(cards[-1].card_data) != "ESD02-009" else cards[-2]
	var click_at: Vector2 = other.get_global_transform() * Vector2(other.size.x * (0.8 if other == cards[-1] else 0.12), other.size.y * 0.3)
	await _click(click_at)
	_check(layer.pulse_count == pulses + 1, "a click on another hand card did not pulse")
	await _settle_pulse()

	# The allowed gesture pulses nothing: Play Battle, Super-X, zone 2.
	pulses = layer.pulse_count
	var super_x := board.board_targets.control_of("card ESD02-009 @ Player1Hand")
	if _pad:
		# A on Super-X in the hand plays it (Play Battle + the card); the
		# zone prompt's cursor then lands on the one zone offered.
		await _pad_to(super_x)
		await _press_physical(JOY_BUTTON_A)
		await _shot("05_zone_offer")
		await _pad_to(board.board_targets.control_of("P1.Zone2"))
		await _press_physical(JOY_BUTTON_A)
	else:
		await _press_named("ActionPanel/Row1/PlayBattle")
		await _click(super_x.get_global_transform() * Vector2(super_x.size.x * 0.12, super_x.size.y * 0.3))
		await _shot("05_zone_offer")
		await _click(board.board_targets.rect_of("P1.Zone2").get_center())
	await _tick(5)
	_check(_step() == 4, "Super-X into zone 2 did not pass step 3: %d" % _step())
	_check(layer.pulse_count == pulses, "the allowed gesture pulsed")


# --- Steps 4-11 ---

func _play_to_completion() -> void:
	var layer := _scene.layer
	var board := _scene.board
	await _next()
	_check(_step() == 5, "step 5")
	if _pad:
		await _press_physical(JOY_BUTTON_X) # End Main
	else:
		await _press_named("ActionPanel/Row2/EndMain")
	await _tick(3)
	if board.btn_confirm.visible and not board.btn_confirm.disabled: # the pass confirmation
		if _pad:
			await _press_physical(JOY_BUTTON_X)
		else:
			await _click(board.btn_confirm.get_global_rect().get_center())
	await _until(func() -> bool: return _step() == 6 and _scene.runner.can_next(), "step 6 ready")
	await _shot("06_wait_counter_check")
	for n in [7, 8, 9]:
		await _until(func() -> bool: return _scene.runner.can_next(), "Next on step %d" % (n - 1))
		await _next()
		_check(_step() == n, "step %d: %d" % [n, _step()])
	# Step 9: answer the 【Enter】 discard with Heat Ray (ESD01-016).
	await _until(func() -> bool: return board.board_targets.control_of("card ESD01-016 @ Player1Hand") != null \
			and board.btn_confirm.visible, "the discard prompt")
	await _shot("07_answer_step")
	var heat_ray := board.board_targets.control_of("card ESD01-016 @ Player1Hand")
	if _pad:
		await _pad_to(heat_ray)
		await _press_physical(JOY_BUTTON_A)
		await _press_physical(JOY_BUTTON_X) # Confirm
	else:
		await _click(heat_ray.get_global_transform() * Vector2(heat_ray.size.x * 0.12, heat_ray.size.y * 0.3))
		await _click(board.btn_confirm.get_global_rect().get_center())
	await _until(func() -> bool: return _step() == 10 and _scene.runner.can_next(), "step 10 ready")
	await _next()
	await _until(func() -> bool: return _scene.runner.is_complete(), "completion")
	await _tick(3)
	_check(layer.complete_panel.visible and not layer.dialog.visible, "Lesson complete shown")
	_check(not board.end_game_panel.visible, "the end-game panel showed in a lesson")
	await _shot("08_lesson_complete")


func _restart_and_exit() -> void:
	var old_board := _scene.board
	_scene.board.lesson_restart_requested.emit()
	await _tick(10)
	_check(_scene.board != old_board and is_instance_valid(_scene.board), "Restart mounted a fresh board")
	_check(not is_instance_valid(old_board) or not old_board.is_inside_tree(), "the old board stayed")
	_check(_step() == 1 and _scene.layer.dialog.visible and not _scene.layer.complete_panel.visible,
			"Restart -> step 1")
	# Exit on the dialog: the scene tears the lesson down and says so (with
	# nothing connected it would return to the main menu).
	var exited: Array[bool] = []
	_scene.exit_requested.connect(func() -> void: exited.append(true))
	await _tick(5)
	await _click(_scene.layer.exit_button.get_global_rect().get_center())
	await _tick(3)
	_check(exited == [true], "Exit did not emit exit_requested")
	_check(_scene.board == null and _scene.runner.turn_manager == null, "Exit freed the match")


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
func _pad_to(target: Control) -> void:
	for i in range(30):
		var cursor: Control = _scene.board.pad_cursor_control()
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
		await _press_physical(button)
	_check(false, "the pad cursor never reached %s (on %s)" % [target, _scene.board.pad_cursor_control()])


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


func _other_hand_card(not_id: String) -> Control:
	for card: Control in _scene.board.player1_hand.managed_cards:
		if CardUtils.base_id(card.card_data) != not_id:
			return card
	return null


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


func _screen(canvas_pos: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * canvas_pos


func _click(at: Vector2) -> void:
	await _mouse_move(at - Vector2(2, 0), at, false)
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


func _drag_press(card: Control) -> Vector2:
	var at: Vector2 = card.get_global_transform() * Vector2(card.size.x * 0.12, card.size.y * 0.3)
	await _mouse_move(at - Vector2(8.0, 0.0), at, false)
	at = card.get_global_transform() * Vector2(card.size.x * 0.12, card.size.y * 0.3)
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


func _shot(shot_name: String) -> void:
	var dir := OS.get_environment("VERIFY_SHOT_DIR")
	if dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await _tick(2)
	var prefix := ("mobile_" if GameSettings.use_mobile_layout else "") + ("pad_" if _pad else "")
	get_viewport().get_texture().get_image().save_png(dir.path_join(prefix + shot_name + ".png"))


func _check(ok: bool, msg: String) -> void:
	if ok:
		return
	push_error("LESSON LAYER TEST FAIL: " + msg)
	print("LESSON LAYER TEST FAIL: " + msg)
	_finish(1)


func _finish(code: int) -> void:
	GameSettings.use_mobile_layout = _mobile_before
	if is_instance_valid(_scene):
		_scene.queue_free()
		_scene = null
	# Let the click / draw SFX finish so their playbacks don't count as leaks.
	await get_tree().create_timer(1.0).timeout
	get_tree().quit(code)
