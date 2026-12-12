extends GdUnitTestSuite

## Lesson 05, Battle card (hunterdurbin/godzilla-sim-issue-tracker#165;
## script docs/tutorial/05-battle-card.md), the shipped lesson file
## assets/tutorial/lessons/05_battle_card.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). Its
## steps, 1-based as in the file:
##   1-4 explain (2, 3: Mechagodzilla and Super-X enlarged), 5 action:
##   PLAY_BATTLE Super-X (ESD02-009) into zone 2, 6 explain, 7 action: PASS
##   (End Main), 8 explain (the counter, narrated while the engine is held
##   at P1's counter check), 9 explain waiting for that counter check (the
##   retreat), 10 explain (the rank-up; the engine held before P1's
##   end-phase advance), 11 the goal, waiting for that advance. No scripted
##   opponent moves.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/05_battle_card.json"
const HUMAN := Lesson.HUMAN_SEAT
const SUPER_X := "ESD02-009"

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


## Super-X from the hand into zone index `zone_index` (0 = zone 1).
func _play_super_x(zone_index: int) -> void:
	await _play.act(CardEnums.ActionType.PLAY_BATTLE, SUPER_X, {"zone_index": zone_index})


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "explain", "explain", "action",
		"explain", "action", "explain", "explain", "explain", "explain"])
	assert_int(lesson.steps.size()).is_equal(11)


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	var countered: Array[int] = []
	_play.runner.turn_manager.events.counter_succeeded.connect(
		func(pid: int, _cp: int, _t: int, _rt: int, _et: int) -> void: countered.append(pid))

	_play.explain_through(1, 4)

	# Step 5: Super-X into zone 2 is the one game action allowed (a probe
	# with the zone not yet chosen is that action being staged).
	_play.expect_action_step(5, [
		[CardEnums.ActionType.PLAY_BATTLE, SUPER_X, {}],
		[CardEnums.ActionType.PLAY_BATTLE, SUPER_X, {"zone_index": 1}],
	])
	await _play_super_x(1)
	assert_int(_play.step()).is_equal(6)
	assert_str(CardUtils.base_id(_play.you().get_zone_top_card(1))).is_equal(SUPER_X)
	assert_int(_play.you().get_total_counter_power()).is_equal(6000)
	assert_array(_play.allowed_main_actions()).is_empty()

	# Step 7: End Main only.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_action_step(7, [[CardEnums.ActionType.PASS, "", {}]])
	await _play.act(CardEnums.ActionType.PASS)
	await _play.frames()

	# Step 8 narrates the counter before it happens: step 9's wait holds
	# the engine at P1's counter check (6000 against 6000, not yet resolved).
	assert_int(_play.step()).is_equal(8)
	assert_bool(_play.runner.can_next()).is_true()
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.COUNTER_CHECK, "seat": HUMAN})
	assert_array(countered).is_empty()
	assert_int(_play.opponent().monster_zone).is_equal(6)

	# Step 9 lets the counter run: pushed back from zone 6 to zone 5. The
	# goal's wait then holds the engine before P1's end-phase advance, so
	# steps 9-10 narrate the board the counter left.
	assert_bool(_play.runner.next()).is_true()
	assert_int(_play.step()).is_equal(9)
	assert_bool(_play.runner.can_next()).is_true()
	assert_array(countered).is_equal([HUMAN])
	assert_int(_play.opponent().monster_zone).is_equal(5)
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.END_PHASE_ADVANCE, "seat": HUMAN})

	# Step 10: rank II on top, two ranks left in the monster deck.
	assert_bool(_play.runner.next()).is_true()
	assert_int(_play.step()).is_equal(10)
	assert_str(CardUtils.base_id(_play.opponent().current_monster)).is_equal("ESD01-002")
	assert_int(_play.opponent().get_monster_rank()).is_equal(2)
	assert_int(_play.opponent().monster_deck.size()).is_equal(2)
	assert_int(_play.you().monster_zone).is_equal(4)
	assert_array(_play.completions).is_empty()

	# Step 11: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(11)


func test_another_game_action_does_not_pass_the_play_step() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(5)
	# Were the board to let it through, Super-X into zone 3 resolves but
	# is not the step's game action.
	await _play_super_x(2)
	assert_int(_play.step()).is_equal(5)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	await _play.check_back_stops_at(5, func() -> void: await _play_super_x(1))
