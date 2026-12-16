extends GdUnitTestSuite

## Rule 4.4.5.2 adjacency (hunterdurbin/godzilla-sim-issue-tracker#193):
## "Zones that are "adjacent" means that they are either a player's pair of
## zones that have zone numbers that differ by 1, a player's pair of zones
## that are in front of or behind each other (4.4.5.1), or a player's zone 8
## and their opponent's zone 8." Zones are (player, zone) pairs —
## Vector2i(player_id, zone_idx), zone_idx 0-indexed. ADR 0010.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const REACH := "test://zone_adjacency_cross_board_cp"


## Grants +1000 to its owner's zone 3 (an int key: the owner's own zone) and
## +2000 to player 1's zone 8 (a Vector2i(player_id, zone_idx) key).
class CrossBoardCp:
	extends CardEffect

	func get_field_cp_modifiers(_ctx: EffectContext) -> Dictionary:
		return {2: 1000, Vector2i(1, 7): 2000}


func _ref(player_id: int, zone_number: int) -> Vector2i:
	return Vector2i(player_id, zone_number - 1)


# --- CardEffect.get_adjacent_zone_refs ---


func test_zone_8_is_adjacent_to_the_opponents_zone_8() -> void:
	assert_array(CardEffect.get_adjacent_zone_refs(0, 7, [1] as Array[int])) \
		.contains_exactly_in_any_order([_ref(0, 3), _ref(0, 7), _ref(1, 8)])
	assert_array(CardEffect.get_adjacent_zone_refs(1, 7, [0] as Array[int])) \
		.contains_exactly_in_any_order([_ref(1, 3), _ref(1, 7), _ref(0, 8)])


func test_other_zones_are_adjacent_only_on_their_own_board() -> void:
	# Q154's example: zone 7 is adjacent to zones 4, 6 and 8.
	assert_array(CardEffect.get_adjacent_zone_refs(1, 6, [0] as Array[int])) \
		.contains_exactly_in_any_order([_ref(1, 4), _ref(1, 6), _ref(1, 8)])
	assert_array(CardEffect.get_adjacent_zone_refs(0, 0, [1] as Array[int])).contains_exactly([_ref(0, 2)])
	assert_array(CardEffect.get_adjacent_zone_refs(0, 2, [1] as Array[int])) \
		.contains_exactly_in_any_order([_ref(0, 2), _ref(0, 4), _ref(0, 8)])


func test_off_board_zone_has_no_adjacent_zones() -> void:
	assert_array(CardEffect.get_adjacent_zone_refs(0, -1, [1] as Array[int])).is_empty()
	assert_array(CardEffect.get_adjacent_zone_refs(0, 8, [1] as Array[int])).is_empty()


# --- EffectHandler.destroy_zone_and_adjacent: whose battle cards ---


## Player 0 controls the effect; both zone 8s and the opponent's 3 and 7
## hold a battle card; the opponent's zone 8 is chosen. Rank 1: your zone 8
## and their zone 3; every other card is rank 2.
func _destroy_at_opponent_zone_8(whose: CardEnums.Whose, max_rank: int = -1) -> GameState:
	var state := States.make_state({
		"p0": {"zone_cards": {7: Cards.battle(1, 3000, "OWN-8"), 2: Cards.battle(2, 3000, "OWN-3")}},
		"p1": {"zone_cards": {
			7: Cards.battle(2, 3000, "OPP-8"), 2: Cards.battle(1, 3000, "OPP-3"),
			6: Cards.battle(2, 3000, "OPP-7"), 1: Cards.battle(2, 3000, "OPP-2"),
		}},
	})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [7]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]
	await handler.check_timing.run_effect(0, Cards.strategy(3, "SRC"), func() -> void:
		await handler.destroy_zone_and_adjacent(0, state.players[1], [7] as Array[int], "pick", whose, max_rank))
	await handler.check_timing.resolve()
	handler.teardown()
	return state


func _occupied(player: PlayerState) -> Array[int]:
	return player.get_battle_card_zone_indices()


func test_any_cards_reach_your_zone_8_from_the_opponents_zone_8() -> void:
	var state := await _destroy_at_opponent_zone_8(CardEnums.Whose.ANY)
	assert_array(_occupied(state.players[1])).contains_exactly([1])
	assert_array(_occupied(state.players[0])).contains_exactly([2])


func test_opponents_cards_leave_your_zone_8_alone() -> void:
	var state := await _destroy_at_opponent_zone_8(CardEnums.Whose.OPPONENTS)
	assert_array(_occupied(state.players[1])).contains_exactly([1])
	assert_array(_occupied(state.players[0])).contains_exactly_in_any_order([2, 7])


func test_your_cards_destroys_only_your_adjacent_zone_8() -> void:
	var state := await _destroy_at_opponent_zone_8(CardEnums.Whose.YOURS)
	assert_array(_occupied(state.players[1])).contains_exactly_in_any_order([1, 2, 6, 7])
	assert_array(_occupied(state.players[0])).contains_exactly([2])


func test_rank_cap_applies_on_both_boards() -> void:
	var state := await _destroy_at_opponent_zone_8(CardEnums.Whose.ANY, 1)
	assert_array(_occupied(state.players[1])).contains_exactly_in_any_order([1, 6, 7])
	assert_array(_occupied(state.players[0])).contains_exactly([2])


# --- EffectQueries.get_zone_cp_modifiers: field modifiers across boards ---


func _cross_board_cp_handler(state: GameState) -> EffectHandler:
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	handler.registry.register_for_test(REACH, CrossBoardCp.new(), ["get_field_cp_modifiers"])
	return handler


func _reach_card(card: Dictionary) -> Dictionary:
	card["effect_script"] = REACH
	return card


func test_battle_card_field_modifier_reaches_the_opponents_zone() -> void:
	var state := States.make_state({"p0": {"zone_cards": {7: _reach_card(Cards.battle(1, 1000, "SRC"))}}})
	var handler := _cross_board_cp_handler(state)
	assert_array(handler.queries.get_zone_cp_modifiers(0)).is_equal([0, 0, 1000, 0, 0, 0, 0, 0])
	assert_array(handler.queries.get_zone_cp_modifiers(1)).is_equal([0, 0, 0, 0, 0, 0, 0, 2000])
	handler.teardown()


func test_monster_and_strategy_field_modifiers_reach_the_opponents_zone() -> void:
	var state := States.make_state({"p0": {
		"current_monster": _reach_card(Cards.monster()),
		"strategy_zones": [_reach_card(Cards.strategy(1, "SRC-S"))],
	}})
	var handler := _cross_board_cp_handler(state)
	assert_array(handler.queries.get_zone_cp_modifiers(0)).is_equal([0, 0, 2000, 0, 0, 0, 0, 0])
	assert_array(handler.queries.get_zone_cp_modifiers(1)).is_equal([0, 0, 0, 0, 0, 0, 0, 4000])
	handler.teardown()
