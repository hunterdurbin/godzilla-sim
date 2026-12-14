extends GdUnitTestSuite

## Lesson 14, Keyword: Revenge (hunterdurbin/godzilla-sim-issue-tracker#174;
## script docs/tutorial/14-revenge.md), the shipped lesson file
## assets/tutorial/lessons/14_revenge.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). Its
## steps, 1-based as in the file:
##   1 explain (Dorat EBP02-058 enlarged), 2 explain, 3 action: INVADE
##   discarding Godzillasaurus (ESD05-004, invasion icon 1), crushing your
##   own Dorat in zone 4; its 【Revenge】 pick answered with King
##   Ghidorah(1991) (ESD05-001) from the discard pile, 4-5 explain, 6 the
##   goal. No waits (the whole lesson is P1's main phase) and no scripted
##   opponent moves.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/14_revenge.json"
const HUMAN := Lesson.HUMAN_SEAT
## Battle rank 2, 【Revenge】: return up to 1 《King Ghidorah》 monster card
## from your discard pile to your hand.
const DORAT := "EBP02-058"
## Battle rank 5, invasion icon 1: the step's discard.
const GODZILLASAURUS := "ESD05-004"
## Battle rank 3, invasion icon 1: another card that could pay for the invasion.
const DORAT_ESD05 := "ESD05-003"
## Rank III monster, the step's Revenge pick.
const KING_GHIDORAH_1991 := "ESD05-001"
## Rank III monster, also 《King Ghidorah》: offered by the Revenge, not the pick.
const KING_GHIDORAH_1965 := "EBP02-046"
const GODZILLA_2023 := "ESD01-012"
## Zone indices (0 = zone 1).
const ZONE_4 := 3
const ZONE_8 := 7

var _play: LessonPlay
## Every discard search the engine opened for the human: the base ids it
## offered (matching).
var _searches: Array[Array] = []


func before_test() -> void:
	_searches.clear()


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


func _ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for card: Dictionary in cards:
		out.append(CardUtils.base_id(card))
	return out


## Answer the human's card search with `card_id` (the board's click on it
## in the search overlay), recording what it offered.
func _answer_search_with(card_id: String) -> void:
	_play.runner.input.deck_search_requested.connect(
		func(_pid: int, matching: Array[Dictionary], _all: Array[Dictionary], _prompt: String, _skip: bool) -> void:
			var offered := _ids(matching)
			_searches.append(offered)
			for card in matching:
				if CardUtils.base_id(card) == card_id:
					_play.runner.input.resolve_deck_search.call_deferred(card)
					return)


## Invade, discarding the hand card `card_id`.
func _invade(card_id: String) -> void:
	await _play.act(CardEnums.ActionType.INVADE, card_id)
	await _play.frames()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := LessonPlay.check_file(LESSON, ["explain", "explain", "action", "explain",
		"explain", "explain"])
	assert_int(lesson.steps.size()).is_equal(6)


func test_the_preset_board_is_the_scripts() -> void:
	_play = LessonPlay.new(LESSON)
	var gs := _play.state()
	var you := _play.you()
	var opponent := _play.opponent()
	assert_int(gs.turn_number).is_equal(17)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	# You: countered twice, King Ghidorah(1991) rank III over II over I in
	# zone 3 (stack under it listed top first), no rage; your Dorat waits in zone 4.
	assert_str(CardUtils.base_id(you.current_monster)).is_equal(KING_GHIDORAH_1991)
	assert_array(_ids(you.monster_stack)).is_equal(["EBP02-048", "EBP02-047"])
	assert_int(you.monster_zone).is_equal(3)
	assert_int(you.rage).is_equal(0)
	assert_array(_ids(you.monster_deck)).is_equal(["ESD05-002"])
	assert_str(CardUtils.base_id(you.get_zone_top_card(ZONE_4))).is_equal(DORAT)
	assert_int(you.hand.size()).is_equal(7)
	assert_int(you.main_deck.size()).is_equal(40)
	assert_array(_ids(you.discard_pile)).is_equal([KING_GHIDORAH_1991, KING_GHIDORAH_1965])
	assert_bool(you.has_invaded_this_turn).is_false()
	assert_bool(you.has_played_monster_this_turn).is_false()
	# Them: rank II in zone 6, Godzilla(2023) (rank 7) in zone 8.
	assert_str(CardUtils.base_id(opponent.current_monster)).is_equal("ESD01-002")
	assert_int(opponent.monster_zone).is_equal(6)
	assert_str(CardUtils.base_id(opponent.get_zone_top_card(ZONE_8))).is_equal(GODZILLA_2023)
	assert_int(opponent.hand.size()).is_equal(5)
	assert_int(opponent.main_deck.size()).is_equal(44)
	assert_bool(opponent.discard_pile.is_empty()).is_true()


func test_the_lesson_plays_to_its_goal() -> void:
	_play = LessonPlay.new(LESSON)
	_answer_search_with(KING_GHIDORAH_1991)
	var you := _play.you()

	_play.explain_through(1, 2)

	# Step 3: Invade discarding Godzillasaurus is the one game action
	# allowed (Dorat ESD05-003, also invasion icon 1, is not); its Revenge
	# pick allows King Ghidorah(1991) only (no skip, not King Ghidorah(1965)).
	_play.expect_action_step(3, [[CardEnums.ActionType.INVADE, GODZILLASAURUS, {}]],
		[{"choice": "search_cards", "card": KING_GHIDORAH_1991}])
	await _invade(GODZILLASAURUS)

	# The Revenge opened once, after the advance (Q247), offering both
	# 《King Ghidorah》 monster cards in your discard pile.
	assert_array(_searches).is_equal([[KING_GHIDORAH_1991, KING_GHIDORAH_1965]])

	# Step 4: your monster moved into zone 4 and crushed Dorat (11.3.3;
	# Q40), which is in your discard pile; King Ghidorah(1991) is back in
	# your hand (the end condition).
	assert_int(_play.step()).is_equal(4)
	assert_int(you.monster_zone).is_equal(4)
	assert_bool(you.zone_has_battle_card(ZONE_4)).is_false()
	assert_array(_ids(you.discard_pile)).contains([DORAT, GODZILLASAURUS, KING_GHIDORAH_1965])
	assert_array(_ids(you.discard_pile)).not_contains([KING_GHIDORAH_1991])
	assert_array(_ids(you.hand)).contains([KING_GHIDORAH_1991])
	assert_int(you.hand.size()).is_equal(7)
	assert_array(_play.allowed_main_actions()).is_empty()

	# Step 5: rank III like your monster, and no monster played yet this
	# turn: it could be played (8.5.1) or discarded for rage (8.4.1).
	assert_bool(_play.runner.next()).is_true()
	_play.expect_explain(5)
	assert_int(you.get_monster_rank()).is_equal(3)
	assert_bool(you.has_played_monster_this_turn).is_false()

	# Step 6: the goal.
	assert_bool(_play.runner.next()).is_true()
	await _play.frames()
	_play.expect_goal(6)


func test_another_game_action_does_not_pass_the_invade_step() -> void:
	_play = LessonPlay.new(LESSON)
	_answer_search_with(KING_GHIDORAH_1991)
	_play.next_to(3)
	# Were the board to let it through, an invasion paid with Dorat
	# ESD05-003 resolves (the Revenge included) but is not the step's game
	# action.
	await _invade(DORAT_ESD05)
	assert_int(_play.step()).is_equal(3)


func test_back_returns_through_the_explain_steps_only() -> void:
	_play = LessonPlay.new(LESSON)
	_answer_search_with(KING_GHIDORAH_1991)
	await _play.check_back_stops_at(3, func() -> void: await _invade(GODZILLASAURUS))
