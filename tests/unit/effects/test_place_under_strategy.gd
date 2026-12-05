extends GdUnitTestSuite

## Place under a strategy card (GLOSSARY; hunterdurbin/godzilla-sim-issue-tracker#65
## rows 2–4 and 13, EBP05-058 Crystal Prison): battle-card stacks go from
## their zones under a strategy card, keeping each stack stacked. It is
## neither a Move nor a Leave, so no leave / move ability triggers; tokens go
## too. The stacks stay public (PlayerState.stacks_under_strategy, saved and
## synced). Playing them back plays each stack, still stacked, into a zone
## its owner chooses: the top card's <Enter> fires; a stack with no zone it
## may enter goes to the discard pile.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const WATCHER := "test://area_watcher"
const LEAVER := "test://strategy_leaver"


## Records its area-changing and <Enter> abilities.
class AreaWatcher:
	extends CardEffect
	var seen: Array[String] = []
	func on_leave_play(ctx: EffectContext, _zone_idx: int) -> void:
		seen.append("leave " + str(ctx.card_data.get("id")))
	func on_zone_changed(ctx: EffectContext, _from: int, _to: int) -> void:
		seen.append("move " + str(ctx.card_data.get("id")))
	func on_enter(ctx: EffectContext) -> void:
		seen.append("enter " + str(ctx.card_data.get("id")))


## A strategy card that records leaving the strategy area.
class StrategyLeaver:
	extends CardEffect
	var left: Array[String] = []
	func on_strategy_area_left(ctx: EffectContext) -> void:
		left.append(str(ctx.card_data.get("id")))


func _watched(card: Dictionary) -> Dictionary:
	card["effect_script"] = WATCHER
	return card


func _wire(state: GameState, input: PlayerInput = null) -> Dictionary:
	var session := States.make_session(state, input)
	var handler: EffectHandler = session["effect_handler"]
	var watcher := AreaWatcher.new()
	var leaver := StrategyLeaver.new()
	handler.registry.register_for_test(WATCHER, watcher, ["on_leave_play", "on_zone_changed", "on_enter"])
	handler.registry.register_for_test(LEAVER, leaver, ["on_strategy_area_left"])
	return {"handler": handler, "watcher": watcher, "leaver": leaver, "events": session["events"]}


func _ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for c in cards:
		out.append(str(c.get("id", "")))
	return out


func _prison(id: String = "PRISON") -> Dictionary:
	var card := Cards.strategy(5, id)
	card["effect_script"] = LEAVER
	return card


func _stacked_state() -> GameState:
	# Zone 3: B_TOP on B_UNDER; zone 5: A.
	var state := States.make_state({"p0": {"monster_zone": 1, "strategy_zones": [_prison()],
		"zone_cards": {2: Cards.battle(1, 1000, "B_UNDER"), 4: _watched(Cards.battle(2, 2000, "A"))}}})
	state.players[0].push_zone_card(2, _watched(Cards.battle(3, 3000, "B_TOP")))
	return state


func test_placing_keeps_each_stack_and_empties_the_zones() -> void:
	var state := _stacked_state()
	var w := _wire(state)
	var p0: PlayerState = state.players[0]

	w["handler"].place_battle_cards_under_strategy(0, [2, 4] as Array[int], p0.strategy_zones[0])

	assert_bool(p0.zone_has_cards(2) or p0.zone_has_cards(4)).is_false()
	var stacks: Array = p0.get_stacks_under_strategy("PRISON")
	assert_int(stacks.size()).is_equal(2)
	if stacks.size() != 2:
		return
	assert_array(_ids(stacks[0])).is_equal(["B_TOP", "B_UNDER"])
	assert_array(_ids(stacks[1])).is_equal(["A"])
	assert_array(p0.discard_pile).is_empty()


func test_placing_is_neither_a_leave_nor_a_move() -> void:
	var state := _stacked_state()
	var w := _wire(state)

	w["handler"].place_battle_cards_under_strategy(0, [2, 4] as Array[int], state.players[0].strategy_zones[0])
	await w["handler"].check_timing.resolve()

	assert_array(w["watcher"].seen).is_empty()


func test_tokens_are_placed_too() -> void:
	var state := States.make_state({"p0": {"monster_zone": 1, "strategy_zones": [_prison()]}})
	var w := _wire(state)
	var handler: EffectHandler = w["handler"]
	handler.create_token_in_zone(state.players[0], "EBP02-T03", 3)
	await handler.check_timing.resolve()
	var token_id: String = state.players[0].get_zone_top_card(3).get("id", "")

	handler.place_battle_cards_under_strategy(0, [3] as Array[int], state.players[0].strategy_zones[0])

	assert_bool(state.players[0].zone_has_cards(3)).is_false()
	assert_array(_ids(state.players[0].get_stacks_under_strategy("PRISON")[0])).is_equal([token_id])


func test_playing_back_plays_each_stack_stacked_into_the_chosen_zones() -> void:
	var state := _stacked_state()
	var input := ScriptedPlayerInput.new()
	var w := _wire(state, input)
	var handler: EffectHandler = w["handler"]
	var p0: PlayerState = state.players[0]
	var prison: Dictionary = p0.strategy_zones[0]
	handler.place_battle_cards_under_strategy(0, [2, 4] as Array[int], prison)
	# Pick B_TOP's stack first (into zone 7), then A (into zone 2).
	input.answers = {"select_zone": [6, 1]}

	await handler.play_stacks_under_strategy(0, prison)
	await handler.check_timing.resolve()

	assert_array(_ids(p0.get_zone_stack(6))).is_equal(["B_TOP", "B_UNDER"])
	assert_array(_ids(p0.get_zone_stack(1))).is_equal(["A"])
	assert_array(p0.get_stacks_under_strategy("PRISON")).is_empty()
	assert_array(w["watcher"].seen).contains_exactly_in_any_order(["enter B_TOP", "enter A"])


func test_playing_back_offers_only_zones_the_stack_may_enter() -> void:
	# The monster's zone is never offered (5.11.1.1), and two stacks go to
	# different zones (5.11.1.3).
	var state := _stacked_state()
	var input := ScriptedPlayerInput.new()
	var w := _wire(state, input)
	var handler: EffectHandler = w["handler"]
	var prison: Dictionary = state.players[0].strategy_zones[0]
	handler.place_battle_cards_under_strategy(0, [2, 4] as Array[int], prison)
	input.answers = {"select_zone": [3, 4]}

	await handler.play_stacks_under_strategy(0, prison)

	var zone_calls := input.calls_of("select_zone")
	assert_int(zone_calls.size()).is_equal(2)
	if zone_calls.size() != 2:
		return
	assert_array(zone_calls[0]["valid"]).not_contains([0])
	assert_array(zone_calls[1]["valid"]).not_contains([0, 3])


func test_a_stack_with_no_zone_to_enter_goes_to_the_discard_pile() -> void:
	# Every zone but the monster's is blocked by the opponent (EBP02-055
	# style), so the stack cannot be played (Q270) and is discarded.
	var state := _stacked_state()
	var w := _wire(state)
	var handler: EffectHandler = w["handler"]
	var p0: PlayerState = state.players[0]
	var prison: Dictionary = p0.strategy_zones[0]
	handler.place_battle_cards_under_strategy(0, [2] as Array[int], prison)
	var blocker := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "BLOCKER")
	blocker["effect_script"] = "test://blocks_every_zone"
	handler.registry.register_for_test("test://blocks_every_zone", BlocksEveryZone.new(), ["get_blocked_opponent_zones"])
	state.players[1].current_monster = blocker

	await handler.play_stacks_under_strategy(0, prison)

	assert_array(_ids(p0.discard_pile)).contains_exactly_in_any_order(["B_TOP", "B_UNDER"])
	assert_array(p0.get_stacks_under_strategy("PRISON")).is_empty()


class BlocksEveryZone:
	extends CardEffect
	func get_blocked_opponent_zones(_ctx: EffectContext) -> Array[int]:
		return [0, 1, 2, 3, 4, 5, 6, 7]


func test_leaving_the_strategy_area_triggers_its_ability() -> void:
	# The 7.2.3 start-phase discard and an effect destroy both leave the area.
	var state := _stacked_state()
	var w := _wire(state)
	var handler: EffectHandler = w["handler"]

	await handler.discard_strategy_from_zone(0, 0, true)
	await handler.check_timing.resolve()

	assert_array(w["leaver"].left).contains_exactly(["PRISON"])


func test_moving_the_strategy_card_under_a_battle_card_leaves_the_area_too() -> void:
	var state := _stacked_state()
	var w := _wire(state)
	var handler: EffectHandler = w["handler"]

	handler.move_strategy_card_under_zone(state.players[0], 0, 4)
	await handler.check_timing.resolve()

	assert_array(w["leaver"].left).contains_exactly(["PRISON"])


## Real cards (instance ids GameSerializer can map back): zone 3 holds
## EBP05-028 on EBP05-041, zone 5 EBP05-026; under EBP05-058.
func _real_stacked_state() -> GameState:
	var state := States.make_state({"p0": {"monster_zone": 1,
		"strategy_zones": [Real.instance("EBP05-058")],
		"zone_cards": {2: Real.instance("EBP05-041"), 4: Real.instance("EBP05-026")}}})
	state.players[0].push_zone_card(2, Real.instance("EBP05-028"))
	return state


func test_the_stacks_survive_a_save_round_trip() -> void:
	var state := _real_stacked_state()
	var w := _wire(state)
	var p0: PlayerState = state.players[0]
	var prison_id: String = p0.strategy_zones[0]["id"]
	var expected_first := _ids(p0.get_zone_stack(2))
	w["handler"].place_battle_cards_under_strategy(0, [2, 4] as Array[int], p0.strategy_zones[0])

	var data := GameSerializer.serialize_player_state(p0)
	var restored := GameSerializer.deserialize_to_player_state(JSON.parse_string(JSON.stringify(data)))

	var stacks: Array = restored.get_stacks_under_strategy(prison_id)
	assert_int(stacks.size()).is_equal(2)
	if stacks.size() != 2:
		return
	assert_array(_ids(stacks[0])).is_equal(expected_first)


func test_the_stacks_reach_the_client_state() -> void:
	# Both players can always see the stored stacks (row 13): the state
	# broadcast carries them for either seat.
	var state := _real_stacked_state()
	var w := _wire(state)
	var p0: PlayerState = state.players[0]
	var prison_id: String = p0.strategy_zones[0]["id"]
	var expected_second := _ids(p0.get_zone_stack(4))
	w["handler"].place_battle_cards_under_strategy(0, [2, 4] as Array[int], p0.strategy_zones[0])

	var data := StateCodec.serialize_player_state(p0)
	var seen_by_opponent := StateCodec.dict_to_player_state(JSON.parse_string(JSON.stringify(data)), false)

	var stacks: Array = seen_by_opponent.get_stacks_under_strategy(prison_id)
	assert_int(stacks.size()).is_equal(2)
	if stacks.size() != 2:
		return
	assert_array(_ids(stacks[1])).is_equal(expected_second)


func test_a_released_stack_whose_top_stacks_on_play_goes_on_top() -> void:
	# Godzilla Jr. (EBP03-051) stacks on Little Godzilla when played, so its
	# released stack goes on top of the Little Godzilla zone, not overloading it.
	var state := States.make_state({"p0": {"monster_zone": 1, "strategy_zones": [_prison()],
		"zone_cards": {2: Real.instance("EBP03-051"),
			5: Cards.battle(2, 2000, "LITTLE", [CardEnums.CardTrait.LITTLE_GODZILLA])}}})
	var input := ScriptedPlayerInput.new()
	var w := _wire(state, input)
	var handler: EffectHandler = w["handler"]
	var p0: PlayerState = state.players[0]
	var jr_id: String = p0.get_zone_top_card(2)["id"]
	handler.place_battle_cards_under_strategy(0, [2] as Array[int], p0.strategy_zones[0])
	input.answers = {"select_zone": [5]}

	await handler.play_stacks_under_strategy(0, p0.strategy_zones[0])

	assert_array(_ids(p0.get_zone_stack(5))).is_equal([jr_id, "LITTLE"])
	assert_array(p0.discard_pile).is_empty()
