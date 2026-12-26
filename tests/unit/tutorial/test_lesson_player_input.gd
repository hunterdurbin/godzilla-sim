extends GdUnitTestSuite

## LessonPlayerInput and ScriptedSeatDriver on a LESSON match built by
## MatchFactory (hunterdurbin/godzilla-sim-issue-tracker#187;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 4, 26, 27; ADR 0009): the scripted seat's engine choices come from its
## script without a prompt signal, named engine moments hold until the
## lesson releases them, and scripted game actions wait for release.

const Cards := preload("res://tests/fixtures/cards.gd")

const HUMAN := 0
const SCRIPTED := 1

var _tm: TurnManager
var _input: LessonPlayerInput


func after_test() -> void:
	if _tm:
		_tm.teardown()
	_tm = null
	_input = null


## A LESSON match (seat 1 scripted) of hand-made cards: rank I monster in
## zone 1, two rank II candidates in the monster deck, plain battle cards.
## MatchFactory.setup takes the CardData node, but with every deck given no
## card data is read (fixtures/cards.gd dicts only).
func _lesson_match() -> void:
	var cfg := SessionConfig.new()
	cfg.is_lesson = true
	cfg.scripted_seats = [SCRIPTED] as Array[int]
	for i in range(2):
		var deck: Array = []
		for n in range(12):
			deck.append(Cards.battle(1, 1000, "DECK-%d-%d" % [i, n]))
		cfg.decks[i] = {
			"monster_deck": [
				Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "T-MON-R1"),
				Cards.monster(2, 8000, [CardEnums.CardTrait.GODZILLA], "T-MON-R2A"),
				Cards.monster(2, 9000, [CardEnums.CardTrait.GODZILLA], "T-MON-R2B"),
			],
			"main_deck": deck,
		}
	_tm = TurnManager.new()
	_input = LessonPlayerInput.new()
	_tm.player_input = _input
	_tm.setup(CardData, cfg)
	_input.bind_match(_tm)


## Gives the human a counter big enough to counter the scripted seat at its
## first counter check.
func _human_counters_on_turn_one() -> void:
	_tm.game_state.players[HUMAN].push_zone_card(2, Cards.battle(1, 50000, "BIG"))


func test_scripted_seats_rank_up_is_answered_from_its_script_with_no_signal() -> void:
	_lesson_match()
	_human_counters_on_turn_one()
	var asked: Array[int] = []
	_input.monster_rankup_requested.connect(
		func(pid: int, _m: Array[Dictionary], _v: Array[int], _p: String) -> void: asked.append(pid))
	_input.set_seat_script(SCRIPTED, [{"choice": "choose_rankup", "card": "T-MON-R2B"}])

	_tm.start_game(HUMAN)
	await _tm.submit_action(CardEnums.ActionType.PASS)

	assert_array(asked).is_empty()
	assert_str(CardUtils.base_id(_tm.game_state.players[SCRIPTED].current_monster)).is_equal("T-MON-R2B")


func test_a_held_counter_check_waits_until_released() -> void:
	_lesson_match()
	_human_counters_on_turn_one()
	_input.hold(LessonPlayerInput.COUNTER_CHECK, HUMAN)
	var countered: Array[int] = []
	_tm.events.counter_succeeded.connect(func(pid: int, _cp: int, _t: int, _rt: int, _et: int) -> void: countered.append(pid))

	_tm.start_game(HUMAN)
	await _tm.submit_action(CardEnums.ActionType.PASS)

	assert_dict(_input.held_moment()).is_equal({"moment": LessonPlayerInput.COUNTER_CHECK, "seat": HUMAN})
	assert_int(_tm.game_state.current_phase).is_equal(CardEnums.GamePhase.COUNTER)
	assert_array(countered).is_empty()

	assert_bool(_input.release(LessonPlayerInput.COUNTER_CHECK, HUMAN)).is_true()

	assert_dict(_input.held_moment()).is_empty()
	assert_array(countered).is_equal([HUMAN])
	# The turn ran on to the scripted seat's main phase.
	assert_int(_tm.game_state.current_player_id).is_equal(SCRIPTED)
	assert_int(_tm.flow_state).is_equal(TurnManager.FlowState.AWAITING_ACTION)


func test_phase_steps_never_ask_the_player_whatever_the_settings() -> void:
	_lesson_match()
	var asked: Array[String] = []
	_input.confirmation_requested.connect(func(_pid: int, _p: String, setting: String) -> void: asked.append(setting))
	var reached: Array = []
	_input.moment_reached.connect(func(m: StringName, seat: int, held: bool) -> void: reached.append([m, seat, held]))

	_tm.start_game(HUMAN)
	await _tm.submit_action(CardEnums.ActionType.PASS)

	assert_array(asked).is_empty()
	# Each named moment is reported, unheld, in game order: the human's
	# turn 1, then the scripted seat's start phase (the end-phase refill is
	# END_REFILL once, never START_DRAW).
	assert_array(reached).is_equal([
		[LessonPlayerInput.START_DRAW, HUMAN, false],
		[LessonPlayerInput.START_DISCARD, HUMAN, false],
		[LessonPlayerInput.START_RESET_RAGE, HUMAN, false],
		[LessonPlayerInput.COUNTER_CHECK, HUMAN, false],
		[LessonPlayerInput.END_PHASE_ADVANCE, HUMAN, false],
		[LessonPlayerInput.END_REFILL, HUMAN, false],
		[LessonPlayerInput.START_DRAW, SCRIPTED, false],
		[LessonPlayerInput.START_DISCARD, SCRIPTED, false],
		[LessonPlayerInput.START_RESET_RAGE, SCRIPTED, false],
	])


func test_a_held_end_refill_stops_after_the_advance_and_before_the_refill() -> void:
	_lesson_match()
	_input.hold(LessonPlayerInput.END_REFILL, HUMAN)
	_tm.start_game(HUMAN)
	var player := _tm.game_state.players[HUMAN]
	var zone_before := player.monster_zone
	player.hand.clear() # the refill has 5 cards to draw

	await _tm.submit_action(CardEnums.ActionType.PASS)

	assert_dict(_input.held_moment()).is_equal({"moment": LessonPlayerInput.END_REFILL, "seat": HUMAN})
	assert_int(_tm.game_state.current_player_id).is_equal(HUMAN)
	assert_int(_tm.game_state.current_phase).is_equal(CardEnums.GamePhase.END)
	assert_int(_tm.game_state.current_sub_phase).is_equal(2) # Refill Hand
	assert_int(player.monster_zone).is_equal(zone_before + 1) # advanced
	assert_int(player.hand.size()).is_equal(0) # not refilled yet

	assert_bool(_input.release(LessonPlayerInput.END_REFILL, HUMAN)).is_true()

	assert_dict(_input.held_moment()).is_empty()
	assert_int(player.hand.size()).is_equal(5)
	assert_int(_tm.game_state.current_player_id).is_equal(SCRIPTED)
	assert_int(_tm.flow_state).is_equal(TurnManager.FlowState.AWAITING_ACTION)


## Lesson 03's case: a full hand draws nothing, and the refill is still a moment.
func test_end_refill_is_a_moment_even_when_the_hand_is_full() -> void:
	_lesson_match()
	_input.hold(LessonPlayerInput.END_REFILL, HUMAN)
	_tm.start_game(HUMAN)
	var player := _tm.game_state.players[HUMAN]
	while player.hand.size() < 6:
		player.hand.append(Cards.battle(1, 1000, "EXTRA-%d" % player.hand.size()))

	await _tm.submit_action(CardEnums.ActionType.PASS)

	assert_dict(_input.held_moment()).is_equal({"moment": LessonPlayerInput.END_REFILL, "seat": HUMAN})
	assert_int(_tm.game_state.current_phase).is_equal(CardEnums.GamePhase.END)

	assert_bool(_input.release(LessonPlayerInput.END_REFILL, HUMAN)).is_true()

	assert_int(player.hand.size()).is_equal(6)
	assert_int(_tm.game_state.current_player_id).is_equal(SCRIPTED)


func test_teardown_mid_end_refill_hold_stops_before_the_refill() -> void:
	_lesson_match()
	_input.hold(LessonPlayerInput.END_REFILL, HUMAN)
	_tm.start_game(HUMAN)
	_tm.game_state.players[HUMAN].hand.clear()
	await _tm.submit_action(CardEnums.ActionType.PASS)
	var state := _tm.game_state

	_tm.teardown()

	assert_dict(_input.held_moment()).is_empty()
	assert_bool(_input.release(LessonPlayerInput.END_REFILL)).is_false()
	assert_int(state.players[HUMAN].hand.size()).is_equal(0) # the refill never ran
	assert_int(state.current_phase).is_equal(CardEnums.GamePhase.END)
	assert_int(state.current_player_id).is_equal(HUMAN)


func test_a_hold_released_before_the_engine_arrives_lets_the_moment_pass() -> void:
	_lesson_match()
	_input.hold(LessonPlayerInput.END_PHASE_ADVANCE, HUMAN)
	_tm.start_game(HUMAN)

	assert_bool(_input.release(LessonPlayerInput.END_PHASE_ADVANCE, HUMAN)).is_true()
	await _tm.submit_action(CardEnums.ActionType.PASS)

	assert_dict(_input.held_moment()).is_empty()
	assert_int(_tm.game_state.current_player_id).is_equal(SCRIPTED)
	assert_bool(_input.release(LessonPlayerInput.END_PHASE_ADVANCE, HUMAN)).is_false()


func test_a_seat_hold_skips_the_other_seats_moment() -> void:
	_lesson_match()
	_input.hold(LessonPlayerInput.START_DRAW, SCRIPTED)
	_tm.start_game(HUMAN)
	assert_dict(_input.held_moment()).is_empty() # the human's start draw passed

	await _tm.submit_action(CardEnums.ActionType.PASS)

	assert_dict(_input.held_moment()).is_equal({"moment": LessonPlayerInput.START_DRAW, "seat": SCRIPTED})
	assert_int(_tm.game_state.current_phase).is_equal(CardEnums.GamePhase.START)


func test_teardown_mid_hold_drops_the_hold_and_the_resumed_engine_stops() -> void:
	_lesson_match()
	_input.hold(LessonPlayerInput.COUNTER_CHECK)
	_tm.start_game(HUMAN)
	await _tm.submit_action(CardEnums.ActionType.PASS)
	var state := _tm.game_state

	_tm.teardown()

	assert_dict(_input.held_moment()).is_empty()
	assert_bool(_input.release(LessonPlayerInput.COUNTER_CHECK)).is_false()
	assert_int(state.current_phase).is_equal(CardEnums.GamePhase.COUNTER)
	assert_int(state.current_player_id).is_equal(HUMAN)


func test_a_scripted_game_action_is_submitted_only_after_release() -> void:
	_lesson_match()
	var driver := ScriptedSeatDriver.new(_tm, _input, SCRIPTED)
	driver.start()
	_input.hold(LessonPlayerInput.SCRIPTED_ACTION, SCRIPTED)
	_tm.start_game(HUMAN)
	await _tm.submit_action(CardEnums.ActionType.PASS)
	var scripted := _tm.game_state.players[SCRIPTED]
	var card_id := CardUtils.base_id(scripted.hand[0])
	_input.set_seat_script(SCRIPTED, [
		{"action": "PLAY_BATTLE", "card": card_id, "params": {"zone_index": 3}},
		{"action": CardEnums.ActionType.PASS},
	])
	var hand_before := scripted.hand.size()
	var resolved: Array[int] = []
	driver.action_resolved.connect(func(index: int, _e: Dictionary) -> void: resolved.append(index))
	await await_idle_frame()

	assert_dict(_input.held_moment()).is_equal({"moment": LessonPlayerInput.SCRIPTED_ACTION, "seat": SCRIPTED})
	assert_int(scripted.hand.size()).is_equal(hand_before)
	assert_int(_input.script_cursor(SCRIPTED)).is_equal(0)
	assert_array(resolved).is_empty()

	_input.release(LessonPlayerInput.SCRIPTED_ACTION, SCRIPTED)
	await await_idle_frame()
	await await_idle_frame()

	assert_str(CardUtils.base_id(scripted.get_zone_top_card(3))).is_equal(card_id)
	# The PASS followed unheld: the human's next turn is waiting.
	assert_int(_input.script_cursor(SCRIPTED)).is_equal(2)
	assert_array(resolved).is_equal([0, 1])
	assert_int(_tm.game_state.current_player_id).is_equal(HUMAN)
	driver.stop()


func test_a_scripted_discard_names_its_cards_and_is_reported_as_taken() -> void:
	_lesson_match()
	var hand := _tm.game_state.players[SCRIPTED].hand
	var last_id := CardUtils.base_id(hand[hand.size() - 1])
	var first_id := CardUtils.base_id(hand[0])
	var asked: Array[int] = []
	_input.hand_discard_requested.connect(func(pid: int, _n: int) -> void: asked.append(pid))
	var taken: Array = []
	_input.scripted_action_taken.connect(func(seat: int, index: int, _e: Dictionary) -> void: taken.append([seat, index]))
	_input.set_seat_script(SCRIPTED, [{"choice": "choose_hand_discards", "cards": [last_id, first_id]}])

	var picked: Array[int] = await _input.choose_hand_discards(SCRIPTED, 2, hand.size())

	assert_array(asked).is_empty()
	assert_array(picked).is_equal([hand.size() - 1, 0])
	assert_array(taken).is_equal([[SCRIPTED, 0]])


func test_a_script_entry_for_another_choice_diverges_and_stays() -> void:
	_lesson_match()
	var diverged: Array[int] = []
	_input.script_diverged.connect(func(seat: int, _r: String) -> void: diverged.append(seat))
	_input.set_seat_script(SCRIPTED, [{"choice": "select_zone", "value": 3}])

	var picked: int = await _input.choose_option(SCRIPTED, ["a", "b"] as Array[String], "pick")

	assert_int(picked).is_equal(0) # the PlayerInput default
	assert_array(diverged).is_equal([SCRIPTED])
	assert_int(_input.script_cursor(SCRIPTED)).is_equal(0)


func test_a_human_seat_choice_is_still_asked() -> void:
	_lesson_match()
	_input.choice_requested.connect(func(pid: int, _o: Array[String], _p: String) -> void: _input.resolve_choice(pid, 1))

	var picked: int = await _input.choose_option(HUMAN, ["a", "b"] as Array[String], "pick")

	assert_int(picked).is_equal(1)


func test_the_games_end_is_a_moment_of_the_winner() -> void:
	_lesson_match()
	_human_counters_on_turn_one()
	_tm.game_state.players[SCRIPTED].set_monster_deck([] as Array[Dictionary])
	_input.hold(LessonPlayerInput.GAME_OVER)

	_tm.start_game(HUMAN)
	await _tm.submit_action(CardEnums.ActionType.PASS)

	assert_bool(_tm.is_game_over).is_true()
	assert_dict(_input.held_moment()).is_equal({"moment": LessonPlayerInput.GAME_OVER, "seat": HUMAN})
	assert_bool(_input.release(LessonPlayerInput.GAME_OVER)).is_true()
	assert_dict(_input.held_moment()).is_empty()


func test_a_scripted_action_the_rules_refuse_is_not_submitted() -> void:
	_lesson_match()
	var driver := ScriptedSeatDriver.new(_tm, _input, SCRIPTED)
	driver.start()
	var diverged: Array[int] = []
	_input.script_diverged.connect(func(seat: int, _r: String) -> void: diverged.append(seat))
	_tm.start_game(HUMAN)
	# Zone index 0 is the scripted seat's monster's zone (5.11.1.1).
	var card_id := CardUtils.base_id(_tm.game_state.players[SCRIPTED].hand[0])
	_input.set_seat_script(SCRIPTED, [{"action": "PLAY_BATTLE", "card": card_id, "params": {"zone_index": 0}}])
	await _tm.submit_action(CardEnums.ActionType.PASS)
	await await_idle_frame()

	assert_array(diverged).is_equal([SCRIPTED])
	assert_int(_input.script_cursor(SCRIPTED)).is_equal(0)
	assert_int(_tm.flow_state).is_equal(TurnManager.FlowState.AWAITING_ACTION)
	assert_int(_tm.game_state.current_player_id).is_equal(SCRIPTED)
	driver.stop()


func test_an_unscripted_choice_with_more_than_one_answer_diverges() -> void:
	_lesson_match()
	var diverged: Array[int] = []
	_input.script_diverged.connect(func(seat: int, _r: String) -> void: diverged.append(seat))

	var only: int = await _input.choose_option(SCRIPTED, ["a"] as Array[String], "one answer")
	assert_array(diverged).is_empty()
	var picked: int = await _input.choose_option(SCRIPTED, ["a", "b"] as Array[String], "two answers")

	assert_int(only).is_equal(0)
	assert_int(picked).is_equal(0)
	assert_array(diverged).is_equal([SCRIPTED])


func test_a_scripted_dont_evolve_is_taken_only_where_offered() -> void:
	_lesson_match()
	var diverged: Array[int] = []
	_input.script_diverged.connect(func(seat: int, _r: String) -> void: diverged.append(seat))
	var none: Array[Dictionary] = []
	var decline_entry := {"choice": "search_cards", "decline": true}
	# A blocked Evolve's search (nothing to pick): skip and "don't evolve"
	# are two answers, so the scripted seat needs an entry.
	_input.set_seat_script(SCRIPTED, [decline_entry, decline_entry])
	var declined: Dictionary = await _input.search_cards(SCRIPTED, none, none, "blocked", true,
			PlayerInput.SearchDecline.EVOLVE_BLOCKED)
	assert_bool(PlayerInput.is_declined_search(declined)).is_true()
	assert_array(diverged).is_empty()
	# A search that offers no decline: the entry is a bad answer.
	var plain: Dictionary = await _input.search_cards(SCRIPTED, none, none, "plain", true,
			PlayerInput.SearchDecline.NONE)
	assert_bool(PlayerInput.is_declined_search(plain)).is_false()
	assert_array(diverged).is_equal([SCRIPTED])
	# No entry for a blocked Evolve's search: it has two answers.
	_input.set_seat_script(SCRIPTED, [])
	await _input.search_cards(SCRIPTED, none, none, "blocked", true, PlayerInput.SearchDecline.EVOLVE_BLOCKED)
	assert_array(diverged).is_equal([SCRIPTED, SCRIPTED])


func test_numbers_from_parsed_data_answer_as_ints() -> void:
	_lesson_match()
	_input.set_seat_script(SCRIPTED, [{"choice": "choose_option", "value": 1.0}])

	var picked: int = await _input.choose_option(SCRIPTED, ["a", "b"] as Array[String], "pick")

	assert_int(picked).is_equal(1)


func test_a_scripted_deck_arrangement_names_kept_and_discarded_cards() -> void:
	_lesson_match()
	var cards: Array[Dictionary] = [Cards.battle(1, 1000, "TOP-A"), Cards.battle(1, 1000, "TOP-B"), Cards.battle(1, 1000, "TOP-C")]
	_input.set_seat_script(SCRIPTED, [{"choice": "arrange_deck", "keep": ["TOP-C", "TOP-A"], "discard": ["TOP-B"]}])

	var arranged: Dictionary = await _input.arrange_deck(SCRIPTED, cards, "arrange")

	assert_array(arranged["keep"]).is_equal([cards[2], cards[0]])
	assert_array(arranged["discard"]).is_equal([cards[1]])


## An abandoned lesson (GLOSSARY.md, #192): a decision its resumed effect
## still asks of the scripted seat takes the default, quietly.
func test_a_scripted_choice_after_teardown_takes_the_default_without_diverging() -> void:
	_lesson_match()
	var diverged: Array[int] = []
	_input.script_diverged.connect(func(seat: int, _r: String) -> void: diverged.append(seat))
	_input.teardown()

	var picked: int = await _input.choose_option(SCRIPTED, ["a", "b"] as Array[String], "two answers")

	assert_int(picked).is_equal(0)
	assert_array(diverged).is_empty()
