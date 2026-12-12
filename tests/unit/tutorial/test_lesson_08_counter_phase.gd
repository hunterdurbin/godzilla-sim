extends GdUnitTestSuite

## Lesson 08, Counter phase (hunterdurbin/godzilla-sim-issue-tracker#168;
## script docs/tutorial/08-counter-phase.md), the shipped lesson file
## assets/tutorial/lessons/08_counter_phase.json played headless through
## LessonRunner from step 1 to its goal. Its steps, 1-based as in the file:
##   1-5 explain (4: the zone 8 Mechagodzilla enlarged), 6 action:
##   PLAY_BATTLE Mechagodzilla(1993) (ESD02-012) into zone 2, 7 explain,
##   8 action: PASS (End Main), 9 explain (the counter's retreat, narrated
##   while the engine is held at P1's counter check), 10 explain waiting
##   for that counter check (reaching it lets the counter run: the retreat,
##   then no rank V, so the game ends), 11 the goal, waiting for that game
##   over (P1 wins). No scripted opponent moves.

const LESSON := "res://assets/tutorial/lessons/08_counter_phase.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const MECHAGODZILLA := "ESD02-012"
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


## The hand's Mechagodzilla into zone index `zone_index` (0 = zone 1).
func _play_mechagodzilla(zone_index: int) -> void:
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": _runner.input.hand_indices_by_id(HUMAN, [MECHAGODZILLA])[0], "zone_index": zone_index})


## P1's counter numbers against P2's monster, as P1's counter phase sums
## them (RulesEngine, which CPDisplay and RageDisplay read too): total_cp
## with card bonuses (7.4.2, 10.8.1.5), threat with rage (3.4.5).
func _counter_numbers() -> Dictionary:
	return _runner.turn_manager.rules_engine.compute_counter_numbers(_runner.turn_manager.game_state)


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
		{"choice": "select_zone", "value": 1},
		{"choice": "select_hand_card", "card": MECHAGODZILLA},
		{"choice": "choose_hand_discards", "cards": ["ESD01-016"]},
	]:
		assert_bool(_runner.allows_answer(entry)).is_false()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := Lesson.load_file(LESSON)

	assert_array(lesson.errors).is_empty()
	assert_int(lesson.steps.size()).is_equal(11)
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
	assert_array(kinds).is_equal(["explain", "explain", "explain", "explain", "explain", "action",
		"explain", "action", "explain", "explain", "explain"])


func test_the_preset_board_matches_the_script() -> void:
	_start()
	var gs := _runner.turn_manager.game_state
	assert_int(gs.turn_number).is_equal(21)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# P1: rank III in zone 5, battle cards in zones 1, 3, 4 and 8.
	assert_int(_you().monster_zone).is_equal(5)
	assert_int(_you().get_monster_rank()).is_equal(3)
	assert_int(_you().hand.size()).is_equal(9)
	assert_str(CardUtils.base_id(_you().get_zone_top_card(7))).is_equal(MECHAGODZILLA)
	# P2: rank IV in zone 7, monster deck empty, rage 1.
	assert_int(_opponent().monster_zone).is_equal(7)
	assert_int(_opponent().get_monster_rank()).is_equal(4)
	assert_array(_opponent().monster_deck).is_empty()
	assert_int(_opponent().rage).is_equal(1)
	# Steps 2-3: 38000 + 5000 rage = 43000 threat; 13000 + 5000 + 3000 +
	# 10000 (the zone 8 Mechagodzilla's +5000, step 4) = 31000 counter power.
	var numbers := _counter_numbers()
	assert_int(numbers["threat"]).is_equal(43000)
	assert_int(numbers["total_cp"]).is_equal(31000)


func test_the_lesson_plays_to_its_goal() -> void:
	_start()
	var completions: Array[int] = []
	_runner.completed.connect(func() -> void: completions.append(_step()))
	var diverged: Array[String] = []
	_runner.script_diverged.connect(func(reason: String) -> void: diverged.append(reason))
	var countered: Array[int] = []
	_runner.turn_manager.events.counter_succeeded.connect(
		func(pid: int, _cp: int, _t: int, _rt: int, _et: int) -> void: countered.append(pid))
	var winners: Array[int] = []
	_runner.turn_manager.game_ended.connect(
		func(winner_id: int, _reason: String) -> void: winners.append(winner_id))

	# Steps 1-5: explain; no game action or answer is allowed.
	for n in range(1, 6):
		assert_int(_step()).is_equal(n)
		assert_array(_allowed_main_actions()).is_empty()
		_assert_no_answer_allowed()
		assert_bool(_runner.next()).is_true()

	# Step 6: Mechagodzilla into zone 2 is the one game action allowed (a
	# probe with the zone not yet chosen is that action being staged).
	assert_int(_step()).is_equal(6)
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_equal([
		[CardEnums.ActionType.PLAY_BATTLE, MECHAGODZILLA, {}],
		[CardEnums.ActionType.PLAY_BATTLE, MECHAGODZILLA, {"zone_index": 1}],
	])
	_assert_no_answer_allowed()
	await _play_mechagodzilla(1)

	# Step 7: both bonuses in zone 2, 31000 + 13000 = 44000 against 43000.
	assert_int(_step()).is_equal(7)
	assert_str(CardUtils.base_id(_you().get_zone_top_card(1))).is_equal(MECHAGODZILLA)
	var numbers := _counter_numbers()
	assert_int(numbers["total_cp"]).is_equal(44000)
	assert_int(numbers["threat"]).is_equal(43000)
	assert_array(_allowed_main_actions()).is_empty()

	# Step 8: End Main only.
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(8)
	assert_array(_allowed_main_actions()).is_equal([[CardEnums.ActionType.PASS, "", {}]])
	_assert_no_answer_allowed()
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PASS)
	await _frames()

	# Step 9 narrates the counter before it happens: step 10's wait holds
	# the engine at P1's counter check (44000 against 43000, not yet run).
	assert_int(_step()).is_equal(9)
	assert_bool(_runner.can_next()).is_true()
	assert_dict(_runner.input.held_moment()).is_equal(
		{"moment": LessonPlayerInput.COUNTER_CHECK, "seat": HUMAN})
	assert_array(countered).is_empty()
	assert_int(_opponent().monster_zone).is_equal(7)
	assert_bool(_runner.turn_manager.is_game_over).is_false()

	# Step 10 lets the counter run: pushed back from zone 7 to zone 4, then
	# no rank V, so P1 wins by countering (5.15.1.2.1, 5.15.1.2.2).
	assert_bool(_runner.next()).is_true()
	await _frames()
	assert_int(_step()).is_equal(10)
	assert_bool(_runner.can_next()).is_true()
	assert_array(countered).is_equal([HUMAN])
	assert_int(_opponent().monster_zone).is_equal(4)
	assert_int(_opponent().get_monster_rank()).is_equal(4)
	assert_array(_opponent().monster_deck).is_empty()
	assert_bool(_runner.turn_manager.is_game_over).is_true()
	assert_array(winners).is_equal([HUMAN])
	assert_array(completions).is_empty()

	# Step 11: the goal.
	assert_bool(_runner.next()).is_true()
	await _frames()
	assert_int(_step()).is_equal(11)
	assert_array(completions).is_equal([11])
	assert_bool(_runner.is_complete()).is_true()
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_empty()
	assert_array(diverged).is_empty()


func test_another_zone_does_not_pass_the_play_step() -> void:
	_start()
	_next_to(6)
	# Were the board to let it through, Mechagodzilla into zone 6 resolves
	# but is not the step's game action.
	await _play_mechagodzilla(5)
	assert_int(_step()).is_equal(6)


func test_back_returns_through_the_explain_steps_only() -> void:
	_start()
	_next_to(6)
	assert_bool(_runner.back()).is_true()
	assert_int(_step()).is_equal(5)
	assert_array(_allowed_main_actions()).is_empty()
	_next_to(6)
	await _play_mechagodzilla(1)
	assert_int(_step()).is_equal(7)
	# Row 19: Back stops at the action step just passed.
	assert_bool(_runner.can_back()).is_false()
