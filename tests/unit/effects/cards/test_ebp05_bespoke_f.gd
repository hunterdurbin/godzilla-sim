extends GdUnitTestSuite

## Tier C bespoke tests for the EBP05 batch-2 continuous strategy cards
## scripted by hunterdurbin/godzilla-sim-issue-tracker#69 (classification.md
## § EBP05). The engine concepts they use have their own suites: Lose
## abilities (tests/unit/effects/test_lose_abilities.gd) and Place under a
## strategy card (test_place_under_strategy.gd).
## No official EBP05 rulings exist yet (qa.txt / qa-ja.txt have none);
## decisions cite hunterdurbin/godzilla-sim-issue-tracker#65.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")


func _ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for c in cards:
		out.append(str(c.get("id", "")))
	return out


func _session(state: GameState, input: PlayerInput = null) -> Dictionary:
	return States.make_session(state, input)


func _handler(state: GameState, input: PlayerInput = null) -> EffectHandler:
	return _session(state, input)["effect_handler"]


func _occupied(player: PlayerState) -> Array[int]:
	var out: Array[int] = []
	for i in range(8):
		if player.zone_has_cards(i):
			out.append(i)
	return out


func _end_phase_start(handler: EffectHandler, state: GameState) -> void:
	state.current_phase = CardEnums.GamePhase.END
	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.END)
	await handler.check_timing.resolve()


# --- EBP05-058: Crystal Prison — at your end-phase start, place your rank ≤4
# --- battle cards under it, keeping stacks; when it leaves, play them back ---


func _prison_state(current_player_id: int = 0) -> GameState:
	# P0: zone 2 a rank-3 card on a rank-2 card, zone 4 rank 4, zone 6 rank 5.
	var state := States.make_state({"current_player_id": current_player_id,
		"p0": {"monster_zone": 1, "strategy_zones": [Real.instance("EBP05-058")],
			"zone_cards": {1: Cards.battle(2, 2000, "LOW_UNDER"), 3: Cards.battle(4, 4000, "FOUR"),
				5: Cards.battle(5, 5000, "FIVE")}}})
	state.players[0].push_zone_card(1, Cards.battle(3, 3000, "LOW_TOP"))
	return state


func test_ebp05_058_places_rank_4_or_lower_stacks_at_your_end_phase_start() -> void:
	var state := _prison_state()
	var handler := _handler(state)
	var p0: PlayerState = state.players[0]
	var prison_id: String = p0.strategy_zones[0]["id"]

	await _end_phase_start(handler, state)

	assert_array(_occupied(p0)).is_equal([5])
	var stacks: Array = p0.get_stacks_under_strategy(prison_id)
	var tops: Array[String] = []
	for stack: Array in stacks:
		tops.append(_ids(stack)[0])
	assert_array(tops).contains_exactly_in_any_order(["LOW_TOP", "FOUR"])
	for stack: Array in stacks:
		if _ids(stack)[0] == "LOW_TOP":
			assert_array(_ids(stack)).is_equal(["LOW_TOP", "LOW_UNDER"])


func test_ebp05_058_places_nothing_at_the_opponents_end_phase() -> void:
	var state := _prison_state(1)
	var handler := _handler(state)

	await _end_phase_start(handler, state)

	assert_array(_occupied(state.players[0])).is_equal([1, 3, 5])


func test_ebp05_058_reads_the_current_field_rank() -> void:
	# The rank-5 card counts once the opponent's monster lowers its field
	# rank to 4 (get_opponent_field_rank_modifier).
	var state := _prison_state()
	var lowerer := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "LOWERER")
	lowerer["effect_script"] = "test://lowers_field_rank"
	state.players[1].current_monster = lowerer
	var handler := _handler(state)
	handler.registry.register_for_test("test://lowers_field_rank", LowersFieldRank.new(),
			["get_opponent_field_rank_modifier"])

	await _end_phase_start(handler, state)

	assert_array(_occupied(state.players[0])).is_empty()


class LowersFieldRank:
	extends CardEffect
	func get_opponent_field_rank_modifier(_ctx: EffectContext) -> int:
		return -1


func test_ebp05_058_plays_the_stacks_back_when_discarded_at_your_next_start_phase() -> void:
	# 7.2.3: placed on turn 1, discarded at P0's start phase on turn 3; the
	# stacks come back still stacked, in zones P0 chooses (zone 3, then 8).
	var state := _prison_state()
	var input := ScriptedPlayerInput.new()
	var session := _session(state, input)
	var handler: EffectHandler = session["effect_handler"]
	var p0: PlayerState = state.players[0]
	p0.strategy_zone_turn_placed[0] = 1
	await _end_phase_start(handler, state)
	state.turn_number = 3
	state.current_phase = CardEnums.GamePhase.START
	input.answers = {"select_zone": [2, 7]}

	await session["action_handler"].execute_start_phase_discard(state)
	await handler.check_timing.resolve()

	assert_array(_ids(p0.discard_pile)).has_size(1)
	assert_bool(p0.strategy_zones[0].is_empty()).is_true()
	assert_array(_occupied(p0)).contains_exactly_in_any_order([2, 5, 7])
	var restored: Array[String] = []
	for z in [2, 7]:
		restored.append(", ".join(_ids(p0.get_zone_stack(z))))
	assert_array(restored).contains_exactly_in_any_order(["LOW_TOP, LOW_UNDER", "FOUR"])
	session["action_handler"].teardown()


func test_ebp05_058_released_card_fires_its_enter() -> void:
	# EBP05-027 (<Enter>: if your monster invaded this turn, +1 Rage; its
	# rank lowered to 4 for the test) comes back from under Crystal Prison
	# and its <Enter> resolves.
	var returning := Real.instance("EBP05-027")
	returning["rank"] = 4
	var state := States.make_state({"p0": {"monster_zone": 1, "has_invaded_this_turn": true,
		"strategy_zones": [Real.instance("EBP05-058")], "zone_cards": {3: returning}}})
	var handler := _handler(state)
	var p0: PlayerState = state.players[0]
	await _end_phase_start(handler, state)
	assert_bool(p0.zone_has_cards(3)).is_false()
	var rage_before: int = p0.rage

	await handler.discard_strategy_from_zone(0, 0, true)
	await handler.check_timing.resolve()

	assert_array(_occupied(p0)).has_size(1)
	assert_int(p0.rage).is_equal(rage_before + 1)
