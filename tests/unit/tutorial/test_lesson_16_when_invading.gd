extends GdUnitTestSuite

## Lesson 16, Keyword: When Invading (hunterdurbin/godzilla-sim-issue-tracker#176;
## script docs/tutorial/16-when-invading.md), the shipped lesson file
## assets/tutorial/lessons/16_when_invading.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). Its
## steps, 1-based as in the file:
##   1 explain (their threat with rage, your counter power), 2 explain
##   (Godzilla(1993) enlarged), 3 action: INVADE discarding Destoroyah
##   Perfect Form (ESD02-013, a 2; its two When Invading copies open no
##   choice), 4 explain (zone 5, their rage 2 → 0),
##   5 action: PASS (End Main), 6 explain waiting for P1's counter check
##   (reaching it lets the counter run: zone 6 → 5, rank-up), 7 the goal,
##   waiting for P1's end-phase advance (holds the board still through
##   step 6). No scripted opponent moves.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/16_when_invading.json"
const HUMAN := Lesson.HUMAN_SEAT
const GODZILLA_1993 := "ESD02-005"
const DESTOROYAH := "ESD02-013"
const HEAT_RAY := "ESD01-016"
const MOTHRA_IMAGO := "ESD02-010"
const SUPER_X := "ESD02-009"
const ZONE_1 := 0
const ZONE_2 := 1

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


## P1's counter numbers against P2's monster, as P1's counter phase sums
## them (RulesEngine, which CPDisplay and RageDisplay read too): total_cp,
## and threat with rage (3.4.5, 7.4.2; Q79).
func _counter_numbers() -> Dictionary:
	return _play.runner.turn_manager.rules_engine.compute_counter_numbers(_play.state())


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
	assert_int(gs.turn_number).is_equal(17)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# You: Godzilla(1993) on top in zone 3, Mothra(imago) and Super-X: 8000.
	assert_int(you.monster_zone).is_equal(3)
	assert_str(CardUtils.base_id(you.current_monster)).is_equal(GODZILLA_1993)
	assert_str(CardUtils.base_id(you.get_zone_top_card(ZONE_1))).is_equal(MOTHRA_IMAGO)
	assert_str(CardUtils.base_id(you.get_zone_top_card(ZONE_2))).is_equal(SUPER_X)
	assert_int(you.hand.size()).is_equal(7)
	assert_int(you.rage).is_equal(0)
	assert_int(you.monster_deck.size()).is_equal(1)
	# Them: Godzilla(2023) rank II in zone 6, 8000 + 2 rage = 18000.
	assert_int(opponent.monster_zone).is_equal(6)
	assert_int(opponent.get_monster_rank()).is_equal(2)
	assert_int(opponent.rage).is_equal(2)
	assert_int(opponent.hand.size()).is_equal(5)
	assert_int(opponent.monster_deck.size()).is_equal(2)
	assert_int(_counter_numbers()["total_cp"]).is_equal(8000)
	assert_int(_counter_numbers()["threat"]).is_equal(18000)


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	var you := _play.you()
	var opponent := _play.opponent()
	var countered: Array[int] = []
	_play.runner.turn_manager.events.counter_succeeded.connect(
		func(pid: int, _cp: int, _t: int, _rt: int, _et: int) -> void: countered.append(pid))

	_play.explain_through(1, 2)

	# Step 3: Invade discarding Destoroyah Perfect Form only (the 1s, such
	# as Heat Ray, are refused). Its two When Invading copies play alike, so
	# they open no choice, not even an order prompt (Q382; the board would
	# park one, which the step refuses).
	_play.expect_action_step(3, [[CardEnums.ActionType.INVADE, DESTOROYAH, {}]])
	var opened: Array[String] = []
	var on_opened := func(_seat: int, kind: String) -> void: opened.append(kind)
	_play.runner.input.choice_opened.connect(on_opened)
	await _invade(DESTOROYAH)
	_play.runner.input.choice_opened.disconnect(on_opened)
	assert_array(opened).is_empty()

	# Step 4: zone 3 → 5, then When Invading twice: their rage 2 → 0, their
	# threat back to 8000 (12.3.2, 3.4.4; Q45, Q382).
	_play.expect_explain(4)
	assert_int(you.monster_zone).is_equal(5)
	assert_int(opponent.rage).is_equal(0)
	assert_int(_counter_numbers()["threat"]).is_equal(8000)
	assert_int(_counter_numbers()["total_cp"]).is_equal(8000)
	assert_str(CardUtils.base_id(you.discard_pile.back())).is_equal(DESTOROYAH)

	# Step 5: End Main only.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_action_step(5, [[CardEnums.ActionType.PASS, "", {}]])
	await _play.act(CardEnums.ActionType.PASS)
	await _play.frames()

	# Step 6 waits for P1's counter check and lets it run: 8000 against
	# 8000 counters (Q88). Zone 6 moves back to 5, then it ranks up to
	# Godzilla(2023) rank III (5.15.1.1, 5.15.1.2; Q89). The goal's wait
	# then holds the engine before P1's end-phase advance.
	_play.expect_explain(6)
	assert_array(countered).is_equal([HUMAN])
	assert_int(opponent.monster_zone).is_equal(5)
	assert_str(CardUtils.base_id(opponent.current_monster)).is_equal("ESD01-003")
	assert_int(opponent.get_monster_rank()).is_equal(3)
	assert_int(opponent.monster_deck.size()).is_equal(1)
	assert_int(you.monster_zone).is_equal(5)
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.END_PHASE_ADVANCE, "seat": HUMAN})
	assert_array(_play.completions).is_empty()

	# Step 7: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(7)


func test_invading_one_zone_reduces_their_rage_once_and_does_not_pass_the_step() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(3)
	# Were the board to let it through, invading by discarding Heat Ray (a
	# 1) resolves but is not the step's game action; its one zone fires
	# When Invading once.
	await _invade(HEAT_RAY)
	assert_int(_play.step()).is_equal(3)
	assert_int(_play.you().monster_zone).is_equal(4)
	assert_int(_play.opponent().rage).is_equal(1)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	await _play.check_back_stops_at(3, func() -> void: await _invade(DESTOROYAH))
