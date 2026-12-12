extends GdUnitTestSuite

## Lesson 07, Monster card and rank-up
## (hunterdurbin/godzilla-sim-issue-tracker#167; script
## docs/tutorial/07-monster-card-and-rank-up.md), the shipped lesson file
## assets/tutorial/lessons/07_monster_card_and_rank_up.json played headless
## through LessonRunner from step 1 to its goal. Its steps, 1-based as in
## the file:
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

const LESSON := "res://assets/tutorial/lessons/07_monster_card_and_rank_up.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const GODZILLA_1993 := "ESD02-005"
const GODZILLA_1995 := "ESD02-006"
const GODZILLA_1994 := "ESD02-004"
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


## Play the hand monster `card_id` on top of the invading monster.
func _play_monster(card_id: String) -> void:
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PLAY_MONSTER,
			{"hand_index": _runner.input.hand_indices_by_id(HUMAN, [card_id])[0]})


## Answer the open rank-up prompt with the monster-deck card `card_id`, as
## the board does (SignalPlayerInput.resolve_monster_rankup).
func _pick_rank_up(card_id: String) -> void:
	var index := -1
	for i in range(_you().monster_deck.size()):
		if CardUtils.base_id(_you().monster_deck[i]) == card_id:
			index = i
	_runner.input.resolve_monster_rankup(index)
	await _frames()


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


## Every rank-up answer the board could send: each card of the human's
## monster deck and none (a skip).
func _every_rank_up_answer() -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"choice": "choose_rankup", "skip": true}]
	for id: String in ["ESD02-001", "ESD02-002", "ESD02-003", GODZILLA_1994, GODZILLA_1995]:
		out.append({"choice": "choose_rankup", "card": id})
	return out


func _allowed_rank_up_answers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in _every_rank_up_answer():
		if _runner.allows_answer(entry):
			out.append(entry)
	return out


func _assert_no_answer_allowed() -> void:
	assert_array(_allowed_rank_up_answers()).is_empty()
	for entry: Dictionary in [
		{"choice": "select_zone", "value": 1},
		{"choice": "select_hand_card", "card": GODZILLA_1993},
		{"choice": "choose_hand_discards", "cards": ["ESD01-016"]},
	]:
		assert_bool(_runner.allows_answer(entry)).is_false()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := Lesson.load_file(LESSON)

	assert_array(lesson.errors).is_empty()
	assert_int(lesson.steps.size()).is_equal(13)
	assert_int(lesson.script_entries.size()).is_equal(2)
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
	assert_array(kinds).is_equal(["explain", "explain", "explain", "action", "explain", "action",
		"explain", "explain", "explain", "explain", "action", "explain", "explain"])


func test_the_preset_board_is_the_scripts() -> void:
	_start()
	var gs := _runner.turn_manager.game_state
	assert_int(gs.turn_number).is_equal(15)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# P1: rank III over II over I in zone 6, rank IV left, no rage.
	assert_str(CardUtils.base_id(_you().current_monster)).is_equal("ESD02-003")
	var under: Array[String] = []
	for card in _you().monster_stack:
		under.append(CardUtils.base_id(card))
	assert_array(under).is_equal(["ESD02-002", "ESD02-001"])
	assert_int(_you().monster_zone).is_equal(6)
	assert_int(_you().rage).is_equal(0)
	assert_int(_you().monster_deck.size()).is_equal(1)
	assert_int(_you().hand.size()).is_equal(7)
	assert_int(_you().main_deck.size()).is_equal(37)
	assert_int(_you().discard_pile.size()).is_equal(6)
	# P2: rank II in zone 5, four battle cards: 15000 counter power.
	assert_str(CardUtils.base_id(_opponent().current_monster)).is_equal("ESD01-002")
	assert_int(_opponent().monster_zone).is_equal(5)
	assert_int(_opponent().get_total_counter_power()).is_equal(15000)
	assert_int(_opponent().main_deck.size()).is_equal(38)
	assert_int(_opponent().hand.size()).is_equal(5)


func test_the_lesson_plays_to_its_goal() -> void:
	_start()
	var completions: Array[int] = []
	_runner.completed.connect(func() -> void: completions.append(_step()))
	var diverged: Array[String] = []
	_runner.script_diverged.connect(func(reason: String) -> void: diverged.append(reason))
	var countered: Array[int] = []
	_runner.turn_manager.events.counter_succeeded.connect(
		func(pid: int, _cp: int, _t: int, _rt: int, _et: int) -> void: countered.append(pid))
	var game_overs: Array[int] = []
	_runner.turn_manager.game_ended.connect(func(winner: int, _reason: String) -> void: game_overs.append(winner))
	# The board's listener: with none, SignalPlayerInput answers the
	# rank-up itself (its default) instead of asking the player.
	var rank_up_offers: Array[Array] = []
	_runner.input.monster_rankup_requested.connect(
		func(pid: int, monsters: Array[Dictionary], valid: Array[int], _prompt: String) -> void:
			var offered: Array[String] = []
			for i in valid:
				offered.append(CardUtils.base_id(monsters[i]))
			rank_up_offers.append([pid, offered]))

	# Steps 1-3: explain; no game action or answer is allowed.
	for n in range(1, 4):
		assert_int(_step()).is_equal(n)
		assert_array(_allowed_main_actions()).is_empty()
		_assert_no_answer_allowed()
		assert_bool(_runner.next()).is_true()

	# Step 4: Godzilla(1993) from the hand is the one game action allowed
	# (Godzilla(1994) and (1995), rank IV, are not).
	assert_int(_step()).is_equal(4)
	assert_bool(_runner.can_next()).is_false()
	var playable := _runner.turn_manager.rules_engine.get_playable_monsters(_you())
	assert_int(playable.size()).is_equal(1)
	assert_str(CardUtils.base_id(_you().hand[playable[0]])).is_equal(GODZILLA_1993)
	# A monster play names no zone (the board sends none).
	assert_array(_allowed_main_actions()).is_equal([[CardEnums.ActionType.PLAY_MONSTER, GODZILLA_1993, {}]])
	_assert_no_answer_allowed()
	await _play_monster(GODZILLA_1993)

	# Step 5: on top of the stack, +1 rage: 20000 + 5000.
	assert_int(_step()).is_equal(5)
	assert_str(CardUtils.base_id(_you().current_monster)).is_equal(GODZILLA_1993)
	assert_int(_you().monster_stack.size()).is_equal(3)
	assert_int(_you().rage).is_equal(1)
	assert_int(_you().get_threat_level()).is_equal(25000)
	assert_array(_allowed_main_actions()).is_empty()

	# Step 6: End Main only; one monster play per turn (8.5.2 in rules-ja).
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(6)
	assert_bool(_you().has_played_monster_this_turn).is_true()
	assert_array(_runner.turn_manager.rules_engine.get_playable_monsters(_you())).is_empty()
	assert_array(_allowed_main_actions()).is_equal([[CardEnums.ActionType.PASS, "", {}]])
	_assert_no_answer_allowed()
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PASS)
	await _frames()

	# Step 7 shows at P1's end-phase advance and lets it run: zone 6 -> 7.
	# Step 8's wait then holds P2 before its first scripted move.
	assert_int(_step()).is_equal(7)
	assert_bool(_runner.can_next()).is_true()
	assert_int(_you().monster_zone).is_equal(7)
	assert_array(countered).is_empty()
	assert_dict(_runner.input.held_moment()).is_equal(
		{"moment": LessonPlayerInput.SCRIPTED_ACTION, "seat": SCRIPTED})
	assert_int(_runner.turn_manager.game_state.turn_number).is_equal(16)
	assert_int(_opponent().zones[7].size()).is_equal(0)

	# Step 8: the opponent's Godzilla(2023) in its zone 8 (7000 + 3000);
	# counter power 25000. Step 9's wait holds P2's counter check.
	assert_bool(_runner.next()).is_true()
	await _frames()
	assert_int(_step()).is_equal(8)
	assert_bool(_runner.can_next()).is_true()
	assert_str(CardUtils.base_id(_opponent().get_zone_top_card(7))).is_equal("ESD01-012")
	var numbers := RulesEngine.counter_numbers(_runner.turn_manager.effect_handler.queries, _opponent(), _you())
	assert_int(numbers["total_cp"]).is_equal(25000)
	assert_int(numbers["threat"]).is_equal(25000)
	assert_dict(_runner.input.held_moment()).is_equal(
		{"moment": LessonPlayerInput.COUNTER_CHECK, "seat": SCRIPTED})
	assert_array(countered).is_empty()
	assert_array(_allowed_main_actions()).is_empty()

	# Step 9 lets the counter run: 25000 against 25000, pushed back from
	# zone 7 to zone 4; the rank-up prompt is open, not yet answerable.
	assert_bool(_runner.next()).is_true()
	await _frames()
	assert_int(_step()).is_equal(9)
	assert_bool(_runner.can_next()).is_true()
	assert_array(countered).is_equal([SCRIPTED])
	assert_int(_you().monster_zone).is_equal(4)
	assert_str(CardUtils.base_id(_you().current_monster)).is_equal(GODZILLA_1993)
	assert_array(_runner.input.pending_kinds()).contains(["monster_rankup"])
	assert_array(rank_up_offers).is_equal([[HUMAN, [GODZILLA_1994]]])
	_assert_no_answer_allowed()

	# Step 10 narrates the rank-up the prompt waits for.
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(10)
	assert_bool(_runner.can_next()).is_true()
	assert_array(_allowed_main_actions()).is_empty()
	_assert_no_answer_allowed()

	# Step 11: the rank-up pick, Godzilla(1994) only; no main-phase action.
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(11)
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_empty()
	assert_array(_allowed_rank_up_answers()).is_equal([{"choice": "choose_rankup", "card": GODZILLA_1994}])
	await _pick_rank_up(GODZILLA_1994)

	# Step 12: rank IV on top, the monster deck empty, the rage kept (3.4.1):
	# 35000 + 5000. The goal's wait holds P2's end-phase advance.
	assert_int(_step()).is_equal(12)
	assert_str(CardUtils.base_id(_you().current_monster)).is_equal(GODZILLA_1994)
	assert_int(_you().get_monster_rank()).is_equal(4)
	assert_int(_you().monster_zone).is_equal(4)
	assert_bool(_you().monster_deck.is_empty()).is_true()
	assert_int(_you().rage).is_equal(1)
	assert_int(_you().get_threat_level()).is_equal(40000)
	assert_dict(_runner.input.held_moment()).is_equal(
		{"moment": LessonPlayerInput.END_PHASE_ADVANCE, "seat": SCRIPTED})
	assert_array(completions).is_empty()

	# Step 13: the goal.
	assert_bool(_runner.next()).is_true()
	await _frames()
	assert_int(_step()).is_equal(13)
	assert_array(completions).is_equal([13])
	assert_bool(_runner.is_complete()).is_true()
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_empty()
	assert_array(diverged).is_empty()
	assert_array(game_overs).is_empty()


func test_another_monster_does_not_pass_the_play_step() -> void:
	_start()
	_next_to(4)
	# Were the board to let it through, Gain Rage with Godzilla(1993)
	# resolves but is not the step's game action.
	await _runner.turn_manager.submit_action(CardEnums.ActionType.GAIN_RAGE,
			{"hand_index": _runner.input.hand_indices_by_id(HUMAN, [GODZILLA_1993])[0]})
	assert_int(_step()).is_equal(4)


func test_back_returns_through_the_explain_steps_only() -> void:
	_start()
	_next_to(4)
	assert_bool(_runner.back()).is_true()
	assert_int(_step()).is_equal(3)
	assert_array(_allowed_main_actions()).is_empty()
	_next_to(4)
	await _play_monster(GODZILLA_1993)
	assert_int(_step()).is_equal(5)
	# Row 19: Back stops at the action step just passed.
	assert_bool(_runner.can_back()).is_false()
