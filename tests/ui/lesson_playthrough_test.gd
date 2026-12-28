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
##   - the goal: Lesson complete (never the end-game panel), with Continue
##     only when the course has a later available lesson, as lesson select
##     starts it (the last lesson has none, row 12); then leaving it (Lessons
##     by click, pad A on the focused button: Continue, or Lessons on the
##     last lesson) tears the match down.
##
##   tests/ui/run_ui_tests.sh <godot> LessonPlaythroughTest
## Env: LESSON_PATH (default Lesson 05), LESSON_NUMBER (default 5),
## LESSON_TEST_INPUT=pad (controller) or =drag (the mouse, a card play
## dragged from the hand onto its zone), LESSON_TEST_MOBILE=1 (mobile layout),
## LESSON_TEST_LOCALE=ja (the step text in that locale, in memory only),
## VERIFY_SHOT_DIR=<dir> (headful screenshots, one per step). Prints
## "LESSON PLAYTHROUGH TEST: PASS". Headless with --verbose it is also a
## leak check (no "Leaked instance" line).
##
## Supported game actions: PLAY_BATTLE, PLAY_STRATEGY, GAIN_RAGE,
## PLAY_MONSTER, INVADE and PASS (End Main), an action step's fixed
## zone-pick answers (`select_zone`, on the board the engine asks about)
## and card-search answers (`search_cards`, Lesson 14's Revenge pick; both
## `_answer_fixed`) and an answer step's engine choice (`_answer_choice`:
## the rank-up pick, an option of the choice panel, the deck search pick). A
## lesson that needs another adds it to `_play_action` / `_answer_fixed` / `_answer_choice`.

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
## The target seat of each zone pick the current action step opened.
var _zone_pick_seats: Array[int] = []
## Lesson complete offers Continue (a later lesson is available).
var _has_next: bool = true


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
	# As lesson select starts it: Continue only when a later lesson is available.
	_has_next = LessonCourse.next_available(LessonCourse.LESSONS, number - 1) >= 0
	_check(_scene.start(_lesson_path, number, LESSON_COUNT, _has_next),
			"the lesson did not start: %s" % _lesson_path)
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
	if off_target != Vector2.INF and not _pad and not board.nav.any_overlay_open():
		var pulses := layer.pulse_count
		await _click(off_target)
		_check(layer.pulse_count == pulses + 1, "step %d: a click off the targets did not pulse" % n)
		await _settle_pulse()
	var pulses_before := layer.pulse_count
	_provoked_pulses = 0
	# The board a zone pick the action opens is asked about (the answer's
	# value names a zone, not a board).
	_zone_pick_seats.clear()
	var on_zone_pick := func(_pid: int, target: int, _zones: Array[int], _prompt: String,
			_skip: bool, _max_rank: int) -> void: _zone_pick_seats.append(target)
	_scene.runner.input.zone_target_requested.connect(on_zone_pick)
	await _play_action(n, step)
	await _answer_fixed(n, step)
	if _scene.runner.input.zone_target_requested.is_connected(on_zone_pick):
		_scene.runner.input.zone_target_requested.disconnect(on_zone_pick)
	await _until(func() -> bool: return _step() > n, "step %d to pass on its game action" % n)
	_check(layer.pulse_count == pulses_before + _provoked_pulses, "step %d: the allowed gesture pulsed" % n)


func _goal_step(n: int, step: LessonStep) -> void:
	await _until(func() -> bool: return _scene.runner.is_complete(), "completion")
	await _tick(10)
	_check_shown(n, step, step.spotlight)
	var layer := _scene.layer
	_check(layer.complete_panel.visible and not layer.dialog.visible, "Lesson complete shown")
	_check(not _scene.board.end_game_panel.visible, "the end-game panel showed in a lesson")
	_check(layer.continue_button.visible == _has_next,
			"Continue %s on Lesson complete" % ("missing" if _has_next else "shown with no next lesson"))
	await _shot("%02d_goal_complete" % n)


## Leave from the Lesson complete screen: Lessons by click, or pad A on
## the screen's focused button (Continue; Lessons on the last lesson).
func _leave() -> void:
	var left: Array[String] = []
	_scene.lessons_requested.connect(func() -> void: left.append("lessons"))
	_scene.continue_requested.connect(func() -> void: left.append("continue"))
	if _pad:
		await _press_physical(JOY_BUTTON_A)
	else:
		await _click(_scene.layer.lessons_button.get_global_rect().get_center())
	await _tick(3)
	var expected := "continue" if _pad and _has_next else "lessons"
	_check(left == [expected], "the complete screen did not lead on: %s" % [left])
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
		CardEnums.ActionType.INVADE:
			# The pad plays the hovered card with RT (pad_play_card_invasion).
			await _play_hand_pick(n, step, CardEnums.ActionType.INVADE,
					_press_trigger.bind(JOY_AXIS_TRIGGER_RIGHT))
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
	# With one free strategy zone the card goes there: no slot step (the
	# step may still wait on a fixed answer, so its index says nothing).
	var you: PlayerState = _scene.runner.turn_manager.game_state.players[Lesson.HUMAN_SEAT]
	var picks_slot := you.get_empty_strategy_zone_indices().size() >= 2
	if _drag:
		await _drag_drop(await _drag_press(card), board.board_targets.control_of(slot_name))
		return
	if _pad:
		# A on the hand card begins its play; the slot pick follows.
		await _pad_to(card)
		await _press_physical(JOY_BUTTON_A)
		await _tick(5)
		if not picks_slot:
			return
		await _shot("%02d_action_slot_offer" % n)
		await _pad_to(board.board_targets.control_of(slot_name))
		await _press_physical(JOY_BUTTON_A)
		return
	await _press_named(_button_of(CardEnums.ActionType.PLAY_STRATEGY))
	await _click(_card_grip_point(card))
	await _tick(5)
	if not picks_slot:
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


## The step's fixed answers, given the way a player would once the engine
## asks: a zone pick is a click (or the pad cursor and A) on that zone of
## the board it asks about. Before it, another zone is refused.
func _answer_fixed(n: int, step: LessonStep) -> void:
	var board := _scene.board
	for answer: Dictionary in step.answers:
		match str(answer.get("choice", "")):
			"select_zone":
				await _until(func() -> bool: return not _zone_pick_seats.is_empty() or _step() > n,
						"step %d: the zone pick to open" % n)
				if _step() > n:
					_check(false, "step %d passed before its zone pick" % n)
					return
				await _tick(5)
				await _shot("%02d_action_zone_pick" % n)
				var seat: int = _zone_pick_seats.pop_front()
				var zone_name := "P%d.Zone%d" % [seat + 1, int(answer["value"]) + 1]
				if _pad:
					# The cursor walks straight to the zone: a refused pick
					# is the mouse run's check (a pad A on another zone is
					# the same refused intent).
					await _pad_to(board.board_targets.control_of(zone_name))
					await _press_physical(JOY_BUTTON_A)
					continue
				await _provoke_refusal(n, _other_zone_of(seat, zone_name))
				await _click(board.board_targets.rect_of(zone_name).get_center())
			"search_cards":
				await _pick_search_card(n, str(answer["card"]))
			_:
				_check(false, "step %d: %s answers are not driven yet (add them to _answer_fixed)" % [
					n, answer.get("choice", "")])


## A zone of `seat` other than `excluded` and its monster's that the
## dialog does not cover (another pick the zone prompt may offer); "" if
## none.
func _other_zone_of(seat: int, excluded: String) -> String:
	var p: PlayerState = _scene.runner.turn_manager.game_state.players[seat]
	var dialog_rect := _scene.layer.dialog.get_global_rect()
	for z in range(8):
		var zone_name := "P%d.Zone%d" % [seat + 1, z + 1]
		if zone_name == excluded or z + 1 == p.monster_zone:
			continue
		if not dialog_rect.has_point(_scene.board.board_targets.rect_of(zone_name).get_center()):
			return zone_name
	return ""


## An action that only picks a hand card (Gain Rage, a monster play,
## Invade): the action button, then the card; with the pad, the cursor on
## the card and `pad_press` (the action's pad input, e.g.
## `_press_trigger.bind(LT)`); dragged, the card dropped on the action's
## drop target (LessonTargets.DROP_TARGETS, e.g. P1.RageDisplay; an action
## with none is clicked).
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
			var wanted := str(step.action["card"])
			var pick := _grid_card(viewer, func(id: String) -> bool: return id == wanted)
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
		"choose_option":
			# The choice panel (Lesson 13's "Search your deck to evolve …?"),
			# closed to answers until this step.
			var panel: ChoicePanel = _scene.board.choice_panel
			var wanted := int(step.action["value"])
			await _until(func() -> bool: return panel.buttons.size() > wanted and not panel.buttons[wanted].disabled,
					"step %d: the choice to be offered" % n)
			await _tick(5)
			await _shot("%02d_action_choice_offer" % n)
			for i in range(panel.buttons.size()):
				_check(i == wanted or panel.buttons[i].disabled, "step %d: option %d is offered" % [n, i])
			if _pad:
				await _pad_to(panel.buttons[wanted])
				await _press_physical(JOY_BUTTON_A)
			else:
				await _click(panel.buttons[wanted].get_global_rect().get_center())
		"search_cards":
			await _pick_search_card(n, str(step.action["card"]))
		_:
			_check(false, "step %d: the %s answer is not driven yet (add it to _answer_choice)" % [n, choice])


## Pick `wanted` (a base id) in the deck search gallery once it shows: an
## answer step's search (Lesson 13's Evolution) or an action step's fixed
## answer (Lesson 14's Revenge pick from the discard pile).
func _pick_search_card(n: int, wanted: String) -> void:
	var overlay: DeckSearchOverlayUI = _scene.board.deck_search_overlay
	await _until(func() -> bool: return overlay.visible, "step %d: the deck search to show" % n)
	await _tick(5)
	await _shot("%02d_action_search_offer" % n)
	var pick := _grid_card(overlay, func(id: String) -> bool: return id == wanted)
	_check(pick != null, "step %d: %s is not offered" % [n, wanted])
	if pick == null:
		return
	if _pad:
		await _pad_to(pick, get_viewport().gui_get_focus_owner)
		await _press_physical(JOY_BUTTON_A)
		return
	# Another offered card is refused (one pulse) and leaves the prompt open.
	var wrong := _grid_card(overlay, func(id: String) -> bool: return id != wanted)
	if wrong != null:
		var pulses := _scene.layer.pulse_count
		await _click(wrong.get_global_rect().get_center())
		_check(_scene.layer.pulse_count == pulses + 1, "step %d: another search pick did not pulse" % n)
		_check(_step() == n and overlay.visible, "step %d: another search pick was taken" % n)
		_provoked_pulses += 1
		await _settle_pulse()
	await _click(pick.get_global_rect().get_center())


## The first selectable card in a gallery (a card-grid viewer, the deck
## search) whose base id passes `wanted(base_id: String) -> bool`, or null.
func _grid_card(viewer: Control, wanted: Callable) -> Control:
	for card in viewer.find_children("*", "", true, false):
		if "card_data" in card and "is_selectable" in card and card.is_selectable \
				and wanted.call(CardUtils.base_id(card.card_data)):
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
