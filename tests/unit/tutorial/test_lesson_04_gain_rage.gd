extends GdUnitTestSuite

## Lesson 04, Gain rage (hunterdurbin/godzilla-sim-issue-tracker#164;
## script docs/tutorial/04-gain-rage.md), the shipped lesson file
## assets/tutorial/lessons/04_gain_rage.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). Its
## steps, 1-based as in the file:
##   1-2 explain, 3 explain (Godzilla(1995) enlarged), 4 action: GAIN_RAGE
##   discarding Godzilla(1995) (ESD02-006), 5-6 explain, 7 action: PASS
##   (End Main), 8 explain waiting for P1's end-phase advance (zone 6 ->
##   7), 9 explain waiting for P2's counter check (8000 against 11000: no
##   counter), 10 the goal, waiting for P2's end-phase advance (holds the
##   board the counter check left through step 9). Scripted opponent move:
##   P2's PASS on turn 8.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/04_gain_rage.json"
const BOARD := "res://assets/tutorial/boards/lesson_04_gain_rage.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const GODZILLA_1995 := "ESD02-006"

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


func _base_at(cards: Array, i: int) -> String:
	if i < 0 or i >= cards.size():
		return "<missing>"
	return CardUtils.base_id(cards[i])


## Gain rage discarding the hand card `card_id`.
func _gain_rage(card_id: String) -> void:
	await _play.act(CardEnums.ActionType.GAIN_RAGE, card_id)


## The preset board, saved by the F4 editor's Save lesson
## (.claude/skills/verify/scenarios/build_lesson_04_snapshot.gd), is the
## script's "Preset board".
func test_the_preset_board_loads_as_scripted() -> void:
	var data: Dictionary = GameSerializer.load_save_file(BOARD)
	assert_str(str(data.get("mode", ""))).is_equal(GameSerializer.MODE_LESSON)
	assert_int(int(data.get("first_player_id", -1))).is_equal(0)
	assert_int(int(data.get("game_seed", -1))).is_equal(1)
	var tm := TurnManager.new()
	tm.player_input = ScriptedPlayerInput.new()
	tm.setup_from_save(data)
	var gs: GameState = tm.game_state
	assert_int(gs.turn_number).is_equal(7)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(int(gs.current_phase)).is_equal(CardEnums.GamePhase.MAIN)
	assert_int(gs.current_sub_phase).is_equal(0)
	var you: PlayerState = gs.players[HUMAN]
	var opp: PlayerState = gs.players[SCRIPTED]
	assert_str(CardUtils.base_id(you.current_monster)).is_equal("ESD02-001")
	assert_int(you.monster_zone).is_equal(6)
	assert_int(you.rage).is_equal(0)
	assert_int(you.get_threat_level()).is_equal(6000)
	assert_int(you.monster_deck.size()).is_equal(3)
	assert_int(you.hand.size()).is_equal(6)
	# Gain rage has one natural pick: the hand's only monster card.
	assert_array(tm.rules_engine.get_monster_cards_for_rage(you)).has_size(1)
	assert_str(_base_at(you.hand, 0)).is_equal(GODZILLA_1995)
	assert_int(you.main_deck.size()).is_equal(42)
	assert_str(_base_at(you.main_deck, 0)).is_equal("ESD01-016")
	assert_array([_base_at(you.discard_pile, 0), _base_at(you.discard_pile, 1)]) \
			.is_equal(["ESD02-013", "ESD02-005"])
	assert_str(CardUtils.base_id(opp.current_monster)).is_equal("ESD01-001")
	assert_int(opp.monster_zone).is_equal(4)
	assert_int(opp.rage).is_equal(0)
	assert_str(_base_at(opp.zones[0], 0)).is_equal("ESD01-011")
	assert_str(_base_at(opp.zones[6], 0)).is_equal("ESD01-011")
	assert_str(_base_at(opp.zones[7], 0)).is_equal("ESD01-008")
	assert_int(opp.get_total_counter_power()).is_equal(8000)
	assert_int(opp.hand.size()).is_equal(5)
	assert_int(opp.main_deck.size()).is_equal(42)
	assert_str(_base_at(opp.main_deck, 0)).is_equal("ESD01-007")
	assert_int(opp.monster_deck.size()).is_equal(3)
	tm.teardown()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "explain", "action", "explain",
		"explain", "action", "explain", "explain", "explain"], 1)
	assert_int(lesson.steps.size()).is_equal(10)


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	# P2's counter checks (P1's own, 0 against 6000 on turn 7, is not one).
	var counter_checks: Array[Array] = []
	_play.runner.turn_manager.events.counter_failed.connect(
		func(pid: int, cp: int, threat: int, _rt: int, _et: int) -> void:
			if pid == SCRIPTED:
				counter_checks.append([cp, threat]))
	_play.runner.turn_manager.events.counter_succeeded.connect(
		func(pid: int, cp: int, threat: int, _rt: int, _et: int) -> void:
			if pid == SCRIPTED:
				counter_checks.append([cp, threat, "countered"]))
	var you := _play.you()

	_play.explain_through(1, 3)

	# Step 4: Gain Rage discarding Godzilla(1995) is the one game action
	# allowed (it names no zone, so only the param-free probe matches).
	_play.expect_action_step(4, [[CardEnums.ActionType.GAIN_RAGE, GODZILLA_1995, {}]])
	await _gain_rage(GODZILLA_1995)
	assert_int(_play.step()).is_equal(5)
	assert_int(you.rage).is_equal(1)
	assert_int(you.get_threat_level()).is_equal(11000)
	assert_str(_base_at(you.discard_pile, you.discard_pile.size() - 1)).is_equal(GODZILLA_1995)
	assert_array(_play.allowed_main_actions()).is_empty()

	# Steps 5-6: explain.
	assert_bool(_play.runner.next()).is_true()
	assert_int(_play.step()).is_equal(6)
	assert_array(_play.allowed_main_actions()).is_empty()

	# Step 7: End Main only.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_action_step(7, [[CardEnums.ActionType.PASS, "", {}]])
	await _play.act(CardEnums.ActionType.PASS)
	await _play.frames()

	# Step 8 shows once P1's end-phase advance is reached, and reaching it
	# lets the advance run: zone 6 -> 7. Step 9's wait then holds the
	# engine at P2's counter check, after P2's scripted PASS.
	assert_int(_play.step()).is_equal(8)
	await _play.frames()
	assert_bool(_play.runner.can_next()).is_true()
	assert_int(you.monster_zone).is_equal(7)
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.COUNTER_CHECK, "seat": SCRIPTED})
	assert_int(_play.state().turn_number).is_equal(8)
	assert_array(counter_checks).is_empty()
	assert_int(you.rage).is_equal(1)

	# Step 9 lets P2's counter check run: 8000 against 11000, no counter.
	# The goal's wait then holds the engine before P2's end-phase advance.
	assert_bool(_play.runner.next()).is_true()
	assert_int(_play.step()).is_equal(9)
	assert_bool(_play.runner.can_next()).is_true()
	assert_array(counter_checks).is_equal([[8000, 11000]])
	assert_int(you.monster_zone).is_equal(7)
	assert_str(CardUtils.base_id(you.current_monster)).is_equal("ESD02-001")
	assert_int(you.rage).is_equal(1)
	assert_dict(_play.held()).is_equal({"moment": LessonPlayerInput.END_PHASE_ADVANCE, "seat": SCRIPTED})
	assert_array(_play.completions).is_empty()

	# Step 10: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(10)
	# The rest of turn 8 ran behind the complete screen: P2 never countered.
	assert_array(counter_checks).is_equal([[8000, 11000]])


func test_another_game_action_does_not_pass_the_gain_rage_step() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(4)
	# Were the board to let it through, a battle card play resolves but is
	# not the step's game action.
	await _play.act(CardEnums.ActionType.PLAY_BATTLE, "ESD02-009", {"zone_index": 1})
	assert_int(_play.step()).is_equal(4)
	assert_int(_play.you().rage).is_equal(0)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	await _play.check_back_stops_at(4, func() -> void: await _gain_rage(GODZILLA_1995))
