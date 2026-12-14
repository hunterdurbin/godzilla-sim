extends GdUnitTestSuite

## Lesson 12, Keyword: Burst (hunterdurbin/godzilla-sim-issue-tracker#172;
## script docs/tutorial/12-burst.md), the shipped lesson file
## assets/tutorial/lessons/12_burst.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). Its
## steps, 1-based as in the file:
##   1-2 explain (Godzilla(2023) 【Burst 1】 ESD01-005 and 【Burst 2】
##   ESD01-006 enlarged), 3 action: PLAY_MONSTER ESD01-005 (a Burst play:
##   rank II on rank I; its 【Enter】 makes the opponent discard to 4, the
##   scripted seat's answer inside the play's resolution), 4 explain, 5
##   explain waiting for that answer (scripted move 1, not held:
##   hunterdurbin/godzilla-sim-issue-tracker#152 row 26 amendment), 6 explain, 7 action: PASS (End Main), 8 explain waiting for
##   P1's end-phase advance (the Burst discard comes just before it, 12.5.2),
##   9 the goal, waiting for P1's end-phase refill (steps 8-9 read the board
##   the Burst discard left). Opponent script: the discard, ESD02-015.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/12_burst.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const RANK_I := "ESD01-001"
const BURST_1 := "ESD01-005"
const BURST_2 := "ESD01-006"
const DISCARDED := "ESD02-015"

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


func _play_monster(card_id: String) -> void:
	await _play.act(CardEnums.ActionType.PLAY_MONSTER, card_id)


func _ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for card: Dictionary in cards:
		out.append(CardUtils.base_id(card))
	return out


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "action", "explain", "explain",
		"explain", "action", "explain", "explain"], 1)
	assert_int(lesson.steps.size()).is_equal(9)


func test_the_preset_board_is_the_scripts() -> void:
	_play = LessonPlay.new(LESSON)
	var gs := _play.state()
	var you := _play.you()
	var opponent := _play.opponent()
	assert_int(gs.turn_number).is_equal(5)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# P1: rank I alone in zone 3, three ranks left, no rage, 6 cards in hand.
	assert_str(CardUtils.base_id(you.current_monster)).is_equal(RANK_I)
	assert_array(you.monster_stack).is_empty()
	assert_int(you.monster_zone).is_equal(3)
	assert_int(you.rage).is_equal(0)
	assert_int(you.monster_deck.size()).is_equal(3)
	assert_array(_ids(you.hand)).is_equal([BURST_1, BURST_2, "ESD01-008", "ESD01-013", "ESD01-015",
		"ESD01-009"])
	assert_int(you.main_deck.size()).is_equal(44)
	assert_array(you.discard_pile).is_empty()
	assert_bool(you.has_played_monster_this_turn).is_false()
	# P2: rank I in zone 3, 5 cards in hand.
	assert_str(CardUtils.base_id(opponent.current_monster)).is_equal("ESD02-001")
	assert_int(opponent.monster_zone).is_equal(3)
	assert_int(opponent.rage).is_equal(0)
	assert_array(_ids(opponent.hand)).is_equal(["ESD02-005", "ESD02-009", "ESD02-014", DISCARDED,
		"ESD02-006"])
	assert_int(opponent.main_deck.size()).is_equal(45)


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	var tm := _play.runner.turn_manager
	var you := _play.you()
	var opponent := _play.opponent()
	var human_prompts: Array[String] = []
	_play.runner.input.choice_opened.connect(
		func(pid: int, method: String) -> void:
			if pid == HUMAN:
				human_prompts.append(method))

	_play.explain_through(1, 2)

	# Step 3: the Burst play of ESD01-005 is the one game action allowed. At
	# rank I it is the only playable monster (ESD01-006 needs rank II), and
	# a monster play names no zone (the board sends none).
	var playable := tm.rules_engine.get_playable_monsters(you)
	assert_int(playable.size()).is_equal(1)
	assert_str(CardUtils.base_id(you.hand[playable[0]])).is_equal(BURST_1)
	_play.expect_action_step(3, [[CardEnums.ActionType.PLAY_MONSTER, BURST_1, {}]])
	await _play_monster(BURST_1)
	await _play.frames()

	# Step 4: rank II on top of rank I, +1 rage (8.5.1.1; Q105). The play
	# asked the player nothing (script Open question 2).
	assert_int(_play.step()).is_equal(4)
	assert_array(human_prompts).is_empty()
	assert_str(CardUtils.base_id(you.current_monster)).is_equal(BURST_1)
	assert_array(_ids(you.monster_stack)).is_equal([RANK_I])
	assert_int(you.rage).is_equal(1)
	assert_str(CardUtils.base_id(you.burst_monster)).is_equal(BURST_1)
	assert_array(_play.allowed_main_actions()).is_empty()

	# Step 5: its 【Enter】 already happened (Q106): the opponent discarded
	# ESD02-015, their scripted answer (Q164), down to 4 cards.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_explain(5)
	assert_int(opponent.hand.size()).is_equal(4)
	assert_array(_ids(opponent.discard_pile)).is_equal([DISCARDED])
	assert_array(_ids(opponent.hand)).not_contains([DISCARDED])

	# Step 6: one monster play per turn (8.5.2 in rules-ja; Q240).
	assert_bool(_play.runner.next()).is_true()
	_play.expect_explain(6)
	assert_bool(you.has_played_monster_this_turn).is_true()
	assert_array(tm.rules_engine.get_playable_monsters(you)).is_empty()

	# Step 7: End Main only.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_action_step(7, [[CardEnums.ActionType.PASS, "", {}]])
	await _play.act(CardEnums.ActionType.PASS)
	await _play.frames()

	# Step 8 shows at P1's end-phase advance, after the Burst discard
	# (12.5.2; Q142): ESD01-005 in the discard pile, rank I on top again, the
	# rage kept (3.4.1). The advance runs; the goal's wait holds the engine
	# before the end-phase refill, so steps 8-9 read that board.
	assert_int(_play.step()).is_equal(8)
	assert_bool(_play.runner.can_next()).is_true()
	assert_array(_ids(you.discard_pile)).is_equal([BURST_1])
	assert_str(CardUtils.base_id(you.current_monster)).is_equal(RANK_I)
	assert_array(you.monster_stack).is_empty()
	assert_dict(you.burst_monster).is_empty()
	assert_int(you.rage).is_equal(1)
	assert_int(you.monster_zone).is_equal(4)
	assert_int(_play.state().current_player_id).is_equal(HUMAN)
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.END_REFILL, "seat": HUMAN})
	# Its 【Enter】 did not happen again (12.5.3; Q107, Q144).
	assert_int(opponent.hand.size()).is_equal(4)
	assert_array(_play.completions).is_empty()

	# Step 9: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(9)
	assert_array(human_prompts).is_empty()


func test_another_game_action_does_not_pass_the_play_step() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(3)
	# Were the board to let it through, Gain Rage with ESD01-005 resolves but
	# is not the step's game action.
	await _play.act(CardEnums.ActionType.GAIN_RAGE, BURST_1)
	assert_int(_play.step()).is_equal(3)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	await _play.check_back_stops_at(3, func() -> void: await _play_monster(BURST_1))
