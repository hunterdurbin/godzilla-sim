extends GdUnitTestSuite

## Lesson 09, Advance, retreat and the invasion win
## (hunterdurbin/godzilla-sim-issue-tracker#169; script
## docs/tutorial/09-advance-and-invasion-win.md), the shipped lesson file
## assets/tutorial/lessons/09_advance_and_invasion_win.json played headless
## through LessonRunner from step 1 to its goal. Its steps, 1-based as in the
## file:
##   1-4 explain (4: Burning Godzilla's Rampage enlarged), 5 action:
##   PLAY_STRATEGY Burning Godzilla's Rampage (ESD02-015) into strategy zone
##   1, its zone pick answered with their zone 8, 6-9 explain (7: Destoroyah
##   Perfect Form enlarged), 10 action: INVADE discarding Destoroyah Perfect
##   Form (ESD02-013, invasion icon 2), 11 the goal, waiting for the game's
##   end (P1 wins through invasion). No scripted opponent moves.

const LESSON := "res://assets/tutorial/lessons/09_advance_and_invasion_win.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const RAMPAGE := "ESD02-015"
const DESTOROYAH := "ESD02-013"
const SUPER_X := "ESD02-009"
const BATTRA := "ESD02-011"
## Their battle cards: Godzilla(2023) in zone 1, Shinseimaru in 7,
## Reinforcements in 8.
const GODZILLA_2023 := "ESD01-011"
const SHINSEIMARU := "ESD01-008"
const REINFORCEMENTS := "ESD01-009"
const STRINGS_EN := "res://translations/strings.en.translation"
## Zone indices (0 = zone 1).
const ZONE_1 := 0
const ZONE_7 := 6
const ZONE_8 := 7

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


func _ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for card: Dictionary in cards:
		out.append(CardUtils.base_id(card))
	return out


## Answer the human's zone pick with `zone_index` when the engine asks (the
## board's click on that zone).
func _answer_zone_pick_with(zone_index: int) -> void:
	_runner.input.zone_target_requested.connect(
		func(_pid: int, _target: int, _zones: Array[int], _prompt: String, _skip: bool, _max_rank: int) -> void:
			_runner.input.resolve_zone_target.call_deferred(zone_index))


## Burning Godzilla's Rampage from the hand into strategy zone `slot`.
func _play_rampage(slot: int) -> void:
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PLAY_STRATEGY,
			{"hand_index": _runner.input.hand_indices_by_id(HUMAN, [RAMPAGE])[0], "strategy_index": slot})
	await _frames()


## Invade, discarding the hand card `card_id`.
func _invade(card_id: String) -> void:
	await _runner.turn_manager.submit_action(CardEnums.ActionType.INVADE,
			{"hand_index": _runner.input.hand_indices_by_id(HUMAN, [card_id])[0]})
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


## The zone picks (select_zone answers) the current step allows.
func _allowed_zone_picks() -> Array[int]:
	var out: Array[int] = []
	for z in range(8):
		if _runner.allows_answer({"choice": "select_zone", "value": z}):
			out.append(z)
	return out


func _assert_no_answer_allowed() -> void:
	assert_array(_allowed_zone_picks()).is_empty()
	for entry: Dictionary in [
		{"choice": "select_hand_card", "card": DESTOROYAH},
		{"choice": "choose_hand_discards", "cards": [DESTOROYAH]},
		{"choice": "select_strategy", "value": 0},
	]:
		assert_bool(_runner.allows_answer(entry)).is_false()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := Lesson.load_file(LESSON)

	assert_array(lesson.errors).is_empty()
	assert_int(lesson.steps.size()).is_equal(11)
	assert_array(lesson.script_entries).is_empty()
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
	assert_array(kinds).is_equal(["explain", "explain", "explain", "explain", "action", "explain",
		"explain", "explain", "explain", "action", "explain"])


func test_the_preset_board_is_the_scripts() -> void:
	_start()
	var gs := _runner.turn_manager.game_state
	assert_int(gs.turn_number).is_equal(13)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# You: zone 7, Super-X guarding your zone 8, both strategy zones free.
	assert_int(_you().monster_zone).is_equal(7)
	assert_str(CardUtils.base_id(_you().get_zone_top_card(ZONE_8))).is_equal(SUPER_X)
	assert_int(_you().get_empty_strategy_zone_indices().size()).is_equal(2)
	assert_int(_you().hand.size()).is_equal(7)
	# Them: countered once (rank II) and back in zone 4; zone 8 guarded.
	assert_int(_opponent().monster_zone).is_equal(4)
	assert_int(_opponent().get_monster_rank()).is_equal(2)
	assert_str(CardUtils.base_id(_opponent().get_zone_top_card(ZONE_1))).is_equal(GODZILLA_2023)
	assert_str(CardUtils.base_id(_opponent().get_zone_top_card(ZONE_7))).is_equal(SHINSEIMARU)
	assert_str(CardUtils.base_id(_opponent().get_zone_top_card(ZONE_8))).is_equal(REINFORCEMENTS)


func test_the_lesson_plays_to_its_goal() -> void:
	_start()
	_answer_zone_pick_with(ZONE_8)
	var completions: Array[int] = []
	_runner.completed.connect(func() -> void: completions.append(_step()))
	var diverged: Array[String] = []
	_runner.script_diverged.connect(func(reason: String) -> void: diverged.append(reason))
	var endings: Array[Array] = []
	_runner.turn_manager.game_ended.connect(
		func(winner: int, reason: String) -> void: endings.append([winner, reason]))

	# Steps 1-4: explain; no game action or answer is allowed.
	for n in range(1, 5):
		assert_int(_step()).is_equal(n)
		assert_array(_allowed_main_actions()).is_empty()
		_assert_no_answer_allowed()
		assert_bool(_runner.next()).is_true()

	# Step 5: Burning Godzilla's Rampage into strategy zone 1 is the one
	# game action allowed (a probe with the zone not yet chosen is that
	# action being staged); its zone pick allows their zone 8 only.
	assert_int(_step()).is_equal(5)
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_equal([
		[CardEnums.ActionType.PLAY_STRATEGY, RAMPAGE, {}],
		[CardEnums.ActionType.PLAY_STRATEGY, RAMPAGE, {"strategy_index": 0}],
	])
	assert_array(_allowed_zone_picks()).is_equal([ZONE_8])
	await _play_rampage(0)

	# Step 6: their zone 8 and zone 7 cleared; zone 1 (not adjacent) stays,
	# and so does your Super-X (the card destroys only their battle cards).
	assert_int(_step()).is_equal(6)
	assert_str(CardUtils.base_id(_you().strategy_zones[0])).is_equal(RAMPAGE)
	assert_bool(_opponent().zone_has_battle_card(ZONE_8)).is_false()
	assert_bool(_opponent().zone_has_battle_card(ZONE_7)).is_false()
	assert_bool(_opponent().zone_has_battle_card(ZONE_1)).is_true()
	assert_array(_ids(_opponent().discard_pile)).contains([SHINSEIMARU, REINFORCEMENTS])
	assert_str(CardUtils.base_id(_you().get_zone_top_card(ZONE_8))).is_equal(SUPER_X)
	assert_array(_allowed_main_actions()).is_empty()
	_assert_no_answer_allowed()

	# Steps 6-9: explain.
	for n in range(6, 10):
		assert_int(_step()).is_equal(n)
		assert_array(_allowed_main_actions()).is_empty()
		_assert_no_answer_allowed()
		assert_bool(_runner.next()).is_true()

	# Step 10: Invade discarding Destoroyah Perfect Form only (no zone).
	assert_int(_step()).is_equal(10)
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_equal([
		[CardEnums.ActionType.INVADE, DESTOROYAH, {}],
	])
	_assert_no_answer_allowed()
	assert_array(endings).is_empty()
	await _invade(DESTOROYAH)

	# Step 11, the goal: into zone 8, crushing your Super-X there (Q42: "Q:
	# When a monster card advances through multiple zones, are the battle
	# cards in those zones all destroyed? A: Yes, they will be destroyed."),
	# then past their empty zone 8 (Q36: "Q: When a monster card is in zone
	# 7 and I discard a card with 2 in its Invade Icon, do I achieve a
	# Victory through Invasion? A: Yes, you will achieve a Victory through
	# Invasion.").
	assert_int(_step()).is_equal(11)
	assert_array(endings).is_equal([[HUMAN, "STR_LOG_REASON_INVASION_VICTORY"]])
	assert_bool(_runner.turn_manager.is_game_over).is_true()
	assert_int(_you().monster_zone).is_equal(9)
	assert_bool(_you().zone_has_battle_card(ZONE_8)).is_false()
	assert_array(_ids(_you().discard_pile)).contains([SUPER_X, DESTOROYAH])
	assert_array(completions).is_equal([11])
	assert_bool(_runner.is_complete()).is_true()
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_empty()
	assert_array(diverged).is_empty()


func test_another_game_action_does_not_pass_the_strategy_step() -> void:
	_start()
	_next_to(5)
	# Were the board to let it through, an invasion discarding Battra(imago)
	# resolves but is not the step's game action.
	await _invade(BATTRA)
	assert_int(_step()).is_equal(5)


func test_another_game_action_does_not_pass_the_invade_step() -> void:
	_start()
	_answer_zone_pick_with(ZONE_8)
	_next_to(5)
	await _play_rampage(0)
	_next_to(10)
	assert_int(_step()).is_equal(10)
	# Were the board to let it through, an invasion discarding Battra(imago)
	# (icon 1) resolves, stops in zone 8 (one zone from zone 7, 8.6.1) and
	# is not the step's game action.
	await _invade(BATTRA)
	assert_int(_step()).is_equal(10)
	assert_int(_you().monster_zone).is_equal(8)
	assert_bool(_runner.turn_manager.is_game_over).is_false()


func test_back_returns_through_the_explain_steps_only() -> void:
	_start()
	_answer_zone_pick_with(ZONE_8)
	_next_to(5)
	assert_bool(_runner.back()).is_true()
	assert_int(_step()).is_equal(4)
	assert_array(_allowed_main_actions()).is_empty()
	_next_to(5)
	await _play_rampage(0)
	assert_int(_step()).is_equal(6)
	# Row 19: Back stops at the action step just passed.
	assert_bool(_runner.can_back()).is_false()
