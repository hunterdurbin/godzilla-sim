extends "res://tests/ui/lesson_ui_driver.gd"

## The lesson on the real board (hunterdurbin/godzilla-sim-issue-tracker#190):
## the fixture lesson (tests/fixtures/lessons/every_step_kind.json) played
## end to end through LessonScene with real pointer and joypad events.
##   - Dialog Back / Next (buttons, pad A / B) and the step counter.
##   - Normal, bold and italic text are drawn at one size in the dialog and
##     on the complete screen (hunterdurbin/godzilla-sim-issue-tracker#459).
##   - The LessonPolicy narrows the board (only the step's button lit).
##   - The pulse rule (maintainer decision, option (a)): a refused click, a
##     refused drag and an off-target pad A each pulse the dialog once; the
##     allowed gesture (button, card, zone) pulses nothing.
##   - Completion: the "Lesson complete" panel, never the end-game panel.
##   - Restart (back to step 1 on a fresh board) and Exit (board freed).
##
## Leak check (Exit, Restart and completion all run): no "Leaked instance"
## line may appear, and the run prints "LESSON LAYER TEST: PASS":
##   tests/ui/run_ui_tests.sh <godot> LessonLayerTest
## Headful with screenshots: VERIFY_SHOT_DIR=<dir>; LESSON_TEST_MOBILE=1 for
## the mobile layout (in memory only).

const FIXTURE := "res://tests/fixtures/lessons/every_step_kind.json"
const SCENE := preload("res://scenes/tutorial/LessonScene.tscn")


func _ready() -> void:
	_test_name = "LESSON LAYER TEST"
	_setup_input()
	await _tick(2)
	_scene = SCENE.instantiate()
	get_tree().root.add_child(_scene)
	_check(_scene.start(FIXTURE, 5, 16), "the lesson did not start")
	await _tick(30)
	_text_sizes()
	await _explain_steps()
	await _action_step_pulses()
	await _play_to_completion()
	await _restart_and_exit()
	print("LESSON LAYER TEST: PASS")
	_finish(0)


# --- Text styles ---

## The size and weight each style's text is drawn with, measured on the text
## itself: a style whose size is not set falls back to the theme's.
func _text_sizes() -> void:
	for text: RichTextLabel in [_scene.layer._body, _scene.layer._recap]:
		var before := text.text
		var wrap_mode := text.autowrap_mode
		text.autowrap_mode = TextServer.AUTOWRAP_OFF # one line, whatever the panel's width
		for sample: String in ["your own", "あなた自身の"]:
			text.text = sample
			var height := text.get_content_height()
			var width := text.get_content_width()
			for tag: String in ["b", "i", "bi"]:
				var open := "[b][i]" if tag == "bi" else "[%s]" % tag
				var close := "[/i][/b]" if tag == "bi" else "[/%s]" % tag
				text.text = open + sample + close
				_check(text.get_content_height() == height,
						"[%s]%s is %d high, normal text is %d" % [tag, sample, text.get_content_height(), height])
				# Bold strokes may add a little to the width; a smaller font
				# takes far more away.
				_check(absf(text.get_content_width() - width) <= width * 0.05,
						"[%s]%s is %d wide, normal text is %d" % [tag, sample, text.get_content_width(), width])
		text.text = before
		text.autowrap_mode = wrap_mode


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
	_check(layer.shows_enlarged_card(), "step 2 shows the enlarged card")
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
	var cursor: Control = board.nav.cursor_control()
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
	var last := _scene.board.hand_for(0).managed_cards[-1] as Control
	await _drag_drop(from, last)
	_check(layer.pulse_count == pulses, "a reorder drag pulsed")
	await _settle_pulse()
	# A click on a hand card the step does not name pulses (on release).
	# The fan's last card is drawn on top: its right part is its own.
	var cards: Array = _scene.board.hand_for(0).managed_cards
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
		await _click(_card_grip_point(super_x))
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
		await _click(_card_grip_point(heat_ray))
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
	# The fresh board's pad navigation pushes its focus context while it
	# mounts: the explain step must still own the pad above it.
	_check(GamepadHelper.is_top_context(_scene.layer), "after Restart the board kept the pad on an explain step")
	await _press_physical(JOY_BUTTON_A)
	_check(_step() == 2, "after Restart pad A -> step 2: %d" % _step())
	# Restart from an explain step (not the complete screen) too.
	_scene.board.lesson_restart_requested.emit()
	await _tick(10)
	_check(_step() == 1, "second Restart -> step 1: %d" % _step())
	await _press_physical(JOY_BUTTON_A)
	_check(_step() == 2, "Restart from an explain step, then pad A -> step 2: %d" % _step())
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

func _other_hand_card(not_id: String) -> Control:
	for card: Control in _scene.board.hand_for(0).managed_cards:
		if CardUtils.base_id(card.card_data) != not_id:
			return card
	return null
