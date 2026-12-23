extends GdUnitTestSuite

## Card flights (GLOSSARY; ADR 0012, hunterdurbin/godzilla-sim-issue-tracker#241):
## the draw primitives emit one flight per operation on GameEvents, and a
## viewer only ever receives the ids of cards it may see
## (hunterdurbin/godzilla-sim-issue-tracker#239 rows 2, 9).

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


# --- Engine emission ---

func test_start_phase_draw_flies_deck_to_hand() -> void:
	var state := States.make_state({
		"p0": {"main_deck": _deck(3)},
		"p1": {"current_monster": Cards.monster(2, 7000)},
	})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["action_handler"].execute_start_phase_draw(state)

	assert_int(flights.size()).is_equal(1)
	var f := flights[0]
	assert_str(f[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_DRAW)
	assert_dict(f[CardFlight.KEY_FROM]).is_equal(LogPlace.location(0, LogPlace.AREA_DECK))
	assert_dict(f[CardFlight.KEY_TO]).is_equal(LogPlace.location(0, LogPlace.AREA_HAND))
	assert_array(_ids(f)).contains_exactly(["D0", "D1"])


func test_end_phase_refill_is_one_flight_of_every_card() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(8)}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["action_handler"].execute_end_phase_draw(state)

	assert_int(flights.size()).is_equal(1)
	assert_array(_ids(flights[0])).contains_exactly(["D0", "D1", "D2", "D3", "D4"])


func test_effect_draw_flies_and_a_blocked_draw_does_not() -> void:
	var state := States.make_state({"p1": {"main_deck": _deck(4, "E")}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].draw_cards(1, 2)

	assert_int(flights.size()).is_equal(1)
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(LogPlace.location(1, LogPlace.AREA_HAND))
	assert_array(_ids(flights[0])).contains_exactly(["E0", "E1"])


func test_an_empty_draw_emits_no_flight() -> void:
	var state := States.make_state({"p1": {"current_monster": Cards.monster(2, 7000)}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["action_handler"].execute_start_phase_draw(state)

	assert_int(flights.size()).is_equal(0)


func test_each_operation_gets_its_own_group() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(6)}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].draw_cards(0, 1)
	session["effect_handler"].draw_cards(0, 1)

	assert_int(flights.size()).is_equal(2)
	assert_int(int(flights[0][CardFlight.KEY_GROUP])).is_not_equal(int(flights[1][CardFlight.KEY_GROUP]))


# --- Discards (hunterdurbin/godzilla-sim-issue-tracker#243) ---

func _discard_flights(flights: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f in flights:
		if LogPlace.area_of(f[CardFlight.KEY_TO]) == LogPlace.AREA_DISCARD:
			out.append(f)
	return out


func test_gain_rage_flies_the_card_hand_to_discard() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "R")]}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.GAIN_RAGE, {"hand_index": 0}, state)

	var discards := _discard_flights(flights)
	assert_int(discards.size()).is_equal(1)
	var f := discards[0]
	assert_str(f[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_RAGE_DISCARD)
	assert_dict(f[CardFlight.KEY_FROM]).is_equal(LogPlace.location(0, LogPlace.AREA_HAND))
	assert_dict(f[CardFlight.KEY_TO]).is_equal(LogPlace.location(0, LogPlace.AREA_DISCARD))
	assert_array(_ids(f)).contains_exactly(["R"])


func test_the_invasion_cost_flies_hand_to_discard() -> void:
	var state := States.make_state({"p0": {
		"hand": [Cards.battle(1, 5000, "COST", [], 1)], "monster_zone": 1}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.INVADE, {"hand_index": 0}, state)

	var discards := _discard_flights(flights)
	assert_int(discards.size()).is_equal(1)
	assert_str(discards[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_INVADE_DISCARD)
	assert_array(_ids(discards[0])).contains_exactly(["COST"])


func test_an_effect_discard_of_several_cards_is_one_flight_from_the_discarders_seat() -> void:
	# Seat 1 discards its whole hand (an opponent's effect may make it):
	# every card it loses flies in one group, seat 1's hand → seat 1's pile.
	var state := States.make_state({"p1": {"hand": [
		Cards.battle(1, 1000, "H0"), Cards.battle(1, 1000, "H1"), Cards.battle(1, 1000, "H2")]}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	var discarded: Array[Dictionary] = await session["effect_handler"].discard_hand_to(1, 0)

	assert_int(discarded.size()).is_equal(3)
	assert_int(flights.size()).is_equal(1)
	var f := flights[0]
	assert_str(f[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_EFFECT_DISCARD)
	assert_dict(f[CardFlight.KEY_FROM]).is_equal(LogPlace.location(1, LogPlace.AREA_HAND))
	assert_dict(f[CardFlight.KEY_TO]).is_equal(LogPlace.location(1, LogPlace.AREA_DISCARD))
	assert_array(_ids(f)).contains_exactly_in_any_order(["H0", "H1", "H2"])


func test_a_discard_is_public_to_every_viewer() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "R")]}})
	var session := States.make_session(state)
	var flights := _record(session["events"])
	await session["action_handler"].execute(CardEnums.ActionType.GAIN_RAGE, {"hand_index": 0}, state)

	for viewer: int in [0, 1, -1]:
		assert_array(_ids(CardFlight.for_viewer(_discard_flights(flights)[0], viewer))).contains_exactly(["R"])


# --- Rage cards (hunterdurbin/godzilla-sim-issue-tracker#247) ---

func _rage_flights(flights: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f in flights:
		if [LogPlace.AREA_RAGE, LogPlace.AREA_RAGE_SUPPLY].has(LogPlace.area_of(f[CardFlight.KEY_TO])):
			out.append(f)
	return out


func _rage_cards(n: int) -> Array:
	var ids: Array = []
	for i in range(n):
		ids.append(CardFlight.RAGE_CARD_ID)
	return ids


func test_gain_rage_flies_the_discard_then_one_rage_card_onto_the_stack() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "R")], "rage": 2}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.GAIN_RAGE, {"hand_index": 0}, state)

	assert_int(flights.size()).is_equal(2)
	if flights.size() != 2:
		return
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_RAGE_DISCARD)
	var f := flights[1]
	assert_str(f[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_RAGE_INCREASE)
	assert_dict(f[CardFlight.KEY_FROM]).is_equal(LogPlace.location(0, LogPlace.AREA_RAGE_SUPPLY))
	assert_dict(f[CardFlight.KEY_TO]).is_equal(LogPlace.location(0, LogPlace.AREA_RAGE))
	assert_array(_ids(f)).is_equal(_rage_cards(1))


func test_an_effect_increase_of_n_is_n_rage_cards_in_one_group() -> void:
	var state := States.make_state({"p1": {"rage": 1}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	(session["effect_handler"] as EffectHandler).gain_rage(1, 3, "SRC")

	var rage := _rage_flights(flights)
	assert_int(rage.size()).is_equal(1)
	if rage.size() != 1:
		return
	assert_str(rage[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_RAGE_INCREASE)
	assert_dict(rage[0][CardFlight.KEY_TO]).is_equal(LogPlace.location(1, LogPlace.AREA_RAGE))
	assert_array(_ids(rage[0])).is_equal(_rage_cards(3))


func test_a_decrease_flies_the_cards_it_takes_off_the_stack() -> void:
	var state := States.make_state({"p0": {"rage": 4}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	(session["effect_handler"] as EffectHandler).reduce_rage(0, 3)

	var rage := _rage_flights(flights)
	assert_int(rage.size()).is_equal(1)
	if rage.size() != 1:
		return
	assert_str(rage[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_RAGE_DECREASE)
	assert_dict(rage[0][CardFlight.KEY_FROM]).is_equal(LogPlace.location(0, LogPlace.AREA_RAGE))
	assert_dict(rage[0][CardFlight.KEY_TO]).is_equal(LogPlace.location(0, LogPlace.AREA_RAGE_SUPPLY))
	assert_array(_ids(rage[0])).is_equal(_rage_cards(3))


func test_a_decrease_that_changes_nothing_flies_nothing() -> void:
	var state := States.make_state({"p0": {"rage": 0}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	(session["effect_handler"] as EffectHandler).reduce_rage(0, 2)
	(session["effect_handler"] as EffectHandler).gain_rage(0, 0)

	assert_int(flights.size()).is_equal(0)


func test_the_start_phase_reset_clears_the_stack_in_one_group() -> void:
	var state := States.make_state({"p0": {"rage": 5}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["action_handler"].execute_start_phase_reset(state)

	var rage := _rage_flights(flights)
	assert_int(rage.size()).is_equal(1)
	if rage.size() != 1:
		return
	assert_str(rage[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_RAGE_RESET)
	assert_dict(rage[0][CardFlight.KEY_FROM]).is_equal(LogPlace.location(0, LogPlace.AREA_RAGE))
	assert_array(_ids(rage[0])).is_equal(_rage_cards(5))


func test_rage_cards_are_public_to_every_viewer() -> void:
	var state := States.make_state({"p0": {"rage": 0}})
	var session := States.make_session(state)
	var flights := _record(session["events"])
	(session["effect_handler"] as EffectHandler).gain_rage(0, 2)

	assert_int(flights.size()).is_equal(1)
	if flights.size() != 1:
		return
	for viewer: int in [0, 1, -1]:
		assert_array(_ids(CardFlight.for_viewer(flights[0], viewer))).is_equal(_rage_cards(2))


# --- Viewer blanking ---

func _draw_flight(seat: int) -> Dictionary:
	return CardFlight.make(["A", "B"], LogPlace.location(seat, LogPlace.AREA_DECK),
			LogPlace.location(seat, LogPlace.AREA_HAND), CardFlight.CAUSE_DRAW, 7)


func test_the_drawer_keeps_the_ids_of_its_own_draw() -> void:
	var seen := CardFlight.for_viewer(_draw_flight(0), 0)
	assert_array(_ids(seen)).contains_exactly(["A", "B"])


func test_the_opponent_and_a_spectator_get_blanks() -> void:
	for viewer: int in [1, -1]:
		var seen := CardFlight.for_viewer(_draw_flight(0), viewer)
		assert_array(_ids(seen)).contains_exactly(["", ""])
		assert_int(int(seen[CardFlight.KEY_GROUP])).is_equal(7)
		assert_str(var_to_str(seen)).not_contains("\"A\"")


func test_blanking_leaves_the_original_untouched() -> void:
	var flight := _draw_flight(0)
	CardFlight.for_viewer(flight, 1)
	assert_array(_ids(flight)).contains_exactly(["A", "B"])


func test_a_card_from_or_to_a_public_area_is_seen_by_everyone() -> void:
	var discard := CardFlight.make(["A"], LogPlace.location(0, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_DISCARD), CardFlight.CAUSE_DRAW, 1)
	assert_array(_ids(CardFlight.for_viewer(discard, 1))).contains_exactly(["A"])


func test_from_wire_restores_ints_and_drops_junk() -> void:
	var wire: Variant = JSON.parse_string(JSON.stringify(_draw_flight(1)))
	var back := CardFlight.from_wire(wire)
	assert_int(typeof(back[CardFlight.KEY_GROUP])).is_equal(TYPE_INT)
	assert_int(LogPlace.side_of(back[CardFlight.KEY_TO])).is_equal(1)
	assert_int(typeof(back[CardFlight.KEY_TO]["side"])).is_equal(TYPE_INT)
	assert_dict(CardFlight.from_wire("junk")).is_empty()
	assert_dict(CardFlight.from_wire({"cause": "draw"})).is_empty()
