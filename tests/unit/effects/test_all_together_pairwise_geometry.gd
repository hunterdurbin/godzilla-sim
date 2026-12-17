extends GdUnitTestSuite

## Pairwise zone geometry at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#224;
## hunterdurbin/godzilla-sim-issue-tracker#211 row 9): you and any one
## opponent X use the two-player layout — zone 8 is adjacent to X's zone 8
## (4.4.5.2), columns face across (4.4.5.4) — and an effect reads it with the
## opponent it resolves against. Head-to-head geometry is
## test_zone_adjacency.gd's and test_shared_card_helpers.gd's.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")


func _ids(players: Array[PlayerState]) -> Array[int]:
	var ids: Array[int] = []
	for player in players:
		ids.append(player.player_id)
	return ids


func _green(card: Dictionary) -> Dictionary:
	card["colors"] = [CardEnums.CardColor.GREEN]
	return card


# --- CardEffect.get_adjacent_zone_refs ---

func test_zone_8_reaches_every_listed_opponents_zone_8_at_4_seats() -> void:
	var state := States.make_table(4)
	for pid in range(4):
		var opponents := _ids(state.get_opponents(pid))
		var expected: Array[Vector2i] = [Vector2i(pid, 2), Vector2i(pid, 6)]
		for opponent_id in opponents:
			expected.append(Vector2i(opponent_id, 7))
		assert_array(CardEffect.get_adjacent_zone_refs(pid, 7, opponents)) \
			.contains_exactly_in_any_order(expected)


func test_zone_8_reaches_only_the_opponent_it_resolves_against() -> void:
	for seats: int in [3, 4]:
		for opponent_id in range(1, seats):
			assert_array(CardEffect.get_adjacent_zone_refs(0, 7, [opponent_id] as Array[int])) \
				.contains_exactly_in_any_order([Vector2i(0, 2), Vector2i(0, 6), Vector2i(opponent_id, 7)])


func test_only_zone_8_crosses_and_never_to_its_own_player() -> void:
	var all_seats: Array[int] = [0, 1, 2, 3]
	for zone_idx in range(7):
		for ref in CardEffect.get_adjacent_zone_refs(0, zone_idx, all_seats):
			assert_int(ref.x).is_equal(0)
	assert_array(CardEffect.get_adjacent_zone_refs(0, 7, [0] as Array[int])) \
		.contains_exactly_in_any_order([Vector2i(0, 2), Vector2i(0, 6)])


# --- DestructionEngine.zone_and_adjacent_refs / destroy_zone_and_adjacent ---

func test_destroy_around_a_zone_8_reaches_only_the_controllers_zone_8() -> void:
	for seats: int in [3, 4]:
		for target in range(1, seats):
			assert_array(DestructionEngine.zone_and_adjacent_refs(0, target, 7, CardEnums.Whose.ANY)) \
				.contains_exactly_in_any_order([Vector2i(target, 7), Vector2i(target, 2),
						Vector2i(target, 6), Vector2i(0, 7)])


func test_destroy_zone_and_adjacent_leaves_a_third_players_zone_8_alone() -> void:
	var opts := {}
	for pid in range(4):
		opts["p%d" % pid] = {"zone_cards": {7: Cards.battle(1, 3000, "P%d-8" % pid)}}
	opts["p2"]["zone_cards"][2] = Cards.battle(1, 3000, "P2-3")
	var state := States.make_table(4, opts)
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [7]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]
	await handler.check_timing.run_effect(0, Cards.strategy(3, "SRC"), func() -> void:
		await handler.destroy_zone_and_adjacent(0, state.players[2], [7] as Array[int], "pick",
				CardEnums.Whose.ANY))
	await handler.check_timing.resolve()
	handler.teardown()

	assert_bool(state.players[2].zone_has_cards(7)).is_false()
	assert_bool(state.players[2].zone_has_cards(2)).is_false()
	assert_bool(state.players[0].zone_has_cards(7)).is_false()
	assert_bool(state.players[1].zone_has_cards(7)).is_true()
	assert_bool(state.players[3].zone_has_cards(7)).is_true()


# --- EBP05-041 MOTHER: "all green battle cards in zones adjacent" ---

func _mother_state(current_player_id: int) -> GameState:
	var opts := {"current_player_id": current_player_id,
		"p0": {"monster_zone": 4, "zone_cards": {7: Real.instance("EBP05-041")}}}
	for pid in range(1, 4):
		opts["p%d" % pid] = {"zone_cards": {7: _green(Cards.battle(1, 3000, "P%d-8" % pid)),
				2: _green(Cards.battle(1, 3000, "P%d-3" % pid))}}
	return States.make_table(4, opts)


func test_mother_in_zone_8_boosts_every_opponents_green_zone_8() -> void:
	# A continuous effect applies to every opponent (row 13), each across the
	# zone 8 pair it shares with MOTHER's owner (row 9) — on any turn.
	for turn_pid: int in [0, 2]:
		var state := _mother_state(turn_pid)
		var handler: EffectHandler = States.make_session(state)["effect_handler"]
		for pid in range(1, 4):
			assert_array(handler.queries.get_zone_cp_modifiers(pid)) \
				.override_failure_message("turn p%d: p%d zone 8 only" % [turn_pid, pid]) \
				.is_equal([0, 0, 0, 0, 0, 0, 0, 3000])
		handler.teardown()


# --- EBP02-073 Bloody Chainsaw: the resolved opponent's column only ---

func test_bloody_chainsaw_destroys_only_in_the_resolved_opponents_column() -> void:
	var opts := {"p0": {"zone_cards": {3: Real.instance("EBP02-073")}}}
	for pid in range(1, 4):
		opts["p%d" % pid] = {"zone_cards": {2: Cards.battle(6, 5000, "P%d-R6" % pid),
				7: Cards.battle(5, 5000, "P%d-R5" % pid)}}
	var state := States.make_table(4, opts)
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_opponent": [2]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]
	var played := Cards.battle(3, 4000, "PLAYED")
	state.players[0].push_zone_card(2, played)  # zone 3: the opponent's zones 3 and 8

	handler.dispatcher.trigger_battle_card_played(0, played, 2)
	await handler.check_timing.resolve()
	handler.teardown()

	var asks := input.calls_of("choose_opponent")
	assert_int(asks.size()).is_equal(1)
	if asks.size() == 1:
		assert_array(asks[0]["candidates"]).contains_exactly([1, 2, 3])
	assert_array(state.players[2].get_battle_card_zone_indices()).is_empty()
	for pid: int in [1, 3]:
		assert_array(state.players[pid].get_battle_card_zone_indices()) \
			.override_failure_message("p%d keeps its column" % pid) \
			.contains_exactly_in_any_order([2, 7])


# --- 4.4.5.4 columns: a watcher reads the column shared with the opponent the event names ---

func _hand(prefix: String) -> Array:
	var hand: Array = []
	for i in range(4):
		hand.append(Cards.battle(2, 3000, "%s-H%d" % [prefix, i]))
	return hand


func test_column_watcher_reads_the_column_shared_with_the_destroyed_cards_owner(
		destroyed_zone_idx: int, expect_discard: bool, test_parameters := [
			[5, true],   # seat 2's zone 6 faces p0's zone 1
			[3, false],  # seat 2's zone 4 does not
		]) -> void:
	# EBP04-002 Godzilla(2004) in zone 1: "Whenever an opponent's battle card
	# in the same column as this card is destroyed ... your opponent
	# discards until they have 2 cards". The column and the opponent are
	# the destroyed card's owner's (ledger ruling, row 9).
	var opts := {"p0": {"current_monster": Real.instance("EBP04-002"), "monster_zone": 1,
			"strategy_zones": [Cards.strategy(1, "R1-STRAT")]}}
	for pid in range(1, 4):
		opts["p%d" % pid] = {"hand": _hand("P%d" % pid)}
	opts["p2"]["zone_cards"] = {destroyed_zone_idx: Cards.battle(1, 3000, "P2-TARGET")}
	var state := States.make_table(4, opts)
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	await handler.check_timing.run_effect(1, Cards.strategy(3, "SRC"), func() -> void:
		await handler.destroy_zones(state.players[2], [destroyed_zone_idx] as Array[int]))
	await handler.check_timing.resolve()
	handler.teardown()

	assert_bool(state.players[2].zone_has_cards(destroyed_zone_idx)).is_false()
	assert_int(state.players[2].hand.size()).is_equal(2 if expect_discard else 4)
	for pid: int in [1, 3]:
		assert_int(state.players[pid].hand.size()).is_equal(4)
