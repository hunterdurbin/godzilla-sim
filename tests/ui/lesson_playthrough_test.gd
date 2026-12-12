extends "res://tests/ui/lesson_ui_driver.gd"

## A shipped lesson played end to end on the real board through
## LessonScene, step by step, with real pointer or joypad events
## (hunterdurbin/godzilla-sim-issue-tracker#165, the first lesson ticket;
## every "Lesson: <name>" ticket runs it on its own lesson file):
##   - every step: its text is translated, every spotlight name resolves to
##     a board control, a card step shows the enlarged card; a screenshot;
##   - explain steps: Back (where allowed) and Next, by click or pad B / A;
##   - action steps: every other action button is refused and pulses the
##     dialog, as does a click off the step's targets; then the step's one
##     game action, played the way a player would, passes it;
##   - the goal: Lesson complete (never the end-game panel), then leaving
##     it (Lessons by click, Continue by pad A) tears the match down.
##
##   godot --path . res://tests/ui/LessonPlaythroughTest.tscn
## Env: LESSON_PATH (default Lesson 05), LESSON_NUMBER (default 5),
## LESSON_TEST_INPUT=pad (controller) or =drag (the mouse, a card play
## dragged from the hand onto its zone), LESSON_TEST_MOBILE=1 (mobile layout),
## VERIFY_SHOT_DIR=<dir> (headful screenshots, one per step). Prints
## "LESSON PLAYTHROUGH TEST: PASS". Headless with --verbose it is also a
## leak check (no "Leaked instance" line).
##
## Supported game actions: PLAY_BATTLE, PLAY_STRATEGY, GAIN_RAGE,
## PLAY_MONSTER, PASS (End Main) and answering an engine choice put to the
## player (`_answer_choice`: the rank-up pick). A lesson that needs another
## (Invade, another choice) adds it to `_play_action` / `_answer_choice`
## (Invade, picked from the hand like Gain Rage, reuses `_play_hand_pick`).

const SCENE := preload("res://scenes/tutorial/LessonScene.tscn")
const DEFAULT_LESSON := "res://assets/tutorial/lessons/05_battle_card.json"
## The course length shown as "Lesson N of 16" (docs/tutorial/README.md
## § Lesson order); the lesson menu's registry owns it in the game.
const LESSON_COUNT := 16
## Strategy1 and Strategy2: Strategy3 stays hidden in lessons
## (docs/tutorial/README.md § Engine and board limits, 6).
const SHOWN_STRATEGY_ZONES := 2
var _lesson_path: String = OS.get_environment("LESSON_PATH")
## LESSON_TEST_INPUT=drag: card plays are dragged, not clicked.
var _drag: bool = OS.get_environment("LESSON_TEST_INPUT") == "drag"
## Refusals `_play_action` provokes on purpose (they pulse) before the
## allowed gesture.
var _provoked_pulses: int = 0


func _ready() -> void:
	_test_name = "LESSON PLAYTHROUGH TEST"
	_setup_input()
	if _lesson_path.is_empty():
		_lesson_path = DEFAULT_LESSON
	# Lesson files are named NN_<name>.json: NN is the course position.
	var number := int(OS.get_environment("LESSON_NUMBER")) if OS.has_environment("LESSON_NUMBER") \
			else int(_lesson_path.get_file().get_slice("_", 0))
	await _tick(2)
	_scene = SCENE.instantiate()
	get_tree().root.add_child(_scene)
	_check(_scene.start(_lesson_path, number, LESSON_COUNT), "the lesson did not start: %s" % _lesson_path)
	await _tick(30)
	var count := _scene.runner.step_count()
	for n in range(1, count + 1):
		await _until(func() -> bool: return _step() == n, "step %d" % n)
		var step := _scene.runner.current_step()
		if step.is_action():
			await _action_step(n, step)
		elif n < count:
			await _explain_step(n, step)
		else:
			await _goal_step(n, step)
	await _leave()
	print("%s: PASS" % _test_name)
	_finish(0)


# --- Steps ---

func _explain_step(n: int, step: LessonStep) -> void:
	await _until(func() -> bool: return _scene.runner.can_next(), "Next on step %d" % n)
	await _tick(5)
	_check_shown(n, step, step.spotlight + step.spotlight_after)
	await _shot("%02d_explain" % n)
	if _scene.runner.can_back():
		await _back()
		_check(_step() == n - 1, "Back on step %d -> %d" % [n, _step()])
		# The dialog re-lays out for the other step's text (its buttons
		# move): click Next where it is drawn now.
		await _tick(3)
		await _next()
		_check(_step() == n, "Next after Back -> step %d: %d" % [n, _step()])
	await _next()
	_check(_step() == n + 1, "Next on step %d -> %d" % [n, _step()])


func _action_step(n: int, step: LessonStep) -> void:
	var layer := _scene.layer
	var board := _scene.board
	await _tick(5)
	_check_shown(n, step, step.spotlight)
	_check(not layer.next_button.visible, "step %d: an action step has no Next" % n)
	await _shot("%02d_action" % n)
	# Every other action button is refused (pressed by code: a disabled
	# button still runs its handler and the router refuses its intent).
	var own: int = step.main_action_type() if step.names_main_action() else -1
	for action_type: int in CardEnums.ActionType.values():
		if action_type == own:
			continue
		var pulses := layer.pulse_count
		var button := board.board_targets.control_of(_button_of(action_type)) as BaseButton
		_check(button != null and button.disabled, "step %d: %s is not narrowed" % [n, _button_of(action_type)])
		button.pressed.emit()
		await _tick(3)
		_check(layer.pulse_count == pulses + 1, "step %d: %s did not pulse" % [n, _button_of(action_type)])
		_check(_step() == n, "step %d: %s passed the step" % [n, _button_of(action_type)])
		await _settle_pulse()
	# A click off the step's targets pulses too.
	# (Not while a board overlay is open: the step's prompt covers the
	# board and has the press, so there is no off-target point.)
	var off_target := _off_target_point(step)
	if off_target != Vector2.INF and not _pad and not board.any_overlay_open():
		var pulses := layer.pulse_count
		await _click(off_target)
		_check(layer.pulse_count == pulses + 1, "step %d: a click off the targets did not pulse" % n)
		await _settle_pulse()
	var pulses_before := layer.pulse_count
	_provoked_pulses = 0
	await _play_action(n, step)
	await _until(func() -> bool: return _step() > n, "step %d to pass on its game action" % n)
	_check(layer.pulse_count == pulses_before + _provoked_pulses, "step %d: the allowed gesture pulsed" % n)


func _goal_step(n: int, step: LessonStep) -> void:
	await _until(func() -> bool: return _scene.runner.is_complete(), "completion")
	await _tick(10)
	_check_shown(n, step, step.spotlight)
	var layer := _scene.layer
	_check(layer.complete_panel.visible and not layer.dialog.visible, "Lesson complete shown")
	_check(not _scene.board.end_game_panel.visible, "the end-game panel showed in a lesson")
	await _shot("%02d_goal_complete" % n)


## Leave from the Lesson complete screen: Lessons by click, or pad A on
## the screen's focused button (Continue).
func _leave() -> void:
	var left: Array[String] = []
	_scene.lessons_requested.connect(func() -> void: left.append("lessons"))
	_scene.continue_requested.connect(func() -> void: left.append("continue"))
	if _pad:
		await _press_physical(JOY_BUTTON_A)
	else:
		await _click(_scene.layer.lessons_button.get_global_rect().get_center())
	await _tick(3)
	_check(left == (["continue"] if _pad else ["lessons"]), "the complete screen did not lead on: %s" % [left])
	_check(_scene.board == null and _scene.runner.turn_manager == null, "leaving freed no match")


## The step's text is translated and everything it lights is on the board.
func _check_shown(n: int, step: LessonStep, names: Array[String]) -> void:
	_check(tr(step.text) != step.text, "step %d: %s has no string" % [n, step.text])
	for target_name in names:
		# controls_of: a name may be a group (`P1.Zone1…P1.Zone8`) or a hand
		# (all its cards).
		_check(not _scene.board.board_targets.controls_of(target_name).is_empty(),
				"step %d: spotlight %s resolves to nothing" % [n, target_name])
	if not step.card.is_empty():
		_check(_scene.layer.shows_enlarged_card(), "step %d shows no enlarged card" % n)


# --- The step's game action, played as a player would ---

func _play_action(n: int, step: LessonStep) -> void:
	var board := _scene.board
	if not step.names_main_action():
		await _answer_choice(n, step)
		return
	match step.main_action_type():
		CardEnums.ActionType.PASS:
			if _pad:
				await _press_physical(JOY_BUTTON_X) # End Main
			else:
				await _press_named(_button_of(CardEnums.ActionType.PASS))
			await _tick(3)
			if board.btn_confirm.visible and not board.btn_confirm.disabled: # a pass confirmation
				if _pad:
					await _press_physical(JOY_BUTTON_X)
				else:
					await _click(board.btn_confirm.get_global_rect().get_center())
		CardEnums.ActionType.PLAY_BATTLE:
			var card := board.board_targets.control_of("card %s @ Player1Hand" % step.action["card"])
			var zone_name := "P1.Zone%d" % (int(step.action["params"]["zone_index"]) + 1)
			if _drag:
				await _drag_drop(await _drag_press(card), board.board_targets.control_of(zone_name))
			elif _pad:
				# A on the hand card begins its play; the zone prompt follows.
				await _pad_to(card)
				await _press_physical(JOY_BUTTON_A)
				await _tick(5)
				await _shot("%02d_action_zone_offer" % n)
				await _pad_to(board.board_targets.control_of(zone_name))
				await _press_physical(JOY_BUTTON_A)
			else:
				await _press_named(_button_of(CardEnums.ActionType.PLAY_BATTLE))
				await _click(_card_grip_point(card))
				await _tick(5)
				await _shot("%02d_action_zone_offer" % n)
				# A zone the step does not name is refused while staging.
				var wrong := _empty_zone_outside_dialog(LessonTargets.step_targets(step, step.spotlight))
				await _provoke_refusal(n, wrong)
				await _click(board.board_targets.rect_of(zone_name).get_center())
		CardEnums.ActionType.PLAY_STRATEGY:
			await _play_strategy(n, step)
		CardEnums.ActionType.GAIN_RAGE:
			# The pad plays the hovered card with LT (pad_play_card_rage).
			await _play_hand_pick(n, step, CardEnums.ActionType.GAIN_RAGE,
					_press_trigger.bind(JOY_AXIS_TRIGGER_LEFT))
		CardEnums.ActionType.PLAY_MONSTER:
			# The pad plays a hovered monster card as the monster with A.
			await _play_hand_pick(n, step, CardEnums.ActionType.PLAY_MONSTER,
					_press_physical.bind(JOY_BUTTON_A))
		_:
			_check(false, "step %d: %s is not driven yet (add it to _play_action)" % [
				n, CardEnums.ActionType.keys()[step.main_action_type()]])


## The step's strategy card into its strategy zone (rule 10.5.2.1.3: with
## two free the player picks one, hunterdurbin/godzilla-sim-issue-tracker#189;
## with one free the card goes there with no slot step).
func _play_strategy(n: int, step: LessonStep) -> void:
	var board := _scene.board
	var card := board.board_targets.control_of("card %s @ Player1Hand" % step.action["card"])
	var params: Dictionary = step.action.get("params", {})
	var slot_name := "P1.Strategy%d" % (int(params.get("strategy_index", 0)) + 1)
	if _drag:
		await _drag_drop(await _drag_press(card), board.board_targets.control_of(slot_name))
		return
	if _pad:
		# A on the hand card begins its play; the slot pick follows.
		await _pad_to(card)
		await _press_physical(JOY_BUTTON_A)
		await _tick(5)
		if _step() > n:
			return # one free strategy zone: no slot step
		await _shot("%02d_action_slot_offer" % n)
		await _pad_to(board.board_targets.control_of(slot_name))
		await _press_physical(JOY_BUTTON_A)
		return
	await _press_named(_button_of(CardEnums.ActionType.PLAY_STRATEGY))
	await _click(_card_grip_point(card))
	await _tick(5)
	if _step() > n:
		return
	await _shot("%02d_action_slot_offer" % n)
	# A free strategy zone the step does not name is refused while staging.
	var wrong := _free_strategy_slot_outside_dialog(slot_name)
	await _provoke_refusal(n, wrong)
	await _click(board.board_targets.rect_of(slot_name).get_center())


## Click `target_name` (a zone the step does not name) while the action is
## staged: it must be refused (one pulse) and leave the step. "" does
## nothing.
func _provoke_refusal(n: int, target_name: String) -> void:
	if target_name.is_empty():
		return
	var pulses := _scene.layer.pulse_count
	await _click(_scene.board.board_targets.rect_of(target_name).get_center())
	_check(_scene.layer.pulse_count == pulses + 1, "step %d: %s did not pulse" % [n, target_name])
	_check(_step() == n, "step %d: %s passed the step" % [n, target_name])
	_provoked_pulses += 1
	await _settle_pulse()


## One of your free strategy zones other than `excluded` that the dialog
## does not cover; "" if none.
func _free_strategy_slot_outside_dialog(excluded: String) -> String:
	var you: PlayerState = _scene.runner.turn_manager.game_state.players[Lesson.HUMAN_SEAT]
	var dialog_rect := _scene.layer.dialog.get_global_rect()
	for slot in range(SHOWN_STRATEGY_ZONES):
		var slot_name := "P1.Strategy%d" % (slot + 1)
		if slot_name == excluded or not you.strategy_zones[slot].is_empty():
			continue
		if not dialog_rect.has_point(_scene.board.board_targets.rect_of(slot_name).get_center()):
			return slot_name
	return ""


## An action that only picks a hand card (Gain Rage, a monster play): the
## action button, then the card; with the pad, the cursor on the card and
## `pad_press` (the action's pad input, e.g. `_press_trigger.bind(LT)`);
## dragged, the card dropped on the action's drop target
## (LessonTargets.DROP_TARGETS, e.g. P1.RageDisplay; an action with none is
## clicked).
func _play_hand_pick(n: int, step: LessonStep, action_type: int, pad_press: Callable) -> void:
	var card_name := "card %s @ Player1Hand" % step.action["card"]
	var action_name: String = CardEnums.ActionType.keys()[action_type]
	if _drag and LessonTargets.DROP_TARGETS.has(action_name):
		var card := _scene.board.board_targets.control_of(card_name)
		await _drag_drop(await _drag_press(card),
				_scene.board.board_targets.control_of(LessonTargets.DROP_TARGETS[action_name]))
	elif _pad:
		await _pad_to(_scene.board.board_targets.control_of(card_name))
		await _shot("%02d_action_card_hovered" % n)
		await pad_press.call()
	else:
		await _press_named(_button_of(action_type))
		await _tick(5)
		await _shot("%02d_action_card_offer" % n)
		# The hand lays itself out again for the pick: find the card after.
		await _click(_card_grip_point(_scene.board.board_targets.control_of(card_name)))


## Answer the engine choice the step names (`step.action`, a
## `{"choice": ...}` entry), on the prompt the board shows for it.
func _answer_choice(n: int, step: LessonStep) -> void:
	var choice := str(step.action.get("choice", ""))
	match choice:
		"choose_rankup":
			# The monster deck viewer in its mandatory pick mode.
			var viewer: CardGridViewerUI = _scene.board.monster_deck_view_overlay
			await _until(func() -> bool: return viewer.visible and viewer.rankup_selecting,
					"step %d: the rank-up pick to show" % n)
			await _tick(5)
			await _shot("%02d_action_rankup_offer" % n)
			var pick := _grid_card(viewer, str(step.action["card"]))
			_check(pick != null, "step %d: %s is not offered" % [n, step.action["card"]])
			if pick == null:
				return
			if _pad:
				# The viewer's pad focus starts on the first selectable card.
				_check(get_viewport().gui_get_focus_owner() == pick,
						"step %d: pad focus is on %s, not the pick" % [n, get_viewport().gui_get_focus_owner()])
				await _press_physical(JOY_BUTTON_A)
			else:
				await _click(pick.get_global_rect().get_center())
		_:
			_check(false, "step %d: the %s answer is not driven yet (add it to _answer_choice)" % [n, choice])


## The selectable card `card_id` (base id) in a card-grid viewer, or null.
func _grid_card(viewer: CardGridViewerUI, card_id: String) -> Control:
	for card in viewer.find_children("*", "", true, false):
		if "card_data" in card and "is_selectable" in card and card.is_selectable \
				and CardUtils.base_id(card.card_data) == card_id:
			return card
	return null


## A point on an empty zone outside the dialog and the step's targets, or
## Vector2.INF.
func _off_target_point(step: LessonStep) -> Vector2:
	var zone := _empty_zone_outside_dialog(LessonTargets.step_targets(step, step.spotlight))
	return Vector2.INF if zone.is_empty() else _scene.board.board_targets.rect_of(zone).get_center()


## An empty zone of either board, none of `excluded`, that the dialog does
## not cover; "" if none.
func _empty_zone_outside_dialog(excluded: Array[String]) -> String:
	var gs: GameState = _scene.runner.turn_manager.game_state
	var dialog_rect := _scene.layer.dialog.get_global_rect()
	for seat in [0, 1]:
		var p: PlayerState = gs.players[seat]
		for z in range(8):
			var zone_name := "P%d.Zone%d" % [seat + 1, z + 1]
			if zone_name in excluded or z + 1 == p.monster_zone or not p.zones[z].is_empty():
				continue
			if not dialog_rect.has_point(_scene.board.board_targets.rect_of(zone_name).get_center()):
				return zone_name
	return ""


## The action button that begins `action_type` (LessonTargets' table).
func _button_of(action_type: int) -> String:
	return LessonTargets.ACTION_BUTTONS[CardEnums.ActionType.keys()[action_type]]


func _back() -> void:
	if _pad:
		await _press_physical(JOY_BUTTON_B)
	else:
		await _click(_scene.layer.back_button.get_global_rect().get_center())
