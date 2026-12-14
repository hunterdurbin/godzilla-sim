extends GdUnitTestSuite

## Lesson 10, Keyword: Enter (hunterdurbin/godzilla-sim-issue-tracker#170;
## script docs/tutorial/10-enter.md), the shipped lesson file
## assets/tutorial/lessons/10_enter.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). Its
## steps, 1-based as in the file:
##   1 explain (Godzilla(2023) ESD01-006 enlarged), 2-3 explain, 4 action:
##   PLAY_MONSTER Godzilla(2023) (ESD01-006), its 【Enter】 target answered
##   with their zone 8 (Super-X), 5-6 explain, 7 the goal. No waits (the
##   whole lesson is P1's main phase) and no scripted opponent moves.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/10_enter.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
## Rank III, 【Burst 2】, 【Enter】: destroy 1 of their rank 4 or lower battle cards.
const ENTER_GODZILLA := "ESD01-006"
## Rank IV, 【Burst 3】: playable by Burst from rank III, not the step's card.
const BURST_GODZILLA := "ESD01-007"
const SUPER_X := "ESD02-009"
const MECHAGODZILLA := "ESD02-012"
## Zone indices (0 = zone 1).
const ZONE_7 := 6
const ZONE_8 := 7

var _play: LessonPlay
## Every zone pick the engine opened: [asking seat, target seat, valid zones].
var _zone_picks: Array[Array] = []


func before_test() -> void:
	_zone_picks.clear()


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
## board's click on that zone), recording what it offered.
func _answer_zone_pick_with(zone_index: int) -> void:
	_play.runner.input.zone_target_requested.connect(
		func(pid: int, target: int, zones: Array[int], _prompt: String, _skip: bool, _max_rank: int) -> void:
			_zone_picks.append([pid, target, zones.duplicate()])
			_play.runner.input.resolve_zone_target.call_deferred(zone_index))


## Play the hand monster `card_id` on top of the invading monster.
func _play_monster(card_id: String) -> void:
	await _play.act(CardEnums.ActionType.PLAY_MONSTER, card_id)
	await _play.frames()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "explain", "action",
		"explain", "explain", "explain"])
	assert_int(lesson.steps.size()).is_equal(7)


func test_the_preset_board_is_the_scripts() -> void:
	_play = LessonPlay.new(LESSON)
	var gs := _play.state()
	var you := _play.you()
	var opponent := _play.opponent()
	assert_int(gs.turn_number).is_equal(15)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# You: countered twice, rank III over II over I in zone 4, no rage.
	assert_str(CardUtils.base_id(you.current_monster)).is_equal("ESD01-003")
	assert_array(_ids(you.monster_stack)).is_equal(["ESD01-002", "ESD01-001"])
	assert_int(you.monster_zone).is_equal(4)
	assert_int(you.rage).is_equal(0)
	assert_array(_ids(you.monster_deck)).is_equal(["ESD01-004"])
	assert_int(you.hand.size()).is_equal(7)
	assert_int(you.main_deck.size()).is_equal(39)
	assert_int(you.discard_pile.size()).is_equal(4)
	assert_bool(you.has_played_monster_this_turn).is_false()
	# Them: rank II in zone 5; Mechagodzilla(1993) (rank 7) in zone 7 and
	# Super-X (rank 4) in zone 8.
	assert_str(CardUtils.base_id(opponent.current_monster)).is_equal("ESD02-002")
	assert_int(opponent.monster_zone).is_equal(5)
	assert_str(CardUtils.base_id(opponent.get_zone_top_card(ZONE_7))).is_equal(MECHAGODZILLA)
	assert_str(CardUtils.base_id(opponent.get_zone_top_card(ZONE_8))).is_equal(SUPER_X)
	assert_int(opponent.main_deck.size()).is_equal(41)
	assert_int(opponent.hand.size()).is_equal(5)
	assert_array(_ids(opponent.discard_pile)).is_equal(["ESD02-013", "ESD02-010"])


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	_answer_zone_pick_with(ZONE_8)
	var you := _play.you()
	var opponent := _play.opponent()

	_play.explain_through(1, 3)

	# Step 4: Godzilla(2023) ESD01-006 from the hand is the one game action
	# allowed (ESD01-007, playable by Burst from rank III, is not); its
	# Enter target allows their zone 8 only. A monster play names no zone.
	_play.expect_action_step(4, [[CardEnums.ActionType.PLAY_MONSTER, ENTER_GODZILLA, {}]],
		[{"choice": "select_zone", "value": ZONE_8}])
	await _play_monster(ENTER_GODZILLA)

	# The Enter asked you to pick one of their battle cards: only Super-X
	# is rank 4 or lower (Mechagodzilla(1993) is rank 7).
	assert_array(_zone_picks).is_equal([[HUMAN, SCRIPTED, [ZONE_8]]])

	# Step 5: Super-X destroyed into their discard pile; zone 8 unguarded,
	# Mechagodzilla(1993) still in zone 7.
	assert_int(_play.step()).is_equal(5)
	assert_bool(opponent.zone_has_battle_card(ZONE_8)).is_false()
	assert_str(CardUtils.base_id(opponent.get_zone_top_card(ZONE_7))).is_equal(MECHAGODZILLA)
	assert_array(_ids(opponent.discard_pile)).contains([SUPER_X])
	# Played normally, not by Burst (Q145): no Burst card to discard later.
	assert_str(CardUtils.base_id(you.current_monster)).is_equal(ENTER_GODZILLA)
	assert_int(you.monster_stack.size()).is_equal(3)
	assert_bool(you.burst_monster.is_empty()).is_true()
	assert_array(_play.allowed_main_actions()).is_empty()

	# Step 6: +1 rage for the monster play (8.5.1.1): 23000 + 5000.
	assert_bool(_play.runner.next()).is_true()
	_play.expect_explain(6)
	assert_int(you.rage).is_equal(1)
	assert_int(you.get_threat_level()).is_equal(28000)

	# Step 7: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(7)


func test_another_game_action_does_not_pass_the_play_step() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(4)
	# Were the board to let it through, a Burst play of ESD01-007 resolves
	# but is not the step's game action.
	await _play_monster(BURST_GODZILLA)
	assert_int(_play.step()).is_equal(4)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	_answer_zone_pick_with(ZONE_8)
	await _play.check_back_stops_at(4, func() -> void: await _play_monster(ENTER_GODZILLA))
