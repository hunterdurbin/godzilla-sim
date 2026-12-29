extends GdUnitTestSuite

## Play and activation flights (hunterdurbin/godzilla-sim-issue-tracker#244;
## hunterdurbin/godzilla-sim-issue-tracker#239 row 4): every play primitive
## (EnterZone.enter / enter_stack / play_strategy / play_monster) and every
## ability resolution (CheckTiming.open_ability_entry) emits one flight the
## board showcases.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


func _record(events: GameEvents) -> Array[Dictionary]:
	var flights: Array[Dictionary] = []
	events.card_flight.connect(func(f: Dictionary) -> void: flights.append(f))
	return flights


func _of(flights: Array[Dictionary], cause: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f in flights:
		if f[CardFlight.KEY_CAUSE] == cause:
			out.append(f)
	return out


func _assert_flight(f: Dictionary, ids: Array, from: Dictionary, to: Dictionary) -> void:
	assert_array(f[CardFlight.KEY_CARD_IDS]).contains_exactly(ids)
	assert_dict(f[CardFlight.KEY_FROM]).is_equal(from)
	assert_dict(f[CardFlight.KEY_TO]).is_equal(to)


func test_the_play_action_flies_a_battle_card_from_the_hand_to_its_zone() -> void:
	var state := States.make_state({
		"p0": {"hand": [Cards.battle(1, 3000, "B1")]},
		"p1": {"monster_zone": 5},
	})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 2}, state)

	var plays := _of(flights, CardFlight.CAUSE_PLAY_BATTLE)
	assert_int(plays.size()).is_equal(1)
	if plays.size() == 1:
		_assert_flight(plays[0], ["B1"], LogPlace.location(0, LogPlace.AREA_HAND),
				LogPlace.location(0, LogPlace.AREA_ZONE, 2))


func test_evolve_flies_the_deck_card_onto_the_zone_and_a_token_comes_from_nowhere() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 3000, "UNDER")}}})
	var session := States.make_session(state)
	var flights := _record(session["events"])
	var ez: EnterZone = session["effect_handler"].enter_zone

	ez.enter(0, Cards.battle(2, 5000, "EVO"), 3, EnterZone.Source.EVOLUTION)
	ez.enter(0, Cards.battle(1, 1000, "TOK_tok_1"), 5, EnterZone.Source.TOKEN)

	var plays := _of(flights, CardFlight.CAUSE_PLAY_BATTLE)
	assert_int(plays.size()).is_equal(2)
	if plays.size() == 2:
		_assert_flight(plays[0], ["EVO"], LogPlace.location(0, LogPlace.AREA_DECK),
				LogPlace.location(0, LogPlace.AREA_ZONE, 3))
		_assert_flight(plays[1], ["TOK_tok_1"], {}, LogPlace.location(0, LogPlace.AREA_ZONE, 5))


func test_a_rule_illegal_entry_flies_nothing() -> void:
	var state := States.make_state({"p0": {"monster_zone": 2}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].enter_zone.enter(0, Cards.battle(1, 1000, "B"), 1, EnterZone.Source.TOKEN)

	assert_int(_of(flights, CardFlight.CAUSE_PLAY_BATTLE).size()).is_equal(0)


func test_the_activate_action_flies_a_strategy_card_to_its_strategy_zone() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.strategy(1, "S1")], "monster_zone": 3}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_STRATEGY,
			{"hand_index": 0, "strategy_index": 1}, state)

	var plays := _of(flights, CardFlight.CAUSE_PLAY_STRATEGY)
	assert_int(plays.size()).is_equal(1)
	if plays.size() == 1:
		_assert_flight(plays[0], ["S1"], LogPlace.location(0, LogPlace.AREA_HAND),
				LogPlace.location(0, LogPlace.AREA_STRATEGY, 1))


func test_a_monster_play_flies_from_the_hand_and_a_rank_up_from_the_monster_deck() -> void:
	var line := Cards.monster_line()
	var state := States.make_state({"p0": {"current_monster": line[0], "hand": [line[1]],
			"monster_deck": [line[2]]}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_MONSTER, {"hand_index": 0}, state)
	session["action_handler"].plays.play_monster_from_effect(state, 0, line[2])

	var plays := _of(flights, CardFlight.CAUSE_PLAY_MONSTER)
	assert_int(plays.size()).is_equal(2)
	if plays.size() == 2:
		_assert_flight(plays[0], [line[1]["id"]], LogPlace.location(0, LogPlace.AREA_HAND),
				LogPlace.location(0, LogPlace.AREA_MONSTER))
		_assert_flight(plays[1], [line[2]["id"]], LogPlace.location(0, LogPlace.AREA_MONSTER_DECK),
				LogPlace.location(0, LogPlace.AREA_MONSTER))


func test_a_resolving_ability_flies_its_card_out_of_its_place_and_back() -> void:
	var card := Cards.battle(1, 3000, "SRC")
	var state := States.make_state({"p1": {"zone_cards": {4: card}}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["effect_handler"].check_timing.run_effect(1, card, func() -> void: pass, "on_enter")

	var acts := _of(flights, CardFlight.CAUSE_ACTIVATE)
	assert_int(acts.size()).is_equal(1)
	if acts.size() == 1:
		var at := LogPlace.location(1, LogPlace.AREA_ZONE, 4)
		_assert_flight(acts[0], ["SRC"], at, at)


func test_an_ability_flies_from_its_masters_side_when_both_seats_share_the_id() -> void:
	# The fixture's monsters share the id "T-MON"; a match's never do (MatchFactory).
	var state := States.make_state({})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["effect_handler"].check_timing.run_effect(0, state.players[0].current_monster,
			func() -> void: pass, "on_phase_start")

	var acts := _of(flights, CardFlight.CAUSE_ACTIVATE)
	assert_int(acts.size()).is_equal(1)
	if acts.size() == 1:
		var at := LogPlace.location(0, LogPlace.AREA_MONSTER)
		_assert_flight(acts[0], ["T-MON"], at, at)


func test_an_ability_of_a_card_in_a_hand_flies_nothing() -> void:
	var card := Cards.battle(1, 1000, "IN_HAND")
	var state := States.make_state({"p0": {"hand": [card]}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["effect_handler"].check_timing.run_effect(0, card, func() -> void: pass, "on_discard")

	assert_int(_of(flights, CardFlight.CAUSE_ACTIVATE).size()).is_equal(0)


func test_a_stack_played_from_under_a_strategy_card_flies_from_its_strategy_zone() -> void:
	# EBP05-058: the stack leaves the strategy zone its strategy card stands
	# in, not the whole strategy area (hunterdurbin/godzilla-sim#373 review).
	var prison := Cards.strategy(5, "PRISON")
	var state := States.make_state({"p0": {"monster_zone": 1, "strategy_zones": [{}, prison],
		"zone_cards": {3: Cards.battle(1, 1000, "HELD")}}})
	var input := ScriptedPlayerInput.new()
	var session := States.make_session(state, input)
	var handler: EffectHandler = session["effect_handler"]
	handler.place_battle_cards_under_strategy(0, [3] as Array[int], state.players[0].strategy_zones[1])
	var flights := _record(session["events"])
	input.answers = {"select_zone": [5]}

	await handler.play_stacks_under_strategy(0, state.players[0].strategy_zones[1])

	var plays := _of(flights, CardFlight.CAUSE_PLAY_BATTLE)
	assert_int(plays.size()).is_equal(1)
	if plays.size() == 1:
		_assert_flight(plays[0], ["HELD"], LogPlace.location(0, LogPlace.AREA_STRATEGY, 1),
				LogPlace.location(0, LogPlace.AREA_ZONE, 5))


func test_an_ability_of_a_card_on_no_board_place_flies_nothing() -> void:
	var state := States.make_state({})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["effect_handler"].check_timing.run_effect(0, Cards.battle(1, 1000, "NOWHERE"),
			func() -> void: pass, "on_enter")

	assert_int(_of(flights, CardFlight.CAUSE_ACTIVATE).size()).is_equal(0)


# --- An ability set off by its own card's play
# (hunterdurbin/godzilla-sim-issue-tracker#239 row 24) ---

const ENTERS := "test://play_flights_enters"


## An <Enter> (on_enter) that does nothing.
class Enters:
	extends CardEffect

	func on_enter(_ctx: EffectContext) -> void:
		pass


func _entering(card: Dictionary) -> Dictionary:
	card["effect_script"] = ENTERS
	return card


func _enters_session(state: GameState) -> Dictionary:
	var session := States.make_session(state)
	(session["effect_handler"] as EffectHandler).registry.register_for_test(ENTERS, Enters.new(),
			["on_enter"])
	return session


## The activation flights of `flights`, as [id, by_play] pairs.
func _activations(flights: Array[Dictionary]) -> Array:
	return _of(flights, CardFlight.CAUSE_ACTIVATE).map(func(f: Dictionary) -> Array:
		return [str(f[CardFlight.KEY_CARD_IDS][0]), bool(f.get(CardFlight.KEY_BY_PLAY, false))])


func test_a_battle_cards_enter_set_off_by_its_play_flies_marked_by_play() -> void:
	var state := States.make_state({"p0": {"hand": [_entering(Cards.battle(1, 3000, "ENTER"))]},
			"p1": {"monster_zone": 5}})
	var session := _enters_session(state)
	var flights := _record(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 2}, state)
	await session["effect_handler"].check_timing.resolve()

	assert_array(_activations(flights)).contains_exactly([["ENTER", true]])


func test_a_tokens_strategys_and_monsters_enter_fly_marked_by_play() -> void:
	var line := Cards.monster_line()
	var state := States.make_state({"p0": {"current_monster": line[0],
			"hand": [_entering(Cards.strategy(1, "S_ENTER")), _entering(line[1])], "monster_zone": 3}})
	var session := _enters_session(state)
	var flights := _record(session["events"])
	var ct: CheckTiming = session["effect_handler"].check_timing

	session["effect_handler"].enter_zone.enter(0, _entering(Cards.battle(1, 1000, "TOK_tok_1")), 5,
			EnterZone.Source.TOKEN)
	await ct.resolve()
	await session["action_handler"].execute(CardEnums.ActionType.PLAY_STRATEGY,
			{"hand_index": 0, "strategy_index": 1}, state)
	await ct.resolve()
	await session["action_handler"].execute(CardEnums.ActionType.PLAY_MONSTER, {"hand_index": 0}, state)
	await ct.resolve()

	assert_array(_activations(flights)).contains_exactly([
		["TOK_tok_1", true], ["S_ENTER", true], [str(line[1]["id"]), true]])


func test_an_ability_used_later_or_an_enter_set_off_again_is_not_marked_by_play() -> void:
	var state := States.make_state({"p0": {"current_monster": _entering(Cards.monster(1, 5000,
			[CardEnums.CardTrait.GODZILLA], "MON_ENTER"))}})
	var session := _enters_session(state)
	var flights := _record(session["events"])
	var handler: EffectHandler = session["effect_handler"]

	await handler.check_timing.run_effect(0, state.players[0].current_monster, func() -> void: pass,
			"on_phase_start")
	# EBP04-041 (The New Gotengo) sets the monster's <Enter> off again.
	handler.dispatcher.trigger_all_monster_enter_abilities(0)
	await handler.check_timing.resolve()

	assert_array(_activations(flights)).contains_exactly([["MON_ENTER", false], ["MON_ENTER", false]])


func test_the_by_play_mark_survives_the_wire_and_every_viewer() -> void:
	var at := LogPlace.location(0, LogPlace.AREA_ZONE, 2)
	var flight := CardFlight.make(["X"], at, at, CardFlight.CAUSE_ACTIVATE, 4, false, true)

	assert_bool(CardFlight.from_wire(JSON.parse_string(JSON.stringify(flight))).get(
			CardFlight.KEY_BY_PLAY, false)).is_true()
	assert_bool(CardFlight.for_viewer(flight, 1).get(CardFlight.KEY_BY_PLAY, false)).is_true()
	assert_bool(CardFlight.make(["X"], at, at, CardFlight.CAUSE_ACTIVATE, 4).has(CardFlight.KEY_BY_PLAY)) \
			.is_false()
