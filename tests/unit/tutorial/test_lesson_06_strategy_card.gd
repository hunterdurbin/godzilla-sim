extends GdUnitTestSuite

## Lesson 06, Strategy card (hunterdurbin/godzilla-sim-issue-tracker#166;
## script docs/tutorial/06-strategy-card.md), the shipped lesson file
## assets/tutorial/lessons/06_strategy_card.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). Its
## steps, 1-based as in the file:
##   1-4 explain (2, 3: Burning Godzilla's Rampage and Heat Ray enlarged),
##   5 action: PLAY_STRATEGY Heat Ray (ESD01-016) into strategy zone 1
##   (strategy_index 0; both are free, so the player picks,
##   hunterdurbin/godzilla-sim-issue-tracker#189), 6-7 explain (the zone 8
##   Shinseimaru destroyed, Heat Ray in Strategy1), 8 the goal. No waits, no
##   scripted opponent moves.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/06_strategy_card.json"
const HUMAN := Lesson.HUMAN_SEAT
const HEAT_RAY := "ESD01-016"
const SHINSEIMARU := "ESD01-008"

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


## Heat Ray from the hand into strategy zone index `strategy_index` (0 =
## Strategy1).
func _play_heat_ray(strategy_index: int) -> void:
	await _play.act(CardEnums.ActionType.PLAY_STRATEGY, HEAT_RAY, {"strategy_index": strategy_index})


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "explain", "explain", "action",
		"explain", "explain", "explain"])
	assert_int(lesson.steps.size()).is_equal(8)


func test_the_preset_board_is_the_scripts() -> void:
	_play = LessonPlay.new(LESSON)
	var gs := _play.state()
	assert_int(gs.turn_number).is_equal(5)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(_play.you().monster_zone).is_equal(3)
	assert_int(_play.opponent().monster_zone).is_equal(3)
	# Shinseimaru in their zones 4 and 8; both of your strategy zones free.
	assert_str(CardUtils.base_id(_play.opponent().get_zone_top_card(3))).is_equal(SHINSEIMARU)
	assert_str(CardUtils.base_id(_play.opponent().get_zone_top_card(7))).is_equal(SHINSEIMARU)
	assert_bool(_play.you().strategy_zones[0].is_empty()).is_true()
	assert_bool(_play.you().strategy_zones[1].is_empty()).is_true()
	assert_int(_play.you().hand.size()).is_equal(6)
	assert_array(_play.opponent().discard_pile).is_empty()


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	var opponent := _play.opponent()

	_play.explain_through(1, 4)

	# Step 5: Heat Ray into Strategy1 is the one game action allowed (a probe
	# with the strategy zone not yet chosen is that action being staged).
	_play.expect_action_step(5, [
		[CardEnums.ActionType.PLAY_STRATEGY, HEAT_RAY, {}],
		[CardEnums.ActionType.PLAY_STRATEGY, HEAT_RAY, {"strategy_index": 0}],
	])
	await _play_heat_ray(0)
	await _play.frames()

	# Step 6: the zone 8 Shinseimaru destroyed; the zone 4 one (another
	# column) stays.
	assert_int(_play.step()).is_equal(6)
	assert_bool(opponent.zones[7].is_empty()).is_true()
	assert_str(CardUtils.base_id(opponent.get_zone_top_card(3))).is_equal(SHINSEIMARU)
	assert_int(opponent.discard_pile.size()).is_equal(1)
	assert_str(CardUtils.base_id(opponent.discard_pile[0])).is_equal(SHINSEIMARU)
	assert_array(_play.allowed_main_actions()).is_empty()

	# Step 7: Heat Ray stays in Strategy1.
	assert_bool(_play.runner.next()).is_true()
	assert_int(_play.step()).is_equal(7)
	assert_str(CardUtils.base_id(_play.you().strategy_zones[0])).is_equal(HEAT_RAY)
	assert_bool(_play.you().strategy_zones[1].is_empty()).is_true()
	assert_array(_play.completions).is_empty()

	# Step 8: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(8)


func test_another_strategy_zone_does_not_pass_the_play_step() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(5)
	# Were the board to let it through, Heat Ray into Strategy2 resolves but
	# is not the step's game action.
	await _play_heat_ray(1)
	await _play.frames()
	assert_int(_play.step()).is_equal(5)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	await _play.check_back_stops_at(5, func() -> void:
		await _play_heat_ray(0)
		await _play.frames())
