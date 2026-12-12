extends GdUnitTestSuite

## Lesson 09, Advance, retreat and the invasion win
## (hunterdurbin/godzilla-sim-issue-tracker#169; script
## docs/tutorial/09-advance-and-invasion-win.md), the shipped lesson file
## assets/tutorial/lessons/09_advance_and_invasion_win.json played headless
## through LessonRunner from step 1 to its goal
## (tests/fixtures/lesson_play.gd). Its steps, 1-based as in the file:
##   1-4 explain (4: Burning Godzilla's Rampage enlarged), 5 action:
##   PLAY_STRATEGY Burning Godzilla's Rampage (ESD02-015) into strategy zone
##   1, its zone pick answered with their zone 8, 6-9 explain (7: Destoroyah
##   Perfect Form enlarged), 10 action: INVADE discarding Destoroyah Perfect
##   Form (ESD02-013, invasion icon 2), 11 the goal, waiting for the game's
##   end (P1 wins through invasion). No scripted opponent moves.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/09_advance_and_invasion_win.json"
const HUMAN := Lesson.HUMAN_SEAT
const RAMPAGE := "ESD02-015"
const DESTOROYAH := "ESD02-013"
const SUPER_X := "ESD02-009"
const BATTRA := "ESD02-011"
## Their battle cards: Godzilla(2023) in zone 1, Shinseimaru in 7,
## Reinforcements in 8.
const GODZILLA_2023 := "ESD01-011"
const SHINSEIMARU := "ESD01-008"
const REINFORCEMENTS := "ESD01-009"
## Zone indices (0 = zone 1).
const ZONE_1 := 0
const ZONE_7 := 6
const ZONE_8 := 7

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


func _ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for card: Dictionary in cards:
		out.append(CardUtils.base_id(card))
	return out


## Answer the human's zone pick with `zone_index` when the engine asks (the
## board's click on that zone).
func _answer_zone_pick_with(zone_index: int) -> void:
	_play.runner.input.zone_target_requested.connect(
		func(_pid: int, _target: int, _zones: Array[int], _prompt: String, _skip: bool, _max_rank: int) -> void:
			_play.runner.input.resolve_zone_target.call_deferred(zone_index))


## Burning Godzilla's Rampage from the hand into strategy zone `slot`.
func _play_rampage(slot: int) -> void:
	await _play.act(CardEnums.ActionType.PLAY_STRATEGY, RAMPAGE, {"strategy_index": slot})
	await _play.frames()


## Invade, discarding the hand card `card_id`.
func _invade(card_id: String) -> void:
	await _play.act(CardEnums.ActionType.INVADE, card_id)
	await _play.frames()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "explain", "explain", "action",
		"explain", "explain", "explain", "explain", "action", "explain"])
	assert_int(lesson.steps.size()).is_equal(11)


func test_the_preset_board_is_the_scripts() -> void:
	_play = LessonPlay.new(LESSON)
	var gs := _play.state()
	var you := _play.you()
	var opponent := _play.opponent()
	assert_int(gs.turn_number).is_equal(13)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# You: zone 7, Super-X guarding your zone 8, both strategy zones free.
	assert_int(you.monster_zone).is_equal(7)
	assert_str(CardUtils.base_id(you.get_zone_top_card(ZONE_8))).is_equal(SUPER_X)
	assert_int(you.get_empty_strategy_zone_indices().size()).is_equal(2)
	assert_int(you.hand.size()).is_equal(7)
	# Them: countered once (rank II) and back in zone 4; zone 8 guarded.
	assert_int(opponent.monster_zone).is_equal(4)
	assert_int(opponent.get_monster_rank()).is_equal(2)
	assert_str(CardUtils.base_id(opponent.get_zone_top_card(ZONE_1))).is_equal(GODZILLA_2023)
	assert_str(CardUtils.base_id(opponent.get_zone_top_card(ZONE_7))).is_equal(SHINSEIMARU)
	assert_str(CardUtils.base_id(opponent.get_zone_top_card(ZONE_8))).is_equal(REINFORCEMENTS)


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	_answer_zone_pick_with(ZONE_8)
	var you := _play.you()
	var opponent := _play.opponent()
	var endings: Array[Array] = []
	_play.runner.turn_manager.game_ended.connect(
		func(winner: int, reason: String) -> void: endings.append([winner, reason]))

	_play.explain_through(1, 4)

	# Step 5: Burning Godzilla's Rampage into strategy zone 1 is the one
	# game action allowed (a probe with the zone not yet chosen is that
	# action being staged); its zone pick allows their zone 8 only.
	_play.expect_action_step(5, [
		[CardEnums.ActionType.PLAY_STRATEGY, RAMPAGE, {}],
		[CardEnums.ActionType.PLAY_STRATEGY, RAMPAGE, {"strategy_index": 0}],
	], [{"choice": "select_zone", "value": ZONE_8}])
	await _play_rampage(0)

	# Step 6: their zone 8 and zone 7 cleared; zone 1 (not adjacent) stays,
	# and so does your Super-X (the card destroys only their battle cards).
	assert_int(_play.step()).is_equal(6)
	assert_str(CardUtils.base_id(you.strategy_zones[0])).is_equal(RAMPAGE)
	assert_bool(opponent.zone_has_battle_card(ZONE_8)).is_false()
	assert_bool(opponent.zone_has_battle_card(ZONE_7)).is_false()
	assert_bool(opponent.zone_has_battle_card(ZONE_1)).is_true()
	assert_array(_ids(opponent.discard_pile)).contains([SHINSEIMARU, REINFORCEMENTS])
	assert_str(CardUtils.base_id(you.get_zone_top_card(ZONE_8))).is_equal(SUPER_X)

	# Steps 6-9: explain.
	_play.explain_through(6, 9)

	# Step 10: Invade discarding Destoroyah Perfect Form only (no zone).
	_play.expect_action_step(10, [[CardEnums.ActionType.INVADE, DESTOROYAH, {}]])
	assert_array(endings).is_empty()
	await _invade(DESTOROYAH)

	# Step 11, the goal: into zone 8, crushing your Super-X there (Q42: "Q:
	# When a monster card advances through multiple zones, are the battle
	# cards in those zones all destroyed? A: Yes, they will be destroyed."),
	# then past their empty zone 8 (Q36: "Q: When a monster card is in zone
	# 7 and I discard a card with 2 in its Invade Icon, do I achieve a
	# Victory through Invasion? A: Yes, you will achieve a Victory through
	# Invasion.").
	assert_array(endings).is_equal([[HUMAN, "STR_LOG_REASON_INVASION_VICTORY"]])
	assert_bool(_play.runner.turn_manager.is_game_over).is_true()
	assert_int(you.monster_zone).is_equal(9)
	assert_bool(you.zone_has_battle_card(ZONE_8)).is_false()
	assert_array(_ids(you.discard_pile)).contains([SUPER_X, DESTOROYAH])
	_play.expect_goal(11)


func test_another_game_action_does_not_pass_the_strategy_step() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(5)
	# Were the board to let it through, an invasion discarding Battra(imago)
	# resolves but is not the step's game action.
	await _invade(BATTRA)
	assert_int(_play.step()).is_equal(5)


func test_another_game_action_does_not_pass_the_invade_step() -> void:
	_play = LessonPlay.new(LESSON)
	_answer_zone_pick_with(ZONE_8)
	_play.next_to(5)
	await _play_rampage(0)
	_play.next_to(10)
	assert_int(_play.step()).is_equal(10)
	# Were the board to let it through, an invasion discarding Battra(imago)
	# (icon 1) resolves, stops in zone 8 (one zone from zone 7, 8.6.1) and
	# is not the step's game action.
	await _invade(BATTRA)
	assert_int(_play.step()).is_equal(10)
	assert_int(_play.you().monster_zone).is_equal(8)
	assert_bool(_play.runner.turn_manager.is_game_over).is_false()


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	_answer_zone_pick_with(ZONE_8)
	await _play.check_back_stops_at(5, func() -> void: await _play_rampage(0))
