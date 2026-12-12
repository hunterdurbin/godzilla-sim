extends GdUnitTestSuite

## Lesson 07, Monster card and rank-up
## (hunterdurbin/godzilla-sim-issue-tracker#167; script
## docs/tutorial/07-monster-card-and-rank-up.md), the shipped lesson file
## assets/tutorial/lessons/07_monster_card_and_rank_up.json played headless
## through LessonRunner from step 1 to its goal
## (tests/fixtures/lesson_play.gd). Its steps, 1-based as in the file:
##   1-3 explain (2, 3: Godzilla(1993) and Godzilla(1995) enlarged),
##   4 action: PLAY_MONSTER Godzilla(1993) (ESD02-005), 5 explain, 6 action:
##   PASS (End Main), 7 explain waiting for P1's end-phase advance (zone 6
##   -> 7), 8 explain waiting for the opponent's move 1 (Godzilla(2023)
##   into its zone 8), 9 explain waiting for P2's counter check (the
##   counter: P1 pushed back to zone 4; the rank-up prompt opens), 10
##   explain (rank-up), 11 action: the rank-up pick, Godzilla(1994)
##   (ESD02-004), 12 explain, 13 the goal, waiting for P2's end-phase
##   advance (the board stays as the rank-up left it through steps 12-13).
##   Opponent script: PLAY_BATTLE ESD01-012 into zone 8, PASS.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/07_monster_card_and_rank_up.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const GODZILLA_1993 := "ESD02-005"
const GODZILLA_1994 := "ESD02-004"

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


## Play the hand monster `card_id` on top of the invading monster.
func _play_monster(card_id: String) -> void:
	await _play.act(CardEnums.ActionType.PLAY_MONSTER, card_id)


## Answer the open rank-up prompt with the monster-deck card `card_id`, as
## the board does (SignalPlayerInput.resolve_monster_rankup).
func _pick_rank_up(card_id: String) -> void:
	var index := -1
	for i in range(_play.you().monster_deck.size()):
		if CardUtils.base_id(_play.you().monster_deck[i]) == card_id:
			index = i
	_play.runner.input.resolve_monster_rankup(index)
	await _play.frames()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "explain", "action", "explain",
		"action", "explain", "explain", "explain", "explain", "action", "explain", "explain"], 2)
	assert_int(lesson.steps.size()).is_equal(13)


func test_the_preset_board_is_the_scripts() -> void:
	_play = LessonPlay.new(LESSON)
	var gs := _play.state()
	var you := _play.you()
	var opponent := _play.opponent()
	assert_int(gs.turn_number).is_equal(15)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# P1: rank III over II over I in zone 6, rank IV left, no rage.
	assert_str(CardUtils.base_id(you.current_monster)).is_equal("ESD02-003")
	var under: Array[String] = []
	for card in you.monster_stack:
		under.append(CardUtils.base_id(card))
	assert_array(under).is_equal(["ESD02-002", "ESD02-001"])
	assert_int(you.monster_zone).is_equal(6)
	assert_int(you.rage).is_equal(0)
	assert_int(you.monster_deck.size()).is_equal(1)
	assert_int(you.hand.size()).is_equal(7)
	assert_int(you.main_deck.size()).is_equal(37)
	assert_int(you.discard_pile.size()).is_equal(6)
	# P2: rank II in zone 5, four battle cards: 15000 counter power.
	assert_str(CardUtils.base_id(opponent.current_monster)).is_equal("ESD01-002")
	assert_int(opponent.monster_zone).is_equal(5)
	assert_int(opponent.get_total_counter_power()).is_equal(15000)
	assert_int(opponent.main_deck.size()).is_equal(38)
	assert_int(opponent.hand.size()).is_equal(5)


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	var tm := _play.runner.turn_manager
	var you := _play.you()
	var opponent := _play.opponent()
	var countered: Array[int] = []
	tm.events.counter_succeeded.connect(
		func(pid: int, _cp: int, _t: int, _rt: int, _et: int) -> void: countered.append(pid))
	var game_overs: Array[int] = []
	tm.game_ended.connect(func(winner: int, _reason: String) -> void: game_overs.append(winner))
	# The board's listener: with none, SignalPlayerInput answers the
	# rank-up itself (its default) instead of asking the player.
	var rank_up_offers: Array[Array] = []
	_play.runner.input.monster_rankup_requested.connect(
		func(pid: int, monsters: Array[Dictionary], valid: Array[int], _prompt: String) -> void:
			var offered: Array[String] = []
			for i in valid:
				offered.append(CardUtils.base_id(monsters[i]))
			rank_up_offers.append([pid, offered]))

	_play.explain_through(1, 3)

	# Step 4: Godzilla(1993) from the hand is the one game action allowed
	# (Godzilla(1994) and (1995), rank IV, are not). A monster play names
	# no zone (the board sends none).
	var playable := tm.rules_engine.get_playable_monsters(you)
	assert_int(playable.size()).is_equal(1)
	assert_str(CardUtils.base_id(you.hand[playable[0]])).is_equal(GODZILLA_1993)
	_play.expect_action_step(4, [[CardEnums.ActionType.PLAY_MONSTER, GODZILLA_1993, {}]])
	await _play_monster(GODZILLA_1993)

	# Step 5: on top of the stack, +1 rage: 20000 + 5000.
	assert_int(_play.step()).is_equal(5)
	assert_str(CardUtils.base_id(you.current_monster)).is_equal(GODZILLA_1993)
	assert_int(you.monster_stack.size()).is_equal(3)
	assert_int(you.rage).is_equal(1)
	assert_int(you.get_threat_level()).is_equal(25000)
	assert_array(_play.allowed_main_actions()).is_empty()

	# Step 6: End Main only; one monster play per turn (8.5.2 in rules-ja).
	assert_bool(_play.runner.next()).is_true()
	assert_bool(you.has_played_monster_this_turn).is_true()
	assert_array(tm.rules_engine.get_playable_monsters(you)).is_empty()
	_play.expect_action_step(6, [[CardEnums.ActionType.PASS, "", {}]])
	await _play.act(CardEnums.ActionType.PASS)
	await _play.frames()

	# Step 7 shows at P1's end-phase advance and lets it run: zone 6 -> 7.
	# Step 8's wait then holds P2 before its first scripted move.
	assert_int(_play.step()).is_equal(7)
	assert_bool(_play.runner.can_next()).is_true()
	assert_int(you.monster_zone).is_equal(7)
	assert_array(countered).is_empty()
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.SCRIPTED_ACTION, "seat": SCRIPTED})
	assert_int(_play.state().turn_number).is_equal(16)
	assert_int(opponent.zones[7].size()).is_equal(0)

	# Step 8: the opponent's Godzilla(2023) in its zone 8 (7000 + 3000);
	# counter power 25000. Step 9's wait holds P2's counter check.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	assert_int(_play.step()).is_equal(8)
	assert_bool(_play.runner.can_next()).is_true()
	assert_str(CardUtils.base_id(opponent.get_zone_top_card(7))).is_equal("ESD01-012")
	var numbers := RulesEngine.counter_numbers(tm.effect_handler.queries, opponent, you)
	assert_int(numbers["total_cp"]).is_equal(25000)
	assert_int(numbers["threat"]).is_equal(25000)
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.COUNTER_CHECK, "seat": SCRIPTED})
	assert_array(countered).is_empty()
	assert_array(_play.allowed_main_actions()).is_empty()

	# Step 9 lets the counter run: 25000 against 25000, pushed back from
	# zone 7 to zone 4; the rank-up prompt is open, not yet answerable.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_explain(9)
	assert_array(countered).is_equal([SCRIPTED])
	assert_int(you.monster_zone).is_equal(4)
	assert_str(CardUtils.base_id(you.current_monster)).is_equal(GODZILLA_1993)
	assert_array(_play.runner.input.pending_kinds()).contains(["monster_rankup"])
	assert_array(rank_up_offers).is_equal([[HUMAN, [GODZILLA_1994]]])

	# Step 10 narrates the rank-up the prompt waits for.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_explain(10)

	# Step 11: the rank-up pick, Godzilla(1994) only; no main-phase action.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_action_step(11, [], [{"choice": "choose_rankup", "card": GODZILLA_1994}])
	await _pick_rank_up(GODZILLA_1994)

	# Step 12: rank IV on top, the monster deck empty, the rage kept (3.4.1):
	# 35000 + 5000. The goal's wait holds P2's end-phase advance.
	assert_int(_play.step()).is_equal(12)
	assert_str(CardUtils.base_id(you.current_monster)).is_equal(GODZILLA_1994)
	assert_int(you.get_monster_rank()).is_equal(4)
	assert_int(you.monster_zone).is_equal(4)
	assert_bool(you.monster_deck.is_empty()).is_true()
	assert_int(you.rage).is_equal(1)
	assert_int(you.get_threat_level()).is_equal(40000)
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.END_PHASE_ADVANCE, "seat": SCRIPTED})
	assert_array(_play.completions).is_empty()

	# Step 13: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(13)
	assert_array(game_overs).is_empty()


func test_another_monster_does_not_pass_the_play_step() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(4)
	# Were the board to let it through, Gain Rage with Godzilla(1993)
	# resolves but is not the step's game action.
	await _play.act(CardEnums.ActionType.GAIN_RAGE, GODZILLA_1993)
	assert_int(_play.step()).is_equal(4)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	await _play.check_back_stops_at(4, func() -> void: await _play_monster(GODZILLA_1993))
