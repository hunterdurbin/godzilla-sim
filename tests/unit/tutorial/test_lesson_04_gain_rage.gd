extends GdUnitTestSuite

## Lesson 04, Gain rage (hunterdurbin/godzilla-sim-issue-tracker#164;
## script docs/tutorial/04-gain-rage.md), the shipped lesson file
## assets/tutorial/lessons/04_gain_rage.json played headless through
## LessonRunner from step 1 to its goal. Its steps, 1-based as in the file:
##   1-2 explain, 3 explain (Godzilla(1995) enlarged), 4 action: GAIN_RAGE
##   discarding Godzilla(1995) (ESD02-006), 5-6 explain, 7 action: PASS
##   (End Main), 8 explain waiting for P1's end-phase advance (zone 6 ->
##   7), 9 explain waiting for P2's counter check (8000 against 11000: no
##   counter), 10 the goal, waiting for P2's end-phase advance (holds the
##   board the counter check left through step 9). Scripted opponent move:
##   P2's PASS on turn 8.

const LESSON := "res://assets/tutorial/lessons/04_gain_rage.json"
const BOARD := "res://assets/tutorial/boards/lesson_04_gain_rage.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const GODZILLA_1995 := "ESD02-006"
const STRINGS_EN := "res://translations/strings.en.translation"

var _runner: LessonRunner


func after_test() -> void:
	if _runner:
		_runner.exit()
	_runner = null


func _start() -> LessonRunner:
	var lesson := Lesson.load_file(LESSON)
	assert_array(lesson.errors).is_empty()
	_runner = LessonRunner.new(lesson)
	assert_bool(_runner.start()).is_true()
	return _runner


func _step() -> int:
	return _runner.current_index() + 1


func _frames(count: int = 3) -> void:
	for i in range(count):
		await get_tree().process_frame


func _you() -> PlayerState:
	return _runner.turn_manager.game_state.players[HUMAN]


func _opponent() -> PlayerState:
	return _runner.turn_manager.game_state.players[SCRIPTED]


func _base_at(cards: Array, i: int) -> String:
	if i < 0 or i >= cards.size():
		return "<missing>"
	return CardUtils.base_id(cards[i])


## Gain rage discarding the hand card `card_id`.
func _gain_rage(card_id: String) -> void:
	await _runner.turn_manager.submit_action(CardEnums.ActionType.GAIN_RAGE,
			{"hand_index": _runner.input.hand_indices_by_id(HUMAN, [card_id])[0]})


## Next until step `n` (1-based) is current.
func _next_to(n: int) -> void:
	while _step() < n:
		if not _runner.next():
			break


## Every main-phase game action the board could ask for, as
## [action_type, card base id, params]: each card-playing ActionType with
## each of the human's hand cards (and none), each zone and strategy zone
## (and none); PASS (End Main) as the board sends it.
func _every_main_action() -> Array[Array]:
	var cards: Array[String] = [""]
	for card in _you().hand:
		var id := CardUtils.base_id(card)
		if id not in cards:
			cards.append(id)
	var param_sets: Array[Dictionary] = [{}]
	for z in range(8):
		param_sets.append({"zone_index": z})
	for s in range(3):
		param_sets.append({"strategy_index": s})
	var out: Array[Array] = []
	for action_type: int in CardEnums.ActionType.values():
		if action_type == CardEnums.ActionType.PASS:
			# End Main names no card and no zone.
			out.append([action_type, "", {}])
			continue
		for card_id in cards:
			for params in param_sets:
				out.append([action_type, card_id, params])
	return out


## The main-phase game actions the current step allows.
func _allowed_main_actions() -> Array[Array]:
	var out: Array[Array] = []
	for probe in _every_main_action():
		if _runner.allows_main_action(probe[0], probe[1], probe[2]):
			out.append(probe)
	return out


func _assert_no_answer_allowed() -> void:
	for entry: Dictionary in [
		{"choice": "select_zone", "value": 1},
		{"choice": "select_hand_card", "card": GODZILLA_1995},
		{"choice": "choose_hand_discards", "cards": [GODZILLA_1995]},
	]:
		assert_bool(_runner.allows_answer(entry)).is_false()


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
	var lesson := Lesson.load_file(LESSON)

	assert_array(lesson.errors).is_empty()
	assert_int(lesson.steps.size()).is_equal(10)
	assert_int(lesson.script_entries.size()).is_equal(1)
	assert_int(lesson.game_seed).is_equal(1)
	var english: Translation = load(STRINGS_EN)
	var kinds: Array[String] = []
	for step in lesson.steps:
		kinds.append(step.kind)
		# Row 15: every step's text is a translation key with an English string.
		assert_str(str(english.get_message(step.text))) \
				.override_failure_message("%s has no English string" % step.text).is_not_empty()
		if not step.card.is_empty():
			var card_type: int = CardData.get_card_by_id(str(step.card["card"]))["card_type"]
			for callout: String in step.card["callouts"]:
				assert_dict(CardAnatomy.callout(card_type, callout)).is_not_empty()
	assert_array(kinds).is_equal(["explain", "explain", "explain", "action", "explain", "explain",
		"action", "explain", "explain", "explain"])


func test_the_lesson_plays_to_its_goal() -> void:
	_start()
	var completions: Array[int] = []
	_runner.completed.connect(func() -> void: completions.append(_step()))
	var diverged: Array[String] = []
	_runner.script_diverged.connect(func(reason: String) -> void: diverged.append(reason))
	# P2's counter checks (P1's own, 0 against 6000 on turn 7, is not one).
	var counter_checks: Array[Array] = []
	_runner.turn_manager.events.counter_failed.connect(
		func(pid: int, cp: int, threat: int, _rt: int, _et: int) -> void:
			if pid == SCRIPTED:
				counter_checks.append([cp, threat]))
	_runner.turn_manager.events.counter_succeeded.connect(
		func(pid: int, cp: int, threat: int, _rt: int, _et: int) -> void:
			if pid == SCRIPTED:
				counter_checks.append([cp, threat, "countered"]))

	# Steps 1-3: explain; no game action or answer is allowed.
	for n in range(1, 4):
		assert_int(_step()).is_equal(n)
		assert_array(_allowed_main_actions()).is_empty()
		_assert_no_answer_allowed()
		assert_bool(_runner.next()).is_true()

	# Step 4: Gain Rage discarding Godzilla(1995) is the one game action
	# allowed (it names no zone, so only the param-free probe matches).
	assert_int(_step()).is_equal(4)
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_equal([
		[CardEnums.ActionType.GAIN_RAGE, GODZILLA_1995, {}],
	])
	_assert_no_answer_allowed()
	await _gain_rage(GODZILLA_1995)
	assert_int(_step()).is_equal(5)
	assert_int(_you().rage).is_equal(1)
	assert_int(_you().get_threat_level()).is_equal(11000)
	assert_str(_base_at(_you().discard_pile, _you().discard_pile.size() - 1)).is_equal(GODZILLA_1995)
	assert_array(_allowed_main_actions()).is_empty()

	# Steps 5-6: explain.
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(6)
	assert_array(_allowed_main_actions()).is_empty()

	# Step 7: End Main only.
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(7)
	assert_array(_allowed_main_actions()).is_equal([[CardEnums.ActionType.PASS, "", {}]])
	_assert_no_answer_allowed()
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PASS)
	await _frames()

	# Step 8 shows once P1's end-phase advance is reached, and reaching it
	# lets the advance run: zone 6 -> 7. Step 9's wait then holds the
	# engine at P2's counter check, after P2's scripted PASS.
	assert_int(_step()).is_equal(8)
	await _frames()
	assert_bool(_runner.can_next()).is_true()
	assert_int(_you().monster_zone).is_equal(7)
	assert_dict(_runner.input.held_moment()).is_equal(
		{"moment": LessonPlayerInput.COUNTER_CHECK, "seat": SCRIPTED})
	assert_int(_runner.turn_manager.game_state.turn_number).is_equal(8)
	assert_array(counter_checks).is_empty()
	assert_int(_you().rage).is_equal(1)

	# Step 9 lets P2's counter check run: 8000 against 11000, no counter.
	# The goal's wait then holds the engine before P2's end-phase advance.
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(9)
	assert_bool(_runner.can_next()).is_true()
	assert_array(counter_checks).is_equal([[8000, 11000]])
	assert_int(_you().monster_zone).is_equal(7)
	assert_str(CardUtils.base_id(_you().current_monster)).is_equal("ESD02-001")
	assert_int(_you().rage).is_equal(1)
	assert_dict(_runner.input.held_moment()).is_equal(
		{"moment": LessonPlayerInput.END_PHASE_ADVANCE, "seat": SCRIPTED})
	assert_array(completions).is_empty()

	# Step 10: the goal.
	assert_bool(_runner.next()).is_true()
	await _frames()
	assert_int(_step()).is_equal(10)
	assert_array(completions).is_equal([10])
	assert_bool(_runner.is_complete()).is_true()
	# The rest of turn 8 ran behind the complete screen: P2 never countered.
	assert_array(counter_checks).is_equal([[8000, 11000]])
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_empty()
	assert_array(diverged).is_empty()


func test_another_game_action_does_not_pass_the_gain_rage_step() -> void:
	_start()
	_next_to(4)
	# Were the board to let it through, a battle card play resolves but is
	# not the step's game action.
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": _runner.input.hand_indices_by_id(HUMAN, ["ESD02-009"])[0], "zone_index": 1})
	assert_int(_step()).is_equal(4)
	assert_int(_you().rage).is_equal(0)


func test_back_returns_through_the_explain_steps_only() -> void:
	_start()
	_next_to(4)
	assert_bool(_runner.back()).is_true()
	assert_int(_step()).is_equal(3)
	assert_array(_allowed_main_actions()).is_empty()
	_next_to(4)
	await _gain_rage(GODZILLA_1995)
	assert_int(_step()).is_equal(5)
	# Row 19: Back stops at the action step just passed.
	assert_bool(_runner.can_back()).is_false()
