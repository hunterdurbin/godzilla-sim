extends GdUnitTestSuite

## Lesson 03, Turn flow (hunterdurbin/godzilla-sim-issue-tracker#163;
## script docs/tutorial/03-turn-flow.md), the shipped lesson file
## assets/tutorial/lessons/03_turn_flow.json played headless through
## LessonRunner from step 1 to its goal. The preset starts at the very start
## of P1's turn 3, and every step but one narrates a moment of the turn the
## engine runs by itself. Its steps, 1-based as in the file:
##   1-2 explain, the engine held at P1's start-phase draw (step 3's wait);
##   3 waits for that draw (reaching it lets the draw run) and narrates the
##   strategy discard, held by step 4's wait; 4 likewise lets the discard
##   run and narrates the rage reset, held by step 5's; 5 lets the reset run
##   and narrates the main phase; 6 action: PASS (End Main); 7 waits for
##   P1's counter check (nothing to counter), the engine then held before the
##   end-phase advance; 8 lets the advance run (zone 2 -> 3); 9 the refill,
##   read with the engine held at turn 4's start-phase draw; 10 the goal,
##   waiting for that draw. No scripted opponent moves.

const LESSON := "res://assets/tutorial/lessons/03_turn_flow.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const HEAT_RAY := "ESD01-016"
const BATTRA_LARVA := "ESD02-008"
const SUPER_X := "ESD02-009"
const BURNING_RAMPAGE := "ESD02-015"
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


func _state() -> GameState:
	return _runner.turn_manager.game_state


func _you() -> PlayerState:
	return _state().players[HUMAN]


func _opponent() -> PlayerState:
	return _state().players[SCRIPTED]


func _assert_held(moment: StringName, seat: int) -> void:
	assert_dict(_runner.input.held_moment()).is_equal({"moment": moment, "seat": seat})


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
		{"choice": "select_hand_card", "card": SUPER_X},
		{"choice": "choose_hand_discards", "cards": [BURNING_RAMPAGE]},
	]:
		assert_bool(_runner.allows_answer(entry)).is_false()


## An explain step: nothing is allowed, Next is.
func _assert_explain() -> void:
	assert_bool(_runner.can_next()).is_true()
	assert_array(_allowed_main_actions()).is_empty()
	_assert_no_answer_allowed()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := Lesson.load_file(LESSON)

	assert_array(lesson.errors).is_empty()
	assert_int(lesson.steps.size()).is_equal(10)
	assert_array(lesson.script_entries).is_empty()
	assert_int(lesson.game_seed).is_equal(1)
	var english: Translation = load(STRINGS_EN)
	var kinds: Array[String] = []
	for step in lesson.steps:
		kinds.append(step.kind)
		# Row 15: every step's text is a translation key with an English string.
		assert_str(str(english.get_message(step.text))) \
				.override_failure_message("%s has no English string" % step.text).is_not_empty()
	assert_array(kinds).is_equal(["explain", "explain", "explain", "explain", "explain", "action",
		"explain", "explain", "explain", "explain"])


func test_the_lesson_plays_to_its_goal() -> void:
	_start()
	await _frames()
	var completions: Array[int] = []
	_runner.completed.connect(func() -> void: completions.append(_step()))
	var diverged: Array[String] = []
	_runner.script_diverged.connect(func(reason: String) -> void: diverged.append(reason))
	var countered: Array[int] = []
	_runner.turn_manager.events.counter_succeeded.connect(
		func(pid: int, _cp: int, _t: int, _rt: int, _et: int) -> void: countered.append(pid))

	# Steps 1-2: the very start of turn 3, held before P1's start-phase draw.
	for n in [1, 2]:
		assert_int(_step()).is_equal(n)
		_assert_explain()
		_assert_held(LessonPlayerInput.START_DRAW, HUMAN)
		assert_int(_state().turn_number).is_equal(3)
		assert_int(_state().current_phase).is_equal(CardEnums.GamePhase.START)
		assert_int(_you().hand.size()).is_equal(5)
		assert_str(CardUtils.base_id(_you().main_deck[0])).is_equal(BATTRA_LARVA)
		assert_bool(_runner.next()).is_true()

	# Step 3: the draw ran (rank I opponent: 1 card, Battra(larva)); held
	# before the strategy discard, Heat Ray still in Strategy1.
	assert_int(_step()).is_equal(3)
	_assert_explain()
	assert_int(_opponent().get_monster_rank()).is_equal(1)
	assert_int(_you().hand.size()).is_equal(6)
	assert_str(CardUtils.base_id(_you().hand[-1])).is_equal(BATTRA_LARVA)
	_assert_held(LessonPlayerInput.START_DISCARD, HUMAN)
	assert_str(CardUtils.base_id(_you().strategy_zones[0])).is_equal(HEAT_RAY)

	# Step 4: Heat Ray (placed turn 1) discarded; held before the rage reset.
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(4)
	_assert_explain()
	assert_bool(_you().strategy_zones[0].is_empty()).is_true()
	assert_str(CardUtils.base_id(_you().discard_pile[-1])).is_equal(HEAT_RAY)
	_assert_held(LessonPlayerInput.START_RESET_RAGE, HUMAN)
	assert_int(_you().rage).is_equal(1)

	# Step 5: rage 0, the main phase begins; nothing is held until the
	# counter check (step 7's wait).
	assert_bool(_runner.next()).is_true()
	await _frames()
	assert_int(_step()).is_equal(5)
	_assert_explain()
	assert_int(_you().rage).is_equal(0)
	assert_int(_state().current_phase).is_equal(CardEnums.GamePhase.MAIN)
	assert_dict(_runner.input.held_moment()).is_empty()

	# Step 6: End Main only.
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(6)
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_equal([[CardEnums.ActionType.PASS, "", {}]])
	_assert_no_answer_allowed()
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PASS)
	await _frames()

	# Step 7: the counter check ran: 0 counter power against 6000, no
	# counter. Held before the end-phase advance, the monster still in zone 2.
	assert_int(_step()).is_equal(7)
	_assert_explain()
	assert_int(_you().get_total_counter_power()).is_equal(0)
	assert_int(_opponent().get_threat_level()).is_equal(6000)
	assert_array(countered).is_empty()
	_assert_held(LessonPlayerInput.END_PHASE_ADVANCE, HUMAN)
	assert_int(_you().monster_zone).is_equal(2)

	# Step 8: the advance ran, zone 2 -> 3. With no wait left before the
	# goal's, the engine runs on through the refill (6 cards: none drawn)
	# into turn 4, held at P2's start-phase draw.
	assert_bool(_runner.next()).is_true()
	await _frames()
	assert_int(_step()).is_equal(8)
	_assert_explain()
	assert_int(_you().monster_zone).is_equal(3)
	_assert_held(LessonPlayerInput.START_DRAW, SCRIPTED)

	# Step 9: the refill drew nothing.
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(9)
	_assert_explain()
	assert_int(_you().hand.size()).is_equal(6)
	assert_int(_state().turn_number).is_equal(4)
	assert_int(_state().current_player_id).is_equal(SCRIPTED)
	assert_array(completions).is_empty()

	# Step 10: the goal, turn 4 begun.
	assert_bool(_runner.next()).is_true()
	await _frames()
	assert_int(_step()).is_equal(10)
	assert_array(completions).is_equal([10])
	assert_bool(_runner.is_complete()).is_true()
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_empty()
	assert_array(diverged).is_empty()


func test_back_returns_through_the_explain_steps_only() -> void:
	_start()
	await _frames()
	_next_to(6)
	assert_int(_step()).is_equal(6)
	assert_bool(_runner.back()).is_true()
	assert_int(_step()).is_equal(5)
	assert_array(_allowed_main_actions()).is_empty()
	_next_to(6)
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PASS)
	await _frames()
	assert_int(_step()).is_equal(7)
	# Row 19: Back stops at the action step just passed.
	assert_bool(_runner.can_back()).is_false()
