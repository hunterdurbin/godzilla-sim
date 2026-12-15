extends GdUnitTestSuite

## Field move card flights (hunterdurbin/godzilla-sim-issue-tracker#246;
## ADR 0012): the engine's field primitives emit one flight per Move,
## monster step and stack placed under a strategy card. A stack travels
## together (one flight of every card, top first); a multi-zone advance is
## one flight, and one group, per zone (5.13.1.2.2).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


func _record(events: GameEvents) -> Array[Dictionary]:
	var flights: Array[Dictionary] = []
	events.card_flight.connect(func(f: Dictionary) -> void: flights.append(f))
	return flights


func _ids(flight: Dictionary) -> Array:
	return flight[CardFlight.KEY_CARD_IDS]


func _zone(side: int, i: int) -> Dictionary:
	return LogPlace.location(side, LogPlace.AREA_ZONE, i)


func _monster(side: int, zone_number: int) -> Dictionary:
	return LogPlace.location(side, LogPlace.AREA_MONSTER, zone_number - 1)


func _stacked_state() -> GameState:
	var state := States.make_state({"p0": {"zone_cards": {1: Cards.battle(1, 1000, "TOP")}}})
	state.players[0].add_card_under_zone(1, Cards.battle(1, 1000, "UNDER"))
	return state


# --- Move ---

func test_a_moved_stack_flies_together_zone_to_zone() -> void:
	var state := _stacked_state()
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].move_zone_stack(state.players[0], 1, 4)

	assert_int(flights.size()).is_equal(1)
	var f := flights[0]
	assert_str(f[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_MOVE)
	assert_dict(f[CardFlight.KEY_FROM]).is_equal(_zone(0, 1))
	assert_dict(f[CardFlight.KEY_TO]).is_equal(_zone(0, 4))
	assert_array(_ids(f)).contains_exactly(["TOP", "UNDER"])


func test_a_card_moved_under_another_flies_alone() -> void:
	var state := _stacked_state()
	state.players[0].push_zone_card(5, Cards.battle(1, 1000, "HOST"))
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].move_zone_card_under_zone(state.players[0], 1, 5)

	var moves := flights.filter(func(f: Dictionary) -> bool:
		return f[CardFlight.KEY_CAUSE] == CardFlight.CAUSE_MOVE)
	assert_int(moves.size()).is_equal(1)
	assert_dict(moves[0][CardFlight.KEY_TO]).is_equal(_zone(0, 5))
	assert_array(_ids(moves[0])).contains_exactly(["TOP"])


func test_the_cards_under_a_card_moved_under_another_fly_to_the_discard_pile_with_it() -> void:
	var state := _stacked_state()
	state.players[0].push_zone_card(5, Cards.battle(1, 1000, "HOST"))
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].move_zone_card_under_zone(state.players[0], 1, 5)

	assert_int(flights.size()).is_equal(2)
	if flights.size() != 2:
		return
	var discard := flights[0] if flights[0][CardFlight.KEY_CAUSE] == CardFlight.CAUSE_EFFECT_DISCARD else flights[1]
	assert_str(discard[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_EFFECT_DISCARD)
	assert_dict(discard[CardFlight.KEY_FROM]).is_equal(_zone(0, 1))
	assert_dict(discard[CardFlight.KEY_TO]).is_equal(LogPlace.location(0, LogPlace.AREA_DISCARD))
	assert_array(_ids(discard)).contains_exactly(["UNDER"])
	assert_int(flights[0][CardFlight.KEY_GROUP]).is_equal(flights[1][CardFlight.KEY_GROUP])


func test_a_swap_is_two_flights_of_one_group() -> void:
	var state := States.make_state({"p0": {"zone_cards": {
			2: Cards.battle(1, 1000, "A"), 3: Cards.battle(1, 1000, "B")}}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].swap_zones(state.players[0], 2, 3)

	assert_int(flights.size()).is_equal(2)
	assert_int(flights[0][CardFlight.KEY_GROUP]).is_equal(flights[1][CardFlight.KEY_GROUP])
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_zone(0, 3))
	assert_dict(flights[1][CardFlight.KEY_TO]).is_equal(_zone(0, 2))


func test_a_strategy_card_put_under_a_zone_flies_from_its_strategy_zone() -> void:
	var state := States.make_state({"p0": {
			"zone_cards": {4: Cards.battle(1, 1000, "HOST")},
			"strategy_zones": [{}, Cards.strategy(1, "S")]}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].move_strategy_card_under_zone(state.players[0], 1, 4)

	assert_int(flights.size()).is_equal(1)
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_MOVE)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(LogPlace.location(0, LogPlace.AREA_STRATEGY, 1))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_zone(0, 4))


func test_a_blocked_move_emits_nothing() -> void:
	var state := _stacked_state()
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].move_zone_stack(state.players[0], 3, 4) # empty source

	assert_int(flights.size()).is_equal(0)


# --- Monster steps ---

func test_a_multi_zone_advance_is_one_flight_and_group_per_zone() -> void:
	var state := States.make_state({"p0": {"monster_zone": 3}})
	state.players[0].add_cards_under_monster([Cards.battle(1, 1000, "M-UNDER")])
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].advance_monster_to_zone(0, 6)

	assert_int(flights.size()).is_equal(3)
	var groups := {}
	for i in range(3):
		var f := flights[i]
		assert_str(f[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_ADVANCE)
		assert_dict(f[CardFlight.KEY_FROM]).is_equal(_monster(0, 3 + i))
		assert_dict(f[CardFlight.KEY_TO]).is_equal(_monster(0, 4 + i))
		assert_array(_ids(f)).contains_exactly(["T-MON", "M-UNDER"])
		groups[f[CardFlight.KEY_GROUP]] = true
	assert_int(groups.size()).is_equal(3)


func test_a_retreat_steps_back_zone_by_zone() -> void:
	var state := States.make_state({"p1": {"monster_zone": 5}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].retreat_monster_to_zone(1, 3)

	assert_int(flights.size()).is_equal(2)
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_RETREAT)
	assert_dict(flights[1][CardFlight.KEY_FROM]).is_equal(_monster(1, 4))
	assert_dict(flights[1][CardFlight.KEY_TO]).is_equal(_monster(1, 3))


func test_a_counter_retreat_is_one_jump() -> void:
	var state := States.make_state({"p0": {"monster_zone": 8}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].move_monster_as_countered(0)

	assert_int(flights.size()).is_equal(1)
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_RETREAT)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_monster(0, 8))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_monster(0, 3))


func test_a_victory_through_invasion_flies_into_the_opponents_zone_8() -> void:
	var state := States.make_state({"p1": {"monster_zone": 8}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	var victory: bool = session["effect_handler"].monster_mover.advance(1, 1, true)

	assert_bool(victory).is_true()
	assert_int(flights.size()).is_equal(1)
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_ADVANCE)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_monster(1, 8))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_zone(0, 7))


# --- Place under a strategy card ---

func test_stacks_placed_under_a_strategy_card_fly_as_one_group() -> void:
	var crystal := Cards.strategy(5, "CRYSTAL")
	var state := States.make_state({"p0": {
			"monster_zone": 1,
			"zone_cards": {2: Cards.battle(1, 1000, "X"), 5: Cards.battle(1, 1000, "Y")},
			"strategy_zones": [{}, crystal]}})
	state.players[0].add_card_under_zone(2, Cards.battle(1, 1000, "X-UNDER"))
	var session := States.make_session(state)
	var flights := _record(session["events"])

	session["effect_handler"].place_battle_cards_under_strategy(0, [2, 5] as Array[int], crystal)

	assert_int(flights.size()).is_equal(2)
	for f in flights:
		assert_str(f[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_PLACE_UNDER_STRATEGY)
		assert_dict(f[CardFlight.KEY_TO]).is_equal(LogPlace.location(0, LogPlace.AREA_STRATEGY, 1))
	assert_int(flights[0][CardFlight.KEY_GROUP]).is_equal(flights[1][CardFlight.KEY_GROUP])
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_zone(0, 2))
	assert_array(_ids(flights[0])).contains_exactly(["X", "X-UNDER"])
	assert_array(_ids(flights[1])).contains_exactly(["Y"])
