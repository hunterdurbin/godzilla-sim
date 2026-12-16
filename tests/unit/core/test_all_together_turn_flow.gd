extends GdUnitTestSuite

## All Together turn flow (hunterdurbin/godzilla-sim-issue-tracker#219): the
## rules the β sheet settles outright, at 3 and 4 seats, beside their
## Head-to-head originals —
##   start-phase draw = the highest rank among the opponents' monsters
##     (AT-5.3.1; changes 7.2.2);
##   battle-card rank limit = the zone of the most advanced opponent's monster
##     (AT-5.3.2.1; changes 8.2.1), the strategy limit unchanged (8.3.1);
##   end-phase refill to 5, or to the monster's zone in zones 6–8
##     (AT-5.3.3; changes 7.5.4);
##   invasion victory checks the previous player's zone 8 only (AT-3.1.2,
##     AT-5.3.2.2; changes 5.13.1.1;
##     hunterdurbin/godzilla-sim-issue-tracker#211 row 10);
##   "the opponent" blockers apply from every opponent
##     (hunterdurbin/godzilla-sim-issue-tracker#211 row 13).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const RealCards := preload("res://tests/fixtures/real_cards.gd")

const INVASION_LOCK := "test://at_invasion_lock"
const DRAW_LOCK := "test://at_end_phase_draw_lock"


## A battle card whose owner's opponents cannot invade (EBP02-068's hook,
## unconditional).
class InvasionLock extends CardEffect:
	func prevents_opponent_invasion(_ctx: EffectContext) -> bool:
		return true


## A battle card that blocks the opponents' end-phase draw (EBP04-030's hook).
class DrawLock extends CardEffect:
	func blocks_opponent_end_phase_draw(_ctx: EffectContext) -> bool:
		return true


func _deck(count: int, prefix: String = "D") -> Array:
	var deck: Array = []
	for i in range(count):
		deck.append(Cards.battle(1, 5000, "%s%d" % [prefix, i]))
	return deck


func _lock(script_path: String, id: String) -> Dictionary:
	var card := Cards.battle(1, 5000, id)
	card["effect_script"] = script_path
	return card


func _session(state: GameState) -> Dictionary:
	var session := States.make_session(state)
	var registry: EffectRegistry = session["effect_handler"].registry
	registry.register_for_test(INVASION_LOCK, InvasionLock.new())
	registry.register_for_test(DRAW_LOCK, DrawLock.new())
	return session


# --- Start phase: draw (AT-5.3.1; 7.2.2) ---

func test_start_draw_is_the_highest_opponent_rank_at_three_seats() -> void:
	var state := States.make_table(3, {
		"p0": {"main_deck": _deck(6)},
		"p1": {"current_monster": Cards.monster(2)},
		"p2": {"current_monster": Cards.monster(3)},
	})
	assert_int(RulesEngine.start_phase_draw_count(state, 0)).is_equal(3)
	_session(state)["action_handler"].execute_start_phase_draw(state)
	assert_int(state.players[0].hand.size()).is_equal(3)


func test_start_draw_counts_a_tied_highest_rank_once_at_four_seats() -> void:
	var state := States.make_table(4, {
		"current_player_id": 2,
		"p0": {"current_monster": Cards.monster(2)},
		"p1": {"current_monster": Cards.monster(1)},
		"p2": {"current_monster": Cards.monster(4), "main_deck": _deck(6)},
		"p3": {"current_monster": Cards.monster(2)},
	})
	# The current player's own rank IV does not count: only the opponents'.
	assert_int(RulesEngine.start_phase_draw_count(state, 2)).is_equal(2)
	_session(state)["action_handler"].execute_start_phase_draw(state)
	assert_int(state.players[2].hand.size()).is_equal(2)


func test_start_draw_at_head_to_head_is_the_opponent_rank() -> void:
	var state := States.make_state({"p1": {"current_monster": Cards.monster(3)}})
	assert_int(RulesEngine.start_phase_draw_count(state, 0)).is_equal(3)
	assert_int(RulesEngine.start_phase_draw_count(state, 1)).is_equal(1)


func test_turn_manager_start_phase_draws_without_a_single_opponent_error() -> void:
	var opts := {"turn_number": 0}
	for pid in range(4):
		opts["p%d" % pid] = {"main_deck": _deck(10, "P%d-" % pid)}
	opts["p3"]["current_monster"] = Cards.monster(3)
	var state := States.make_table(4, opts)
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: tm.start_game(0)).is_success()
	assert_int(state.players[0].hand.size()).is_equal(3)
	tm.teardown()


# --- Main phase: battle-card rank limit (AT-5.3.2.1; 8.2.1) ---

func _rank_hand() -> Array:
	return [Cards.battle(3, 5000, "R3"), Cards.battle(4, 5000, "R4"), Cards.battle(5, 5000, "R5")]


func test_rank_limit_is_the_most_advanced_opponent_zone_at_three_seats() -> void:
	var state := States.make_table(3, {
		"p0": {"hand": _rank_hand()},
		"p1": {"monster_zone": 2},
		"p2": {"monster_zone": 4},
	})
	var rules := States.make_rules(state)
	assert_int(RulesEngine.battle_rank_limit(state, 0)).is_equal(4)
	# Whichever opponent a caller names, every opponent's zone decides.
	for opponent: PlayerState in state.get_opponents(0):
		assert_array(rules.get_playable_battle_cards(state.players[0], opponent)).contains_exactly([0, 1])
		assert_bool(rules.can_play_battle_card_at_zone(state.players[0].hand[1], 3,
				state.players[0], opponent)).is_true()
		assert_bool(rules.can_play_battle_card_at_zone(state.players[0].hand[2], 3,
				state.players[0], opponent)).is_false()


func test_rank_limit_with_tied_most_advanced_opponents_at_four_seats() -> void:
	var state := States.make_table(4, {
		"current_player_id": 1,
		"p0": {"monster_zone": 3},
		"p1": {"hand": _rank_hand(), "monster_zone": 6},
		"p2": {"monster_zone": 3},
		"p3": {"monster_zone": 1},
	})
	var rules := States.make_rules(state)
	assert_int(RulesEngine.battle_rank_limit(state, 1)).is_equal(3)
	assert_bool(rules.get_valid_actions(state).has(CardEnums.ActionType.PLAY_BATTLE)).is_true()
	assert_bool(rules.validate_action(state, CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 0})).is_true()
	assert_bool(rules.validate_action(state, CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 1, "zone_index": 0})).is_false()


func test_get_valid_actions_is_silent_at_all_together() -> void:
	var state := States.make_table(4, {"p0": {"hand": _rank_hand()}})
	var rules := States.make_rules(state)
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: rules.get_valid_actions(state)).is_success()
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: rules.validate_action(state, CardEnums.ActionType.PASS, {})) \
			.is_success()


func test_strategy_rank_limit_stays_the_own_zone_at_all_together() -> void:
	var state := States.make_table(3, {
		"p0": {"hand": [Cards.strategy(2, "S2"), Cards.strategy(3, "S3")], "monster_zone": 2},
		"p1": {"monster_zone": 7},
		"p2": {"monster_zone": 7},
	})
	var rules := States.make_rules(state)
	assert_array(rules.get_playable_strategy_cards(state.players[0])).contains_exactly([0])


# --- End phase: refill (AT-5.3.3; 7.5.4) ---

func test_end_phase_hand_size_by_monster_zone_at_all_together() -> void:
	var state := States.make_table(3)
	var expected := {1: 5, 5: 5, 6: 6, 7: 7, 8: 8}
	for zone: int in expected:
		state.players[1].monster_zone = zone
		assert_int(RulesEngine.end_phase_hand_size(state, 1)).is_equal(expected[zone])


func test_end_phase_hand_size_is_five_at_head_to_head() -> void:
	var state := States.make_state({"p0": {"monster_zone": 7}})
	assert_int(RulesEngine.end_phase_hand_size(state, 0)).is_equal(5)


func test_end_phase_refills_to_the_monster_zone_in_zones_6_to_8() -> void:
	var state := States.make_table(4, {"p0": {"monster_zone": 7, "hand": [Cards.battle(1)], "main_deck": _deck(10)}})
	_session(state)["action_handler"].execute_end_phase_draw(state)
	assert_int(state.players[0].hand.size()).is_equal(7)


func test_end_phase_refills_to_five_in_zones_1_to_5() -> void:
	var state := States.make_table(3, {"p0": {"monster_zone": 5, "hand": [Cards.battle(1)], "main_deck": _deck(10)}})
	_session(state)["action_handler"].execute_end_phase_draw(state)
	assert_int(state.players[0].hand.size()).is_equal(5)


func test_end_phase_refill_draws_nothing_at_the_zone_count() -> void:
	var state := States.make_table(3, {"p0": {"monster_zone": 6, "hand": _deck(6, "H"), "main_deck": _deck(4)}})
	_session(state)["action_handler"].execute_end_phase_draw(state)
	assert_int(state.players[0].hand.size()).is_equal(6)
	assert_int(state.players[0].main_deck.size()).is_equal(4)


func test_end_phase_refill_is_blocked_by_any_opponent() -> void:
	# The lock sits with p1, not the previous player p2.
	var state := States.make_table(3, {
		"p0": {"hand": [Cards.battle(1)], "main_deck": _deck(10)},
		"p1": {"zone_cards": {3: _lock(DRAW_LOCK, "DRAW-LOCK")}},
	})
	_session(state)["action_handler"].execute_end_phase_draw(state)
	assert_int(state.players[0].hand.size()).is_equal(1)


# --- Invasion (AT-3.1.2, AT-5.3.2.2; 5.13.1.1) ---

func _invader_table(seats: int, defender: int) -> GameState:
	var opts := {"p0": {"hand": [Cards.battle(1, 5000, "COST", [], 1)], "monster_zone": 8}}
	if defender >= 0:
		opts["p%d" % defender] = {"zone_cards": {7: Cards.battle(1, 5000, "DEF")}}
	return States.make_table(seats, opts)


func _invade(state: GameState) -> Array:
	var session := _session(state)
	var game_overs: Array = []
	state.game_over.connect(func(winner_id: int, _reason: String) -> void: game_overs.append(winner_id))
	await session["action_handler"].execute(CardEnums.ActionType.INVADE, {"hand_index": 0}, state)
	return game_overs


func test_invasion_wins_past_a_non_previous_player_battle_card_at_four_seats() -> void:
	# p0's previous player is p3; a battle card in p1's or p2's zone 8 does not block.
	for defender in [1, 2]:
		var state := _invader_table(4, defender)
		var game_overs := await _invade(state)
		assert_int(state.players[0].monster_zone).is_equal(9)
		assert_array(game_overs).contains_exactly([0])


func test_invasion_stops_at_the_previous_player_battle_card_at_four_seats() -> void:
	var state := _invader_table(4, 3)
	var game_overs := await _invade(state)
	assert_int(state.players[0].monster_zone).is_equal(8)
	assert_array(game_overs).is_empty()


func test_invasion_at_three_seats_checks_the_previous_player() -> void:
	var open := _invader_table(3, 1)
	assert_array(await _invade(open)).contains_exactly([0])
	var held := _invader_table(3, 2)
	assert_array(await _invade(held)).is_empty()
	assert_int(held.players[0].monster_zone).is_equal(8)


func test_invasion_victory_flies_into_the_previous_players_zone_8_without_an_error() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#219: the flight past zone 8
	# lands in the previous player's zone 8 (p3 at four seats), with no
	# get_opponent push_error.
	var state := States.make_table(4, {"p0": {"monster_zone": 8}})
	var session := States.make_session(state)
	var flights: Array[Dictionary] = []
	(session["events"] as GameEvents).card_flight.connect(func(f: Dictionary) -> void: flights.append(f))
	var mover: MonsterMover = session["effect_handler"].monster_mover
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: mover.advance(0, 1, true)).is_success()
	assert_int(state.players[0].monster_zone).is_equal(9)
	assert_int(flights.size()).is_equal(1)
	if flights.size() == 1:
		assert_dict(flights[0][CardFlight.KEY_TO]).is_equal(LogPlace.location(3, LogPlace.AREA_ZONE, 7))


func test_an_invasion_into_zones_6_to_8_destroys_every_seats_base_strategies() -> void:
	# <Base>: "When any monster card invades into zones 6–8, <Destroy> this
	# card" (12.9.2) — every seat's at an All Together table
	# (hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	# EBP03-070 Mechagodzilla Hangar: a <Base> strategy.
	var opts := {}
	for pid in range(4):
		opts["p%d" % pid] = {"strategy_zones": [RealCards.instance("EBP03-070", pid),
			Cards.strategy(1, "PLAIN%d" % pid)]}
	var state := States.make_table(4, opts)
	var destruction: DestructionEngine = States.make_session(state)["effect_handler"].destruction
	await destruction.destroy_base_strategies_on_invasion(6)
	for player in state.players:
		assert_dict(player.strategy_zones[0]).is_empty()
		assert_str(str(player.strategy_zones[1].get("id"))).is_equal("PLAIN%d" % player.player_id)


func test_check_win_condition_reads_the_previous_player_zone_8() -> void:
	for seats in [3, 4]:
		var state := States.make_table(seats, {"current_player_id": 1})
		var rules := States.make_rules(state)
		state.players[1].monster_zone = 9
		# A battle card with p1's next player (not the previous player p0) does not block.
		state.players[2].push_zone_card(7, Cards.battle(1))
		assert_int(rules.check_win_condition(state)).is_equal(1)
		state.players[0].push_zone_card(7, Cards.battle(1))
		assert_int(rules.check_win_condition(state)).is_equal(-1)


func test_invasion_blocker_applies_from_every_opponent() -> void:
	# The lock sits with p1, not p0's previous player p3.
	var state := States.make_table(4, {
		"p0": {"hand": [Cards.battle(1, 5000, "COST", [], 1)], "monster_zone": 3},
		"p1": {"zone_cards": {2: _lock(INVASION_LOCK, "INV-LOCK")}},
	})
	var rules: RulesEngine = _session(state)["rules"]
	assert_bool(rules.get_valid_actions(state).has(CardEnums.ActionType.INVADE)).is_false()
	for opponent: PlayerState in state.get_opponents(0):
		assert_array(rules.get_discardable_cards_for_invade(state.players[0], opponent)).is_empty()
	var blocker := rules.invasion_blocker(state.players[0])
	assert_int(int(blocker.get("owner", -1))).is_equal(1)
	assert_str(str(blocker["card"].get("id"))).is_equal("INV-LOCK")


func test_no_invasion_blocker_without_a_lock() -> void:
	var state := States.make_table(3, {"p0": {"hand": [Cards.battle(1, 5000, "COST", [], 1)]}})
	var rules: RulesEngine = _session(state)["rules"]
	assert_bool(rules.get_valid_actions(state).has(CardEnums.ActionType.INVADE)).is_true()
	assert_bool(rules.invasion_blocker(state.players[0]).is_empty()).is_true()
