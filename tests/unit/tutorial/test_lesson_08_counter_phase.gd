extends GdUnitTestSuite

## Lesson 08, Counter phase (hunterdurbin/godzilla-sim-issue-tracker#168;
## script docs/tutorial/08-counter-phase.md), the shipped lesson file
## assets/tutorial/lessons/08_counter_phase.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). Its
## steps, 1-based as in the file:
##   1-5 explain (4: the zone 8 Mechagodzilla enlarged), 6 action:
##   PLAY_BATTLE Mechagodzilla(1993) (ESD02-012) into zone 2, 7 explain,
##   8 action: PASS (End Main), 9 explain (the counter's retreat, narrated
##   while the engine is held at P1's counter check), 10 explain waiting
##   for that counter check (reaching it lets the counter run: the retreat,
##   then no rank V, so the game ends), 11 the goal, waiting for that game
##   over (P1 wins). No scripted opponent moves.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/08_counter_phase.json"
const HUMAN := Lesson.HUMAN_SEAT
const MECHAGODZILLA := "ESD02-012"

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


## The hand's Mechagodzilla into zone index `zone_index` (0 = zone 1).
func _play_mechagodzilla(zone_index: int) -> void:
	await _play.act(CardEnums.ActionType.PLAY_BATTLE, MECHAGODZILLA, {"zone_index": zone_index})


## P1's counter numbers against P2's monster, as P1's counter phase sums
## them (RulesEngine, which CPDisplay and RageDisplay read too): total_cp
## with card bonuses (7.4.2, 10.8.1.5), threat with rage (3.4.5).
func _counter_numbers() -> Dictionary:
	return _play.runner.turn_manager.rules_engine.compute_counter_numbers(_play.state())


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "explain", "explain", "explain",
		"action", "explain", "action", "explain", "explain", "explain"])
	assert_int(lesson.steps.size()).is_equal(11)


func test_the_preset_board_matches_the_script() -> void:
	_play = LessonPlay.new(LESSON)
	var gs := _play.state()
	assert_int(gs.turn_number).is_equal(21)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# P1: rank III in zone 5, battle cards in zones 1, 3, 4 and 8.
	assert_int(_play.you().monster_zone).is_equal(5)
	assert_int(_play.you().get_monster_rank()).is_equal(3)
	assert_int(_play.you().hand.size()).is_equal(9)
	assert_str(CardUtils.base_id(_play.you().get_zone_top_card(7))).is_equal(MECHAGODZILLA)
	# P2: rank IV in zone 7, monster deck empty, rage 1.
	assert_int(_play.opponent().monster_zone).is_equal(7)
	assert_int(_play.opponent().get_monster_rank()).is_equal(4)
	assert_array(_play.opponent().monster_deck).is_empty()
	assert_int(_play.opponent().rage).is_equal(1)
	# Steps 2-3: 38000 + 5000 rage = 43000 threat; 13000 + 5000 + 3000 +
	# 10000 (the zone 8 Mechagodzilla's +5000, step 4) = 31000 counter power.
	var numbers := _counter_numbers()
	assert_int(numbers["threat"]).is_equal(43000)
	assert_int(numbers["total_cp"]).is_equal(31000)


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	var tm := _play.runner.turn_manager
	var opponent := _play.opponent()
	var countered: Array[int] = []
	tm.events.counter_succeeded.connect(
		func(pid: int, _cp: int, _t: int, _rt: int, _et: int) -> void: countered.append(pid))
	var winners: Array[int] = []
	tm.game_ended.connect(func(winner_id: int, _reason: String) -> void: winners.append(winner_id))

	_play.explain_through(1, 5)

	# Step 6: Mechagodzilla into zone 2 is the one game action allowed (a
	# probe with the zone not yet chosen is that action being staged).
	_play.expect_action_step(6, [
		[CardEnums.ActionType.PLAY_BATTLE, MECHAGODZILLA, {}],
		[CardEnums.ActionType.PLAY_BATTLE, MECHAGODZILLA, {"zone_index": 1}],
	])
	await _play_mechagodzilla(1)

	# Step 7: both bonuses in zone 2, 31000 + 13000 = 44000 against 43000.
	assert_int(_play.step()).is_equal(7)
	assert_str(CardUtils.base_id(_play.you().get_zone_top_card(1))).is_equal(MECHAGODZILLA)
	var numbers := _counter_numbers()
	assert_int(numbers["total_cp"]).is_equal(44000)
	assert_int(numbers["threat"]).is_equal(43000)
	assert_array(_play.allowed_main_actions()).is_empty()

	# Step 8: End Main only.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_action_step(8, [[CardEnums.ActionType.PASS, "", {}]])
	await _play.act(CardEnums.ActionType.PASS)
	await _play.frames()

	# Step 9 narrates the counter before it happens: step 10's wait holds
	# the engine at P1's counter check (44000 against 43000, not yet run).
	assert_int(_play.step()).is_equal(9)
	assert_bool(_play.runner.can_next()).is_true()
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.COUNTER_CHECK, "seat": HUMAN})
	assert_array(countered).is_empty()
	assert_int(opponent.monster_zone).is_equal(7)
	assert_bool(tm.is_game_over).is_false()

	# Step 10 lets the counter run: pushed back from zone 7 to zone 4, then
	# no rank V, so P1 wins by countering (5.15.1.2.1, 5.15.1.2.2).
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	assert_int(_play.step()).is_equal(10)
	assert_bool(_play.runner.can_next()).is_true()
	assert_array(countered).is_equal([HUMAN])
	assert_int(opponent.monster_zone).is_equal(4)
	assert_int(opponent.get_monster_rank()).is_equal(4)
	assert_array(opponent.monster_deck).is_empty()
	assert_bool(tm.is_game_over).is_true()
	assert_array(winners).is_equal([HUMAN])
	assert_array(_play.completions).is_empty()

	# Step 11: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(11)


func test_another_zone_does_not_pass_the_play_step() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(6)
	# Were the board to let it through, Mechagodzilla into zone 6 resolves
	# but is not the step's game action.
	await _play_mechagodzilla(5)
	assert_int(_play.step()).is_equal(6)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	await _play.check_back_stops_at(6, func() -> void: await _play_mechagodzilla(1))
