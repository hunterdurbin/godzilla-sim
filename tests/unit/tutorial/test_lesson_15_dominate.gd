extends GdUnitTestSuite

## Lesson 15, Keyword: Dominate (hunterdurbin/godzilla-sim-issue-tracker#175;
## script docs/tutorial/15-dominate.md), the shipped lesson file
## assets/tutorial/lessons/15_dominate.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). Its
## steps, 1-based as in the file:
##   1 explain (Godzilla(2023) enlarged), 2 explain (zone 4 against zone 5:
##   Dominate off), 3 action: INVADE discarding Humanity's Crime and
##   Punishment (ESD03-008), 4 explain (zone 5 against zone 5: Dominate on,
##   5000), 5 action: PASS (End Main), 6 explain waiting for P1's counter
##   check (reaching it lets the counter run: no retreat from zone 5,
##   rank-up), 7 the goal, waiting for P1's end-phase advance (holds the
##   board still through step 6). No scripted opponent moves.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/15_dominate.json"
const HUMAN := Lesson.HUMAN_SEAT
const GODZILLA_2023 := "ESD03-006"
const CRIME_AND_PUNISHMENT := "ESD03-008"
const GODZILLA_2026_BATTLE := "ESD03-007"
const ZONE_1 := 0

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


## P1's counter numbers against P2's monster, as P1's counter phase sums
## them (RulesEngine, which CPDisplay and RageDisplay read too): total_cp
## with card bonuses such as Dominate (7.4.2, 12.10.2), threat with rage.
func _counter_numbers() -> Dictionary:
	return _play.runner.turn_manager.rules_engine.compute_counter_numbers(_play.state())


## 【Dominate】 is active for P1 (12.10.2: your zone >= the opponent's).
func _dominating() -> bool:
	return TriggerFilters.is_dominate(_play.you().monster_zone, _play.opponent().monster_zone)


## Invade, discarding the hand card `card_id`.
func _invade(card_id: String) -> void:
	await _play.act(CardEnums.ActionType.INVADE, card_id)
	await _play.frames()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "action", "explain",
		"action", "explain", "explain"])
	assert_int(lesson.steps.size()).is_equal(7)


func test_the_preset_board_is_the_scripts() -> void:
	_play = LessonPlay.new(LESSON)
	var gs := _play.state()
	var you := _play.you()
	var opponent := _play.opponent()
	assert_int(gs.turn_number).is_equal(9)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# You: rank II in zone 4, behind their zone 5, so Godzilla(2023) in
	# zone 1 has no Dominate bonus (2000 only).
	assert_int(you.monster_zone).is_equal(4)
	assert_int(you.get_monster_rank()).is_equal(2)
	assert_int(you.monster_deck.size()).is_equal(2)
	assert_bool(_dominating()).is_false()
	assert_str(CardUtils.base_id(you.get_zone_top_card(ZONE_1))).is_equal(GODZILLA_2023)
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

	_play.explain_through(1, 2)

	# Step 3: Invade discarding Humanity's Crime and Punishment only (the
	# Godzilla(2026) battle card also has a 1, and is refused).
	_play.expect_action_step(3, [[CardEnums.ActionType.INVADE, CRIME_AND_PUNISHMENT, {}]])
	await _invade(CRIME_AND_PUNISHMENT)

	# Step 4: zone 5 against zone 5, Dominate on: 2000 + 3000 (12.10.2).
	_play.expect_explain(4)
	assert_int(you.monster_zone).is_equal(5)
	assert_bool(_dominating()).is_true()
	assert_str(CardUtils.base_id(you.get_zone_top_card(ZONE_1))).is_equal(GODZILLA_2023)
	assert_int(_counter_numbers()["total_cp"]).is_equal(5000)
	assert_int(_counter_numbers()["threat"]).is_equal(5000)
	assert_str(CardUtils.base_id(you.discard_pile.back())).is_equal(CRIME_AND_PUNISHMENT)
	# ESD03-001's 【When Invading】 sits under the stack (3.2.3.1): no rage.
	assert_int(you.rage).is_equal(0)

	# Step 5: End Main only.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_action_step(5, [[CardEnums.ActionType.PASS, "", {}]])
	await _play.act(CardEnums.ActionType.PASS)
	await _play.frames()

	# Step 6 waits for P1's counter check and lets it run: 5000 against
	# 5000 counters (Q88). Zone 5 doesn't move back (Q91), it ranks up to
	# its only candidate, Aggregate Form. The goal's wait then holds the
	# engine before P1's end-phase advance.
	_play.expect_explain(6)
	assert_array(countered).is_equal([HUMAN])
	assert_int(opponent.monster_zone).is_equal(5)
	assert_str(CardUtils.base_id(opponent.current_monster)).is_equal("ESD04-002")
	assert_int(opponent.get_monster_rank()).is_equal(2)
	assert_int(opponent.monster_deck.size()).is_equal(2)
	assert_int(you.monster_zone).is_equal(5)
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.END_PHASE_ADVANCE, "seat": HUMAN})
	assert_array(_play.completions).is_empty()

	# Step 7: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(7)


func test_another_game_action_does_not_pass_the_invade_step() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(3)
	# Were the board to let it through, invading by discarding the
	# Godzilla(2026) battle card resolves but is not the step's game action.
	await _invade(GODZILLA_2026_BATTLE)
	assert_int(_play.step()).is_equal(3)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	await _play.check_back_stops_at(3, func() -> void: await _invade(CRIME_AND_PUNISHMENT))
