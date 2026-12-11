extends GdUnitTestSuite

## PlayActions: overload is performed when a card is placed
## (docs/adr/0001-overload-at-placement.md), not at the check timing.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


func test_overload_discards_and_counts_card_as_destroyed() -> void:
	# Rule 11.5.1: playing into an occupied zone destroys the existing card —
	# it goes to the discard AND counts as destroyed this turn (no revenge).
	var covered := Cards.battle(1, 5000, "COVERED")
	var state := States.make_state({"p0": {
		"hand": [Cards.battle(2, 5000, "INCOMING")],
		"zone_cards": {4: covered},
	}})
	var session := States.make_session(state)

	await session["action_handler"].execute(
		CardEnums.ActionType.PLAY_BATTLE, {"hand_index": 0, "zone_index": 4}, state)

	var p0 := state.players[0]
	assert_str(str(p0.get_zone_top_card(4).get("id"))).is_equal("INCOMING")
	assert_int(p0.discard_pile.size()).is_equal(1)
	assert_str(str(p0.discard_pile[0].get("id"))).is_equal("COVERED")
	assert_int(p0.cards_destroyed_this_turn.size()).is_equal(1)
	assert_str(str(p0.cards_destroyed_this_turn[0].get("id"))).is_equal("COVERED")


func test_strategy_card_goes_into_the_strategy_zone_the_player_chose() -> void:
	# Rule 10.5.2.1.3: playing a strategy card, the player indicates 1 of
	# their strategy zones (hunterdurbin/godzilla-sim-issue-tracker#189).
	var state := States.make_state({"p0": {"hand": [Cards.strategy(1, "STRAT")]}})
	var session := States.make_session(state)

	await session["action_handler"].execute(
		CardEnums.ActionType.PLAY_STRATEGY, {"hand_index": 0, "strategy_index": 1}, state)

	var p0 := state.players[0]
	assert_bool(p0.strategy_zones[0].is_empty()).is_true()
	assert_str(str(p0.strategy_zones[1].get("id"))).is_equal("STRAT")


func test_strategy_card_with_no_zone_named_goes_into_the_one_free_strategy_zone() -> void:
	# One free strategy zone leaves nothing to choose: the play names none.
	var state := States.make_state({"p0": {"hand": [Cards.strategy(1, "STRAT")],
			"strategy_zones": [Cards.strategy(1, "HELD")]}})
	var session := States.make_session(state)

	await session["action_handler"].execute(
		CardEnums.ActionType.PLAY_STRATEGY, {"hand_index": 0}, state)

	var p0 := state.players[0]
	assert_str(str(p0.strategy_zones[0].get("id"))).is_equal("HELD")
	assert_str(str(p0.strategy_zones[1].get("id"))).is_equal("STRAT")
