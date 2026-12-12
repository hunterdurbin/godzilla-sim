extends GdUnitTestSuite

## Lesson 06, Strategy card (hunterdurbin/godzilla-sim-issue-tracker#166;
## script docs/tutorial/06-strategy-card.md), the shipped lesson file
## assets/tutorial/lessons/06_strategy_card.json played headless through
## LessonRunner from step 1 to its goal. Its steps, 1-based as in the file:
##   1-4 explain (2, 3: Burning Godzilla's Rampage and Heat Ray enlarged),
##   5 action: PLAY_STRATEGY Heat Ray (ESD01-016) into strategy zone 1
##   (strategy_index 0; both are free, so the player picks,
##   hunterdurbin/godzilla-sim-issue-tracker#189), 6-7 explain (the zone 8
##   Shinseimaru destroyed, Heat Ray in Strategy1), 8 the goal. No waits, no
##   scripted opponent moves.

const LESSON := "res://assets/tutorial/lessons/06_strategy_card.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const HEAT_RAY := "ESD01-016"
const SHINSEIMARU := "ESD01-008"
const STRINGS_EN := "res://translations/strings.en.translation"

var _runner: LessonRunner


func after_test() -> void:
	if _runner:
		_runner.exit()
	_runner = null


func _start() -> LessonRunner:
	var lesson := Lesson.load_file(LESSON)
	assert_array(lesson.errors).is_empty()
	_runner = LessonRunner.new(lesson)
	assert_bool(_runner.start()).is_true()
	return _runner


func _step() -> int:
	return _runner.current_index() + 1


func _frames(count: int = 3) -> void:
	for i in range(count):
		await get_tree().process_frame


func _you() -> PlayerState:
	return _runner.turn_manager.game_state.players[HUMAN]


func _opponent() -> PlayerState:
	return _runner.turn_manager.game_state.players[SCRIPTED]


## Heat Ray from the hand into strategy zone index `strategy_index` (0 =
## Strategy1).
func _play_heat_ray(strategy_index: int) -> void:
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PLAY_STRATEGY,
			{"hand_index": _runner.input.hand_indices_by_id(HUMAN, [HEAT_RAY])[0],
			"strategy_index": strategy_index})


## Next until step `n` (1-based) is current.
func _next_to(n: int) -> void:
	while _step() < n:
		if not _runner.next():
			break


## Every main-phase game action the board could ask for, as
## [action_type, card base id, params]: each card-playing ActionType with
## each of the human's hand cards (and none), each zone and strategy zone
## (and none); PASS (End Main) as the board sends it.
func _every_main_action() -> Array[Array]:
	var cards: Array[String] = [""]
	for card in _you().hand:
		var id := CardUtils.base_id(card)
		if id not in cards:
			cards.append(id)
	var param_sets: Array[Dictionary] = [{}]
	for z in range(8):
		param_sets.append({"zone_index": z})
	for s in range(3):
		param_sets.append({"strategy_index": s})
	var out: Array[Array] = []
	for action_type: int in CardEnums.ActionType.values():
		if action_type == CardEnums.ActionType.PASS:
			# End Main names no card and no zone.
			out.append([action_type, "", {}])
			continue
		for card_id in cards:
			for params in param_sets:
				out.append([action_type, card_id, params])
	return out


## The main-phase game actions the current step allows.
func _allowed_main_actions() -> Array[Array]:
	var out: Array[Array] = []
	for probe in _every_main_action():
		if _runner.allows_main_action(probe[0], probe[1], probe[2]):
			out.append(probe)
	return out


func _assert_no_answer_allowed() -> void:
	for entry: Dictionary in [
		{"choice": "select_zone", "value": 7},
		{"choice": "select_strategy", "value": 0},
		{"choice": "select_hand_card", "card": HEAT_RAY},
		{"choice": "choose_hand_discards", "cards": [HEAT_RAY]},
	]:
		assert_bool(_runner.allows_answer(entry)).is_false()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := Lesson.load_file(LESSON)

	assert_array(lesson.errors).is_empty()
	assert_int(lesson.steps.size()).is_equal(8)
	assert_array(lesson.script_entries).is_empty()
	assert_int(lesson.game_seed).is_equal(1)
	var english: Translation = load(STRINGS_EN)
	var kinds: Array[String] = []
	for step in lesson.steps:
		kinds.append(step.kind)
		# Row 15: every step's text is a translation key with an English string.
		assert_str(str(english.get_message(step.text))) \
				.override_failure_message("%s has no English string" % step.text).is_not_empty()
		if not step.card.is_empty():
			var card_type: int = CardData.get_card_by_id(str(step.card["card"]))["card_type"]
			for callout: String in step.card["callouts"]:
				assert_dict(CardAnatomy.callout(card_type, callout)).is_not_empty()
	assert_array(kinds).is_equal(["explain", "explain", "explain", "explain", "action", "explain",
		"explain", "explain"])


func test_the_preset_board_is_the_scripts() -> void:
	_start()
	var gs: GameState = _runner.turn_manager.game_state
	assert_int(gs.turn_number).is_equal(5)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(_you().monster_zone).is_equal(3)
	assert_int(_opponent().monster_zone).is_equal(3)
	# Shinseimaru in their zones 4 and 8; both of your strategy zones free.
	assert_str(CardUtils.base_id(_opponent().get_zone_top_card(3))).is_equal(SHINSEIMARU)
	assert_str(CardUtils.base_id(_opponent().get_zone_top_card(7))).is_equal(SHINSEIMARU)
	assert_bool(_you().strategy_zones[0].is_empty()).is_true()
	assert_bool(_you().strategy_zones[1].is_empty()).is_true()
	assert_int(_you().hand.size()).is_equal(6)
	assert_array(_opponent().discard_pile).is_empty()


func test_the_lesson_plays_to_its_goal() -> void:
	_start()
	var completions: Array[int] = []
	_runner.completed.connect(func() -> void: completions.append(_step()))
	var diverged: Array[String] = []
	_runner.script_diverged.connect(func(reason: String) -> void: diverged.append(reason))

	# Steps 1-4: explain; no game action or answer is allowed.
	for n in range(1, 5):
		assert_int(_step()).is_equal(n)
		assert_array(_allowed_main_actions()).is_empty()
		_assert_no_answer_allowed()
		assert_bool(_runner.next()).is_true()

	# Step 5: Heat Ray into Strategy1 is the one game action allowed (a probe
	# with the strategy zone not yet chosen is that action being staged).
	assert_int(_step()).is_equal(5)
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_equal([
		[CardEnums.ActionType.PLAY_STRATEGY, HEAT_RAY, {}],
		[CardEnums.ActionType.PLAY_STRATEGY, HEAT_RAY, {"strategy_index": 0}],
	])
	_assert_no_answer_allowed()
	await _play_heat_ray(0)
	await _frames()

	# Step 6: the zone 8 Shinseimaru destroyed; the zone 4 one (another
	# column) stays.
	assert_int(_step()).is_equal(6)
	assert_bool(_opponent().zones[7].is_empty()).is_true()
	assert_str(CardUtils.base_id(_opponent().get_zone_top_card(3))).is_equal(SHINSEIMARU)
	assert_int(_opponent().discard_pile.size()).is_equal(1)
	assert_str(CardUtils.base_id(_opponent().discard_pile[0])).is_equal(SHINSEIMARU)
	assert_array(_allowed_main_actions()).is_empty()

	# Step 7: Heat Ray stays in Strategy1.
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(7)
	assert_str(CardUtils.base_id(_you().strategy_zones[0])).is_equal(HEAT_RAY)
	assert_bool(_you().strategy_zones[1].is_empty()).is_true()
	assert_array(completions).is_empty()

	# Step 8: the goal.
	assert_bool(_runner.next()).is_true()
	await _frames()
	assert_int(_step()).is_equal(8)
	assert_array(completions).is_equal([8])
	assert_bool(_runner.is_complete()).is_true()
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_empty()
	assert_array(diverged).is_empty()


func test_another_strategy_zone_does_not_pass_the_play_step() -> void:
	_start()
	_next_to(5)
	# Were the board to let it through, Heat Ray into Strategy2 resolves but
	# is not the step's game action.
	await _play_heat_ray(1)
	await _frames()
	assert_int(_step()).is_equal(5)


func test_back_returns_through_the_explain_steps_only() -> void:
	_start()
	_next_to(5)
	assert_bool(_runner.back()).is_true()
	assert_int(_step()).is_equal(4)
	assert_array(_allowed_main_actions()).is_empty()
	_next_to(5)
	await _play_heat_ray(0)
	await _frames()
	assert_int(_step()).is_equal(6)
	# Row 19: Back stops at the action step just passed.
	assert_bool(_runner.can_back()).is_false()
