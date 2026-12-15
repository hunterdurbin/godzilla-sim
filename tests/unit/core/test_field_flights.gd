extends GdUnitTestSuite

## Field → discard card flights (hunterdurbin/godzilla-sim-issue-tracker#245;
## ADR 0012, hunterdurbin/godzilla-sim-issue-tracker#239 rows 2, 4, 10):
## Overload, Crush, effect destroys, the start-phase strategy clear and the
## end-phase Burst discard each fly from the field to where the card really
## went — a replacement's redirect included — and the cards under a
## destroyed card fly with it, one group.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const PATH_REPLACE := "test://field_flights_replace"
const PATH_INTERCEPT := "test://field_flights_intercept"
const PATH_UNDER_TO_HAND := "test://field_flights_under_to_hand"


## "<Destroy> replacement: to the deck bottom instead."
class ReplaceDestroy:
	extends CardEffect

	func on_would_be_destroyed(_ctx: EffectContext) -> bool:
		return true


## "A strategy card you would discard goes under this card instead"
## (EBP02-012's shape).
class InterceptStrategy:
	extends CardEffect

	func can_intercept_strategy_discard(_ctx: EffectContext) -> bool:
		return true


## "When this card would be <Destroy>, add all cards under this card to your
## hand" (EBP03-052's shape): the destroy goes on.
class UnderToHand:
	extends CardEffect

	func on_would_be_destroyed(ctx: EffectContext) -> bool:
		ctx.effect_handler.return_cards_under_top_to_hand(ctx.owner, 2)
		return false


func _record(events: GameEvents) -> Array[Dictionary]:
	var flights: Array[Dictionary] = []
	events.card_flight.connect(func(f: Dictionary) -> void: flights.append(f))
	return flights


func _ids(flight: Dictionary) -> Array:
	return flight[CardFlight.KEY_CARD_IDS]


func _zone(seat: int, i: int) -> Dictionary:
	return LogPlace.location(seat, LogPlace.AREA_ZONE, i)


func _discard(seat: int) -> Dictionary:
	return LogPlace.location(seat, LogPlace.AREA_DISCARD)


func _group(flight: Dictionary) -> int:
	return int(flight[CardFlight.KEY_GROUP])


# --- Effect destroys ---

func test_an_effect_destroy_flies_the_stack_from_its_zone_to_the_discard_pile_as_one_flight() -> void:
	var state := States.make_state({"p1": {"zone_cards": {2: Cards.battle(1, 5000, "UNDER")}}})
	state.players[1].push_zone_card(2, Cards.battle(1, 5000, "TOP"))
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await handler.check_timing.run_effect(0, {"id": "SRC"}, func() -> void:
		await handler.destroy_zones(state.players[1], [2] as Array[int]))

	assert_int(flights.size()).is_equal(1)
	var f := flights[0]
	assert_str(f[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_DESTROY)
	assert_dict(f[CardFlight.KEY_FROM]).is_equal(_zone(1, 2))
	assert_dict(f[CardFlight.KEY_TO]).is_equal(_discard(1))
	assert_array(_ids(f)).contains_exactly_in_any_order(["TOP", "UNDER"])
	assert_str(str(_ids(f)[0])).override_failure_message("the top card flies first").is_equal("TOP")


func test_a_replaced_destroy_flies_the_card_to_the_deck_and_the_cards_under_it_to_the_discard_together() -> void:
	var card := Cards.battle(1, 5000, "R")
	card["effect_script"] = PATH_REPLACE
	var state := States.make_state({"p1": {"zone_cards": {2: Cards.battle(1, 5000, "UNDER")}}})
	state.players[1].push_zone_card(2, card)
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	handler.registry.register_for_test(PATH_REPLACE, ReplaceDestroy.new(), ["on_would_be_destroyed"])
	var flights := _record(session["events"])

	await handler.check_timing.run_effect(0, {"id": "SRC"}, func() -> void:
		await handler.destroy_zones(state.players[1], [2] as Array[int]))

	assert_int(flights.size()).is_equal(2)
	if flights.size() != 2:
		return
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(LogPlace.location(1, LogPlace.AREA_DECK))
	assert_array(_ids(flights[0])).contains_exactly(["R"])
	assert_dict(flights[1][CardFlight.KEY_TO]).is_equal(_discard(1))
	assert_array(_ids(flights[1])).contains_exactly(["UNDER"])
	for f in flights:
		assert_str(f[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_DESTROY)
		assert_dict(f[CardFlight.KEY_FROM]).is_equal(_zone(1, 2))
	assert_int(_group(flights[0])).is_equal(_group(flights[1]))


func test_a_destroyed_token_flies_nowhere() -> void:
	var token := Cards.battle(1, 5000, "TOK")
	token["traits"] = [CardEnums.CardTrait.TOKEN]
	var state := States.make_state({"p1": {"zone_cards": {4: token}}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	assert_bool(PlayerState.is_token(token)).is_true()
	var flights := _record(session["events"])

	await handler.check_timing.run_effect(0, {"id": "SRC"}, func() -> void:
		await handler.destroy_zones(state.players[1], [4] as Array[int]))

	assert_int(flights.size()).is_equal(0)


func test_cards_a_replacement_sends_to_the_hand_fly_there_and_the_destroyed_card_to_the_discard() -> void:
	var card := Cards.battle(1, 5000, "M")
	card["effect_script"] = PATH_UNDER_TO_HAND
	var state := States.make_state({"p1": {"zone_cards": {2: Cards.battle(1, 5000, "UNDER")}}})
	state.players[1].push_zone_card(2, card)
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	handler.registry.register_for_test(PATH_UNDER_TO_HAND, UnderToHand.new(), ["on_would_be_destroyed"])
	var flights := _record(session["events"])

	await handler.check_timing.run_effect(0, {"id": "SRC"}, func() -> void:
		await handler.destroy_zones(state.players[1], [2] as Array[int]))

	assert_int(flights.size()).is_equal(2)
	if flights.size() != 2:
		return
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(LogPlace.location(1, LogPlace.AREA_HAND))
	assert_array(_ids(flights[0])).contains_exactly(["UNDER"])
	assert_dict(flights[1][CardFlight.KEY_TO]).is_equal(_discard(1))
	assert_array(_ids(flights[1])).contains_exactly(["M"])
	for f in flights:
		assert_dict(f[CardFlight.KEY_FROM]).is_equal(_zone(1, 2))
		assert_str(f[CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_DESTROY)


func test_an_effect_sending_the_cards_under_a_zone_card_away_flies_them_to_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"zone_cards": {1: Cards.battle(1, 5000, "UNDER")}}})
	state.players[0].push_zone_card(1, Cards.battle(1, 5000, "TOP"))
	var session := States.make_session(state)
	var flights := _record(session["events"])

	(session["effect_handler"] as EffectHandler).mover.send_cards_under_top_to_discard(state.players[0], 1)

	assert_int(flights.size()).is_equal(1)
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_EFFECT_DISCARD)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_zone(0, 1))
	assert_array(_ids(flights[0])).contains_exactly(["UNDER"])


# --- Crush and Overload ---

func test_a_crush_flies_the_battle_card_from_the_monsters_zone() -> void:
	var state := States.make_state({"allow_illegal": true,
			"p0": {"monster_zone": 3, "zone_cards": {2: Cards.battle(1, 5000, "CRUSHED")}}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	handler.check_timing.crush_now(0)

	assert_int(flights.size()).is_equal(1)
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_CRUSH)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(_zone(0, 2))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_discard(0))
	assert_array(_ids(flights[0])).contains_exactly(["CRUSHED"])


func test_a_counter_retreat_crushes_and_flies_the_card_in_the_retreat_zone() -> void:
	# The counter phase's crush (5.15.1.1, 11.3): zone 8 retreats to zone 3.
	var state := States.make_state({"p1": {"monster_zone": 8,
			"zone_cards": {2: Cards.battle(1, 5000, "BLOCKER")}}})
	var session := States.make_session(state)
	var flights := _record(session["events"])

	(session["effect_handler"] as EffectHandler).monster_mover.counter_retreat(1)

	var crushes := flights.filter(func(f: Dictionary) -> bool:
		return f[CardFlight.KEY_CAUSE] == CardFlight.CAUSE_CRUSH)
	assert_int(crushes.size()).is_equal(1)
	assert_dict(crushes[0][CardFlight.KEY_FROM]).is_equal(_zone(1, 2))
	assert_array(_ids(crushes[0])).contains_exactly(["BLOCKER"])


func test_an_overload_flies_the_old_stack_to_the_discard_pile() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "OLD")},
			"main_deck": [Cards.battle(1, 5000, "NEW")]}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	var new_card: Dictionary = state.players[0].main_deck.pop_front()
	handler.mover.play_battle_card_from_deck(0, new_card, 3)

	var overloads := flights.filter(func(f: Dictionary) -> bool:
		return f[CardFlight.KEY_CAUSE] == CardFlight.CAUSE_OVERLOAD)
	assert_int(overloads.size()).is_equal(1)
	assert_dict(overloads[0][CardFlight.KEY_FROM]).is_equal(_zone(0, 3))
	assert_dict(overloads[0][CardFlight.KEY_TO]).is_equal(_discard(0))
	assert_array(_ids(overloads[0])).contains_exactly(["OLD"])


# --- Strategy cards ---

func test_the_start_phase_strategy_clear_is_one_group() -> void:
	var state := States.make_state({"turn_number": 3,
			"p0": {"strategy_zones": [Cards.strategy(1, "S1"), Cards.strategy(1, "S2")]}})
	state.players[0].strategy_zone_turn_placed[0] = 1
	state.players[0].strategy_zone_turn_placed[1] = 1
	var session := States.make_session(state)
	var flights := _record(session["events"])

	await session["action_handler"].execute_start_phase_discard(state)

	assert_int(flights.size()).is_equal(2)
	if flights.size() != 2:
		return
	for k in range(2):
		assert_str(flights[k][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_STRATEGY_CLEAR)
		assert_dict(flights[k][CardFlight.KEY_FROM]).is_equal(
				LogPlace.location(0, LogPlace.AREA_STRATEGY, k))
		assert_dict(flights[k][CardFlight.KEY_TO]).is_equal(_discard(0))
	assert_array(_ids(flights[0])).contains_exactly(["S1"])
	assert_int(_group(flights[0])).is_equal(_group(flights[1]))


func test_an_effect_destroying_a_strategy_card_flies_it_as_a_destroy() -> void:
	var state := States.make_state({"p1": {"strategy_zones": [Cards.strategy(1, "S1")]}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var flights := _record(session["events"])

	await handler.check_timing.run_effect(0, {"id": "SRC"}, func() -> void:
		await handler.destroy_strategy_zone(state.players[1], 0))

	assert_int(flights.size()).is_equal(1)
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_DESTROY)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(LogPlace.location(1, LogPlace.AREA_STRATEGY, 0))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_discard(1))


func test_an_intercepted_strategy_card_flies_under_the_intercepting_zone_card() -> void:
	var interceptor := Cards.battle(1, 5000, "FROZEN")
	interceptor["effect_script"] = PATH_INTERCEPT
	var state := States.make_state({"turn_number": 3,
			"p0": {"strategy_zones": [Cards.strategy(1, "S1")], "zone_cards": {7: interceptor}}})
	state.players[0].strategy_zone_turn_placed[0] = 1
	var session := States.make_session(state)
	(session["effect_handler"] as EffectHandler).registry.register_for_test(
			PATH_INTERCEPT, InterceptStrategy.new(), ["can_intercept_strategy_discard"])
	var flights := _record(session["events"])

	await session["action_handler"].execute_start_phase_discard(state)

	assert_int(flights.size()).is_equal(1)
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_zone(0, 7))
	assert_array(_ids(flights[0])).contains_exactly(["S1"])


# --- Burst ---

func test_the_end_phase_burst_discard_flies_from_the_monster_to_the_discard_pile() -> void:
	var under := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "UNDER")
	var burst := Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "BURST")
	var state := States.make_state({"p0": {"current_monster": burst}})
	var session := States.make_session(state)
	var player := state.players[0]
	player.push_under_monster(under)
	player.burst_monster = burst
	player.pre_burst_monster = under
	var flights := _record(session["events"])

	await session["action_handler"].execute_end_phase_burst_discard(state)

	assert_int(flights.size()).is_equal(1)
	assert_str(flights[0][CardFlight.KEY_CAUSE]).is_equal(CardFlight.CAUSE_BURST_DISCARD)
	assert_dict(flights[0][CardFlight.KEY_FROM]).is_equal(LogPlace.location(0, LogPlace.AREA_MONSTER))
	assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(_discard(0))
	assert_array(_ids(flights[0])).contains_exactly(["BURST"])


func test_a_field_flight_is_public_to_every_viewer() -> void:
	var f := CardFlight.make(["X"], _zone(0, 1), LogPlace.location(0, LogPlace.AREA_DECK),
			CardFlight.CAUSE_DESTROY, 1)
	for viewer: int in [0, 1, -1]:
		assert_array(_ids(CardFlight.for_viewer(f, viewer))).contains_exactly(["X"])
