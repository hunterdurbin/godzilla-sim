extends GdUnitTestSuite

## Deck and remaining card flights (hunterdurbin/godzilla-sim-issue-tracker#248;
## ADR 0012, hunterdurbin/godzilla-sim-issue-tracker#239 rows 2, 4, 9, 10):
## deck searches and other adds to a hand, cards put on top or bottom of a
## deck or shuffled in (the shuffle a deck jostle), the discard pile refilling
## the deck, recursion out of the discard pile, cards put under a card from
## off the field, tokens removed from the game, reveals (a flip in place) and
## the 11.4 illegal-card cleanup. A card the primitives take out of an area
## before a later one puts it somewhere flies from the area it was taken from.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


func _deck(n: int, prefix: String = "D") -> Array:
	var deck: Array = []
	for i in range(n):
		deck.append(Cards.battle(1, 1000, "%s%d" % [prefix, i]))
	return deck


func _record(events: GameEvents) -> Array[Dictionary]:
	var flights: Array[Dictionary] = []
	events.card_flight.connect(func(f: Dictionary) -> void: flights.append(f))
	return flights


func _ids(flight: Dictionary) -> Array:
	return flight[CardFlight.KEY_CARD_IDS]


func _loc(seat: int, area: String, index: int = -1) -> Dictionary:
	return LogPlace.location(seat, area, index)


func _causes(flights: Array[Dictionary]) -> Array:
	var out: Array = []
	for f in flights:
		out.append(f[CardFlight.KEY_CAUSE])
	return out


func _session(state: GameState, input: ScriptedPlayerInput = null) -> Dictionary:
	return States.make_session(state, input if input else ScriptedPlayerInput.new())


func _as_effect(handler: EffectHandler, body: Callable) -> void:
	await handler.check_timing.run_effect(0, {"id": "SRC"}, body)


# --- Deck search to hand ---

func test_a_deck_search_shuffles_the_deck_then_flies_the_card_to_the_hand_face_down_for_the_opponent() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(3)}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{"id": "D1"}]}
	var session := _session(state, input)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		var found: Dictionary = await handler.search_deck(0, func(_c: Dictionary) -> bool: return true, "")
		handler.add_card_to_hand(0, found))

	assert_array(_causes(flights)).contains_exactly([CardFlight.CAUSE_DECK_SHUFFLE, CardFlight.CAUSE_ADD_TO_HAND])
	if flights.size() != 2:
		return
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_DECK))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_DECK))
	var add := flights[1]
	assert_dict(add[CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_DECK))
	assert_dict(add[CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_HAND))
	assert_array(_ids(add)).contains_exactly(["D1"])
	assert_array(_ids(CardFlight.for_viewer(add, 0))).contains_exactly(["D1"])
	assert_array(_ids(CardFlight.for_viewer(add, 1))).contains_exactly([""])


func test_a_revealed_search_flips_the_card_at_the_deck_and_flies_it_face_up_for_both_seats() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(3)}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{"id": "D2"}]}
	var session := _session(state, input)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		var found: Dictionary = await handler.search_deck(0, func(_c: Dictionary) -> bool: return true, "")
		handler.reveal([found])
		handler.add_card_to_hand(0, found))

	assert_array(_causes(flights)).contains_exactly([CardFlight.CAUSE_DECK_SHUFFLE, CardFlight.CAUSE_REVEAL,
			CardFlight.CAUSE_ADD_TO_HAND])
	if flights.size() != 3:
		return
	var reveal := flights[1]
	assert_dict(reveal[CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_DECK))
	assert_dict(reveal[CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_DECK))
	assert_array(_ids(CardFlight.for_viewer(reveal, 1))).contains_exactly(["D2"])
	assert_array(_ids(CardFlight.for_viewer(flights[2], 1))).contains_exactly(["D2"])


func test_a_reveal_of_a_hand_card_flips_it_at_the_hand() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "H")]}})
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		handler.reveal([state.players[0].hand[0]] as Array[Dictionary]))

	assert_int(flights.size()).is_equal(1)
	if flights.is_empty():
		return
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_REVEAL)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_HAND))
	assert_array(_ids(CardFlight.for_viewer(flights[0], 1))).contains_exactly(["H"])


## Every seat holds a card of the same id (in this fixture; a match gives each
## its own, MatchFactory): it flips on the side it was revealed on.
func test_a_reveal_of_a_monster_deck_card_flips_it_on_its_own_side(others: String,
		test_parameters := [["monster_deck"], ["discard_pile"]]) -> void:
	for seat: int in [0, 1]:
		var state := States.make_state()
		(state.players[seat].monster_deck as Array).append(Cards.battle(1, 1000, "M"))
		(state.players[1 - seat].get(others) as Array).append(Cards.battle(1, 1000, "M"))
		var session := _session(state)
		var flights := _record(session["events"])

		await _as_effect(session["effect_handler"], func() -> void:
			(session["effect_handler"] as EffectHandler).reveal(
					[state.players[seat].monster_deck[0]] as Array[Dictionary]))

		assert_array(flights.map(func(f: Dictionary) -> Dictionary: return f[CardFlight.KEY_FROM])) \
				.is_equal([_loc(seat, LogPlace.AREA_MONSTER_DECK)])


func test_reveal_deck_top_add_to_hand_flips_the_cards_adds_one_and_jostles_the_rest_back() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(5)}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{"id": "D1"}]}
	var session := _session(state, input)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		await handler.reveal_deck_top_add_to_hand(0, 3, func(_c: Dictionary) -> bool: return true, ""))

	# The cards shuffled back never left the deck's place: only the jostle.
	assert_array(_causes(flights)).contains_exactly([CardFlight.CAUSE_REVEAL, CardFlight.CAUSE_ADD_TO_HAND,
			CardFlight.CAUSE_DECK_SHUFFLE])
	if flights.size() != 3:
		return
	assert_array(_ids(flights[0])).contains_exactly(["D0", "D1", "D2"])
	assert_array(_ids(CardFlight.for_viewer(flights[1], 1))).contains_exactly(["D1"])


# --- Recursion out of the discard pile ---

func test_a_card_returned_from_the_discard_pile_flies_to_the_hand_face_up() -> void:
	var state := States.make_state()
	state.players[0].discard_pile.append(Cards.battle(1, 1000, "R"))
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		var card: Dictionary = await handler.search_discard(0, func(_c: Dictionary) -> bool: return true, "")
		handler.return_discard_to_hand(0, card))

	assert_int(flights.size()).is_equal(1)
	if flights.is_empty():
		return
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_ADD_TO_HAND)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_DISCARD))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_HAND))
	assert_array(_ids(CardFlight.for_viewer(flights[0], 1))).contains_exactly(["R"])


func test_a_card_from_the_discard_pile_put_on_top_of_the_deck_flies_there() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(2)}})
	state.players[0].discard_pile.append(Cards.battle(1, 1000, "R"))
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		handler.put_card_on_top_of_deck(0, state.players[0].discard_pile[0]))

	assert_int(flights.size()).is_equal(1)
	if flights.is_empty():
		return
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_DECK_MOVE)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_DISCARD))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_DECK))


func test_a_card_from_the_discard_pile_placed_under_a_zone_card_flies_to_the_zone() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 1000, "TOP")}}})
	state.players[0].discard_pile.append(Cards.battle(1, 1000, "R"))
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		handler.place_card_under_zone(state.players[0], state.players[0].discard_pile[0], 3))

	assert_int(flights.size()).is_equal(1)
	if flights.is_empty():
		return
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_PLACE_UNDER)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_DISCARD))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_ZONE, 3))


func test_cards_placed_under_the_monster_fly_from_the_discard_pile_and_the_monster_deck_together() -> void:
	var from_deck := Cards.monster(2, 7000, [CardEnums.CardTrait.GODZILLA], "MD")
	var state := States.make_state({"p0": {"monster_deck": [from_deck]}})
	state.players[0].discard_pile.append(Cards.battle(1, 1000, "R"))
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		handler.place_cards_under_monster(0, [state.players[0].discard_pile[0], from_deck] as Array[Dictionary]))

	assert_int(flights.size()).is_equal(2)
	if flights.size() != 2:
		return
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_DISCARD))
	assert_dict(flights[1][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_MONSTER_DECK))
	for f in flights:
		assert_str(f[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_PLACE_UNDER)
		assert_dict(f[CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_MONSTER))
	assert_int(int(flights[0][CardFlight.KEY_GROUP])).is_equal(int(flights[1][CardFlight.KEY_GROUP]))


# --- Top / bottom of the deck, shuffles ---

func test_a_hand_card_put_on_the_bottom_of_the_deck_flies_there_face_down_for_the_opponent() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "H")]}})
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		var card: Dictionary = await handler.take_hand_card(0, func(_c: Dictionary) -> bool: return true, "")
		handler.put_card_on_bottom_of_deck(0, card))

	assert_int(flights.size()).is_equal(1)
	if flights.is_empty():
		return
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_DECK_MOVE)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_HAND))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_DECK))
	assert_array(_ids(CardFlight.for_viewer(flights[0], 1))).contains_exactly([""])


func test_a_zone_card_returned_to_the_deck_bottom_flies_with_the_cards_under_it_to_the_discard() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Cards.battle(1, 1000, "UNDER")}}})
	state.players[0].push_zone_card(2, Cards.battle(1, 1000, "TOP"))
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		handler.move_zone_card_to_deck_bottom(state.players[0], state.players[0].get_zone_top_card(2)))

	assert_int(flights.size()).is_equal(2)
	if flights.size() != 2:
		return
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_DECK_MOVE)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_ZONE, 2))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_DECK))
	assert_array(_ids(flights[0])).contains_exactly(["TOP"])
	assert_dict(flights[1][CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_DISCARD))
	assert_array(_ids(flights[1])).contains_exactly(["UNDER"])
	assert_int(int(flights[0][CardFlight.KEY_GROUP])).is_equal(int(flights[1][CardFlight.KEY_GROUP]))


func test_a_hand_shuffled_into_the_deck_flies_there_then_the_deck_jostles() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "A"), Cards.battle(1, 1000, "B")],
			"main_deck": _deck(2)}})
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		handler.shuffle_hand_into_deck(0))

	assert_array(_causes(flights)).contains_exactly([CardFlight.CAUSE_SHUFFLE_IN, CardFlight.CAUSE_DECK_SHUFFLE])
	if flights.size() != 2:
		return
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_HAND))
	assert_array(_ids(flights[0])).contains_exactly(["A", "B"])
	assert_array(_ids(flights[1])).is_empty()


func test_the_discard_pile_shuffled_into_the_deck_refills_it_then_the_deck_jostles() -> void:
	var state := States.make_state()
	state.players[0].discard_pile.append(Cards.battle(1, 1000, "X"))
	state.players[0].discard_pile.append(Cards.battle(1, 1000, "Y"))
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		handler.shuffle_discard_into_deck(0))

	assert_array(_causes(flights)).contains_exactly([CardFlight.CAUSE_DECK_REFILL, CardFlight.CAUSE_DECK_SHUFFLE])
	if flights.size() != 2:
		return
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_DISCARD))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_DECK))
	assert_array(_ids(CardFlight.for_viewer(flights[0], 1))).contains_exactly(["X", "Y"])


func test_an_empty_deck_draw_refills_the_deck_before_the_draw_flies() -> void:
	var state := States.make_state()
	state.players[0].discard_pile.append(Cards.battle(1, 1000, "X"))
	var session := _session(state)
	var flights := _record(session["events"])

	session["action_handler"].execute_start_phase_draw(state)

	assert_array(_causes(flights)).contains_exactly([CardFlight.CAUSE_DECK_REFILL, CardFlight.CAUSE_DECK_SHUFFLE,
			CardFlight.CAUSE_DRAW])


# --- Deck → discard ---

func test_a_mill_flies_from_the_deck_to_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(3)}})
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])
	var ctx := EffectContext.create(state, 0, {"id": "SRC"}, handler)

	await _as_effect(handler, func() -> void:
		await ctx.mill(2, false))

	assert_int(flights.size()).is_equal(1)
	if flights.is_empty():
		return
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_EFFECT_DISCARD)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_DECK))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_DISCARD))
	assert_array(_ids(CardFlight.for_viewer(flights[0], 1))).contains_exactly(["D0", "D1"])


func test_deck_top_cards_not_picked_fly_to_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(4)}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{}]}
	var session := _session(state, input)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		await handler.search_and_discard_deck_top(0, 2, func(_c: Dictionary) -> bool: return false, ""))

	var discards: Array[Dictionary] = []
	for f in flights:
		if f[CardFlight.KEY_CAUSE] == CardFlight.CAUSE_EFFECT_DISCARD:
			discards.append(f)
	assert_int(discards.size()).is_equal(1)
	if discards.is_empty():
		return
	assert_dict(discards[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_DECK))
	assert_array(_ids(discards[0])).contains_exactly(["D0", "D1"])


# --- Tokens, the 11.4 cleanup ---

func test_a_destroyed_token_is_removed_from_the_game() -> void:
	var token := Cards.battle(1, 5000, "TOK")
	token["traits"] = [CardEnums.CardTrait.TOKEN]
	var state := States.make_state({"p1": {"zone_cards": {4: token}}})
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await _as_effect(handler, func() -> void:
		await handler.destroy_zones(state.players[1], [4] as Array[int]))

	assert_int(flights.size()).is_equal(1)
	if flights.is_empty():
		return
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_REMOVE_FROM_GAME)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(1, LogPlace.AREA_ZONE, 4))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_empty()
	assert_array(_ids(flights[0])).contains_exactly(["TOK"])


func test_an_illegal_card_on_a_zone_flies_to_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"zone_cards": {5: Cards.strategy(1, "S")}}})
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	handler.check_timing.perform_rule_actions()

	assert_int(flights.size()).is_equal(1)
	if flights.is_empty():
		return
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_ILLEGAL_CARD)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_ZONE, 5))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_DISCARD))


func test_an_illegal_card_in_a_strategy_zone_flies_to_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"strategy_zones": [Cards.battle(1, 1000, "B")]}})
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	handler.check_timing.perform_rule_actions()

	assert_int(flights.size()).is_equal(1)
	if flights.is_empty():
		return
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_ILLEGAL_CARD)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_loc(0, LogPlace.AREA_STRATEGY, 0))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_loc(0, LogPlace.AREA_DISCARD))


# --- The wire ---

func test_a_revealed_flight_survives_the_wire() -> void:
	var flight := CardFlight.make(["X"], _loc(0, LogPlace.AREA_DECK), _loc(0, LogPlace.AREA_HAND),
			CardFlight.CAUSE_ADD_TO_HAND, 3, true)
	var decoded := CardFlight.from_wire(JSON.parse_string(JSON.stringify(flight)))
	assert_array(_ids(CardFlight.for_viewer(decoded, 1))).contains_exactly(["X"])


func test_a_taken_card_that_is_played_keeps_no_origin_for_a_later_move() -> void:
	# A card a discard search took, then played into a zone: a later move of
	# it must not fly from the discard pile (that would also show its id to
	# the opponent on a hidden move).
	var state := States.make_state()
	state.players[0].discard_pile.append(Cards.battle(1, 1000, "R"))
	var session := _session(state)
	var handler: EffectHandler = session["effect_handler"]

	await _as_effect(handler, func() -> void:
		var card: Dictionary = await handler.search_discard(0, func(_c: Dictionary) -> bool: return true, "")
		handler.mover.play_from_discard(0, card, 3)
		assert_dict(handler.mover.take_origin(card)).is_empty())
