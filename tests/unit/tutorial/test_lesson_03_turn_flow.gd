extends GdUnitTestSuite

## Lesson 03, Turn flow (hunterdurbin/godzilla-sim-issue-tracker#163;
## script docs/tutorial/03-turn-flow.md), the shipped lesson file
## assets/tutorial/lessons/03_turn_flow.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). The
## preset starts at the very start of P1's turn 3, and every step but one
## narrates a moment of the turn the engine runs by itself. Its steps, 1-based
## as in the file:
##   1-2 explain, the engine held at P1's start-phase draw (step 3's wait);
##   3 waits for that draw (reaching it lets the draw run) and narrates the
##   strategy discard, held by step 4's wait; 4 likewise lets the discard
##   run and narrates the rage reset, held by step 5's; 5 lets the reset run
##   and narrates the main phase; 6 action: PASS (End Main); 7 waits for
##   P1's counter check (nothing to counter), the engine then held before the
##   end-phase advance; 8 lets the advance run (zone 2 -> 3); 9 the refill,
##   read with the engine held before it in P1's end phase; 10 the goal,
##   waiting for that refill (end_refill). No scripted opponent moves.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/03_turn_flow.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const HEAT_RAY := "ESD01-016"
const BATTRA_LARVA := "ESD02-008"

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


func _assert_held(moment: StringName, seat: int) -> void:
	assert_dict(_play.held()).is_equal({"moment": moment, "seat": seat})


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "explain", "explain", "explain",
		"action", "explain", "explain", "explain", "explain"])
	assert_int(lesson.steps.size()).is_equal(10)


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	await _play.frames()
	var countered: Array[int] = []
	_play.runner.turn_manager.events.counter_succeeded.connect(
		func(pid: int, _cp: int, _t: int, _rt: int, _et: int) -> void: countered.append(pid))
	var you := _play.you()
	var gs := _play.state()

	# Steps 1-2: the very start of turn 3, held before P1's start-phase draw.
	for n in [1, 2]:
		_play.expect_explain(n)
		_assert_held(LessonPlayerInput.START_DRAW, HUMAN)
		assert_int(gs.turn_number).is_equal(3)
		assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.START)
		assert_int(you.hand.size()).is_equal(5)
		assert_str(CardUtils.base_id(you.main_deck[0])).is_equal(BATTRA_LARVA)
		assert_bool(_play.runner.next()).is_true()

	# Step 3: the draw ran (rank I opponent: 1 card, Battra(larva)); held
	# before the strategy discard, Heat Ray still in Strategy1.
	_play.expect_explain(3)
	assert_int(_play.opponent().get_monster_rank()).is_equal(1)
	assert_int(you.hand.size()).is_equal(6)
	assert_str(CardUtils.base_id(you.hand[-1])).is_equal(BATTRA_LARVA)
	_assert_held(LessonPlayerInput.START_DISCARD, HUMAN)
	assert_str(CardUtils.base_id(you.strategy_zones[0])).is_equal(HEAT_RAY)

	# Step 4: Heat Ray (placed turn 1) discarded; held before the rage reset.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_explain(4)
	assert_bool(you.strategy_zones[0].is_empty()).is_true()
	assert_str(CardUtils.base_id(you.discard_pile[-1])).is_equal(HEAT_RAY)
	_assert_held(LessonPlayerInput.START_RESET_RAGE, HUMAN)
	assert_int(you.rage).is_equal(1)

	# Step 5: rage 0, the main phase begins; nothing is held until the
	# counter check (step 7's wait).
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_explain(5)
	assert_int(you.rage).is_equal(0)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	assert_dict(_play.held()).is_empty()

	# Step 6: End Main only.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_action_step(6, [[CardEnums.ActionType.PASS, "", {}]])
	await _play.act(CardEnums.ActionType.PASS)
	await _play.frames()

	# Step 7: the counter check ran: 0 counter power against 6000, no
	# counter. Held before the end-phase advance, the monster still in zone 2.
	_play.expect_explain(7)
	assert_int(you.get_total_counter_power()).is_equal(0)
	assert_int(_play.opponent().get_threat_level()).is_equal(6000)
	assert_array(countered).is_empty()
	_assert_held(LessonPlayerInput.END_PHASE_ADVANCE, HUMAN)
	assert_int(you.monster_zone).is_equal(2)

	# Step 8: the advance ran, zone 2 -> 3. Held before the refill (the
	# goal's wait), still your end phase.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_explain(8)
	assert_int(you.monster_zone).is_equal(3)
	_assert_held(LessonPlayerInput.END_REFILL, HUMAN)

	# Step 9: still held at your end phase's refill (6 cards: it will draw
	# none), so the turn tracker shows your end phase.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_explain(9)
	_assert_held(LessonPlayerInput.END_REFILL, HUMAN)
	assert_int(you.hand.size()).is_equal(6)
	assert_int(gs.turn_number).is_equal(3)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.END)
	assert_int(gs.current_sub_phase).is_equal(2) # Refill Hand
	assert_array(_play.completions).is_empty()

	# Step 10: the goal; the refill drew nothing and turn 4 runs on to P2's
	# main phase, where the scripted seat (no script) is held.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(10)
	assert_int(you.hand.size()).is_equal(6)
	assert_int(gs.turn_number).is_equal(4)
	assert_int(gs.current_player_id).is_equal(SCRIPTED)
	_assert_held(LessonPlayerInput.SCRIPTED_ACTION, SCRIPTED)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	await _play.frames()
	await _play.check_back_stops_at(6, func() -> void:
		await _play.act(CardEnums.ActionType.PASS)
		await _play.frames())
