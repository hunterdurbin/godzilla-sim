extends GdUnitTestSuite

## Lesson 11, Keyword: Awakening (hunterdurbin/godzilla-sim-issue-tracker#171;
## script docs/tutorial/11-awakening.md), the shipped lesson file
## assets/tutorial/lessons/11_awakening.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). Its
## steps, 1-based as in the file:
##   1 explain (Reinforcements enlarged), 2 explain, 3 explain (Operation
##   Wadatsumi enlarged), 4 action: INVADE discarding Operation Wadatsumi
##   (ESD01-015), 5 explain (Reinforcements awake: 5000), 6 action: PASS
##   (End Main), 7 explain waiting for P1's counter check (reaching it lets
##   the counter run: no retreat from zone 5, rank-up), 8 the goal, waiting
##   for P1's end-phase advance (holds the board still through step 7). No
##   scripted opponent moves.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/11_awakening.json"
const HUMAN := Lesson.HUMAN_SEAT
const REINFORCEMENTS := "ESD01-009"
const WADATSUMI := "ESD01-015"
const SHINSEIMARU := "ESD01-008"
const ZONE_1 := 0

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


## P1's counter numbers against P2's monster, as P1's counter phase sums
## them (RulesEngine, which CPDisplay and RageDisplay read too): total_cp
## with card bonuses such as Awakening (7.4.2, 12.4.2), threat with rage.
func _counter_numbers() -> Dictionary:
	return _play.runner.turn_manager.rules_engine.compute_counter_numbers(_play.state())


## Invade, discarding the hand card `card_id`.
func _invade(card_id: String) -> void:
	await _play.act(CardEnums.ActionType.INVADE, card_id)
	await _play.frames()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "explain", "action",
		"explain", "action", "explain", "explain"])
	assert_int(lesson.steps.size()).is_equal(8)


func test_the_preset_board_is_the_scripts() -> void:
	_play = LessonPlay.new(LESSON)
	var gs := _play.state()
	var you := _play.you()
	var opponent := _play.opponent()
	assert_int(gs.turn_number).is_equal(5)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# You: zone 3, so Reinforcements in zone 1 is asleep (2000 only).
	assert_int(you.monster_zone).is_equal(3)
	assert_bool(you.is_awakening(4)).is_false()
	assert_str(CardUtils.base_id(you.get_zone_top_card(ZONE_1))).is_equal(REINFORCEMENTS)
	assert_int(_counter_numbers()["total_cp"]).is_equal(2000)
	assert_int(_counter_numbers()["threat"]).is_equal(5000)
	assert_int(you.hand.size()).is_equal(6)
	assert_int(you.rage).is_equal(0)
	# Them: Destoroyah Juvenile Form in zone 5, threat 5000, no rage.
	assert_int(opponent.monster_zone).is_equal(5)
	assert_int(opponent.get_monster_rank()).is_equal(1)
	assert_int(opponent.get_threat_level()).is_equal(5000)
	assert_int(opponent.hand.size()).is_equal(5)
	assert_int(opponent.monster_deck.size()).is_equal(3)


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	var you := _play.you()
	var opponent := _play.opponent()
	var countered: Array[int] = []
	_play.runner.turn_manager.events.counter_succeeded.connect(
		func(pid: int, _cp: int, _t: int, _rt: int, _et: int) -> void: countered.append(pid))

	_play.explain_through(1, 3)

	# Step 4: Invade discarding Operation Wadatsumi only (Shinseimaru also
	# has a 1, and is refused).
	_play.expect_action_step(4, [[CardEnums.ActionType.INVADE, WADATSUMI, {}]])
	await _invade(WADATSUMI)

	# Step 5: zone 4, Reinforcements awake: 2000 + 3000 (12.4.2).
	_play.expect_explain(5)
	assert_int(you.monster_zone).is_equal(4)
	assert_bool(you.is_awakening(4)).is_true()
	assert_str(CardUtils.base_id(you.get_zone_top_card(ZONE_1))).is_equal(REINFORCEMENTS)
	assert_int(_counter_numbers()["total_cp"]).is_equal(5000)
	assert_int(_counter_numbers()["threat"]).is_equal(5000)
	assert_str(CardUtils.base_id(you.discard_pile.back())).is_equal(WADATSUMI)

	# Step 6: End Main only.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_action_step(6, [[CardEnums.ActionType.PASS, "", {}]])
	await _play.act(CardEnums.ActionType.PASS)
	await _play.frames()

	# Step 7 waits for P1's counter check and lets it run: 5000 against
	# 5000 counters (Q88). Zone 5 doesn't move back (Q91), it ranks up to
	# its only candidate, Aggregate Form. The goal's wait then holds the
	# engine before P1's end-phase advance.
	_play.expect_explain(7)
	assert_array(countered).is_equal([HUMAN])
	assert_int(opponent.monster_zone).is_equal(5)
	assert_str(CardUtils.base_id(opponent.current_monster)).is_equal("ESD04-002")
	assert_int(opponent.get_monster_rank()).is_equal(2)
	assert_int(opponent.monster_deck.size()).is_equal(2)
	assert_int(you.monster_zone).is_equal(4)
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.END_PHASE_ADVANCE, "seat": HUMAN})
	assert_array(_play.completions).is_empty()

	# Step 8: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(8)


func test_another_game_action_does_not_pass_the_invade_step() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(4)
	# Were the board to let it through, invading by discarding Shinseimaru
	# resolves but is not the step's game action.
	await _invade(SHINSEIMARU)
	assert_int(_play.step()).is_equal(4)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	await _play.check_back_stops_at(4, func() -> void: await _invade(WADATSUMI))
