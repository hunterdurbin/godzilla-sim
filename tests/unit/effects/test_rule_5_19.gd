extends GdUnitTestSuite

## Comprehensive Rules v1.3 5.19 "Double / Reduce by Half / Set to 0"
## (hunterdurbin/godzilla-sim-issue-tracker#74): every value change is
## anchored to "the value of that information at the point in time this
## effect was first applied", never the live value. One test group per
## subsection, named after the rule.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")


func _session(state: GameState) -> Dictionary:
	return States.make_session(state)


## A monster whose Rage cannot go below `floor_value` and/or whose Rage
## cannot be reduced at all (`prevent`), on any turn, by anything.
class RageGuard:
	extends CardEffect
	var floor_value: int = 0
	var prevent: bool = false

	func get_rage_floor(_ctx: EffectContext) -> int:
		return floor_value

	func prevents_rage_reduction(_ctx: EffectContext, _reducer_id: int) -> bool:
		return prevent


func _guard(s: Dictionary, monster: Dictionary) -> RageGuard:
	monster["effect_script"] = "test://rage_guard"
	var guard := RageGuard.new()
	(s["effect_handler"] as EffectHandler).registry.register_for_test("test://rage_guard", guard, [])
	return guard


func _guarded_state(rage: int) -> GameState:
	var monster := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "GUARDED")
	return States.make_state({"p0": {"current_monster": monster, "rage": rage}})


# --- 5.19.2 reduce by half ---


func test_5_19_2_reduce_by_half_decreases_by_half_rounded_down() -> void:
	# 5.19.2: decrease by half of the value at first application, fractions
	# rounded down: 8 -> 8 - 4 = 4; 3 -> 3 - 1 = 2 (EBP05-062's own examples).
	for case: Array in [[8, 4], [3, 2], [1, 1], [0, 0]]:
		var state := States.make_state({"p0": {"rage": case[0]}})
		var handler: EffectHandler = _session(state)["effect_handler"]
		handler.rage_mover.reduce_by_half(0, 1)
		assert_int(state.players[0].rage) \
			.override_failure_message("5.19.2: %d Rage halved" % case[0]) \
			.is_equal(case[1])


func test_5_19_2_1_reduce_by_half_stops_at_the_rage_floor() -> void:
	# 5.19.2.1: "If, for any reason, this value can only be decreased down to
	# a certain value, the value is decreased until it reaches that value."
	# 8 halved would be 4; a floor of 6 stops it at 6.
	var state := _guarded_state(8)
	var s := _session(state)
	_guard(s, state.players[0].current_monster).floor_value = 6
	var reduced: int = (s["effect_handler"] as EffectHandler).rage_mover.reduce_by_half(0, 1)
	assert_int(state.players[0].rage).is_equal(6)
	assert_int(reduced).is_equal(2)


func test_5_19_2_reduce_by_half_respects_reduction_prevention() -> void:
	var state := _guarded_state(8)
	var s := _session(state)
	_guard(s, state.players[0].current_monster).prevent = true
	(s["effect_handler"] as EffectHandler).rage_mover.reduce_by_half(0, 1)
	assert_int(state.players[0].rage).is_equal(8)


func test_5_19_2_value_change_arithmetic() -> void:
	# The amount of the decrease: half of the value, fractions rounded down.
	assert_int(ValueChange.half_decrease(8)).is_equal(4)
	assert_int(ValueChange.half_decrease(3)).is_equal(1)
	assert_int(ValueChange.half_decrease(1)).is_equal(0)
	assert_int(ValueChange.half_decrease(0)).is_equal(0)


# --- 5.19.3 set to 0 ---


func test_5_19_3_set_to_zero_decreases_by_the_difference() -> void:
	var state := States.make_state({"p0": {"rage": 5}})
	var reduced: int = (_session(state)["effect_handler"] as EffectHandler).rage_mover.set_to_zero(0, 1)
	assert_int(state.players[0].rage).is_equal(0)
	assert_int(reduced).is_equal(5)
	assert_int(ValueChange.set_to_zero_change(5)).is_equal(-5)


func test_5_19_3_set_to_zero_is_a_decrease_so_the_rage_floor_stops_it() -> void:
	var state := _guarded_state(5)
	var s := _session(state)
	_guard(s, state.players[0].current_monster).floor_value = 3
	(s["effect_handler"] as EffectHandler).rage_mover.set_to_zero(0, 1)
	assert_int(state.players[0].rage).is_equal(3)


func test_5_19_3_start_phase_reset_respects_the_rage_floor() -> void:
	# 7.2.4 "The rage of the turn player's invading monster is set to 0" is a
	# 5.19.3 set to 0: a decrease by the difference, which a Rage floor stops.
	var state := _guarded_state(5)
	var s := _session(state)
	_guard(s, state.players[0].current_monster).floor_value = 2
	await s["action_handler"].execute_start_phase_reset(state)
	assert_int(state.players[0].rage).is_equal(2)


func test_5_19_3_start_phase_reset_respects_reduction_prevention() -> void:
	var state := _guarded_state(5)
	var s := _session(state)
	_guard(s, state.players[0].current_monster).prevent = true
	await s["action_handler"].execute_start_phase_reset(state)
	assert_int(state.players[0].rage).is_equal(5)


func test_5_19_3_start_phase_reset_without_floor_reaches_zero() -> void:
	var state := States.make_state({"p0": {"rage": 4}})
	var s := _session(state)
	await s["action_handler"].execute_start_phase_reset(state)
	assert_int(state.players[0].rage).is_equal(0)


func test_5_19_3_set_rage_to_zero_cards_use_the_primitive() -> void:
	# EBP03-079 Godzilla Captured!: "Set your opponent's <Rage> to 0." — the
	# opponent's floor stops it (5.19.3 is a decrease).
	var state := _guarded_state(5)
	state.current_player_id = 1
	var s := _session(state)
	_guard(s, state.players[0].current_monster).floor_value = 3
	var handler: EffectHandler = s["effect_handler"]
	var captured := Real.instance("EBP03-079")
	var ctx := EffectContext.create(state, 1, captured, handler)
	handler.get_effect(captured).on_enter(ctx)
	assert_int(state.players[0].rage).is_equal(3)


# --- 5.19.1 double (EBP02-029 Biollante Plant Beast Form) ---


## A battle card whose own counter power modifier the test sets.
class CpProbe:
	extends CardEffect
	var bonus: int = 0

	func get_counter_power_modifier(_ctx: EffectContext) -> int:
		return bonus


## P0 (turn player) has a 5,000 battle card in zone idx 0, the column of
## P1's EBP02-029 at its zone 5 (Q305; CardEffect.get_opponent_column_zones),
## plus a plain 4,000 card off that column (idx 3).
func _biollante_state() -> GameState:
	var state := States.make_state({
		"p0": {"monster_zone": 2, "zone_cards": {
			0: Cards.battle(2, 5000, "COL"),
			3: Cards.battle(2, 4000, "OFF-COL"),
		}},
		"p1": {"current_monster": Real.instance("EBP02-029"), "monster_zone": 5},
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	return state


func _probe_column_card(s: Dictionary, state: GameState) -> CpProbe:
	var card: Dictionary = state.players[0].get_zone_top_card(0)
	card["effect_script"] = "test://cp_probe"
	var probe := CpProbe.new()
	(s["effect_handler"] as EffectHandler).registry.register_for_test("test://cp_probe", probe, [])
	return probe


func _resolve_counter_phase_start(s: Dictionary) -> void:
	var handler: EffectHandler = s["effect_handler"]
	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER)
	await handler.check_timing.resolve()


func test_5_19_1_double_uses_value_at_first_application() -> void:
	# 5.19.1: double = increase by the value at first application. EBP02-029
	# resolves at the beginning of the counter phase (5,000 -> +5,000); a
	# later +3,000 is added, not doubled: 13,000, not 16,000.
	var state := _biollante_state()
	var s := _session(state)
	var probe := _probe_column_card(s, state)
	await _resolve_counter_phase_start(s)
	var queries: EffectQueries = (s["effect_handler"] as EffectHandler).queries
	assert_int(queries.get_effective_zone_cp(0, 0)).is_equal(10000)
	probe.bonus = 3000
	assert_int(queries.get_effective_zone_cp(0, 0)) \
		.override_failure_message("5.19.1: a later +3,000 is not doubled") \
		.is_equal(13000)
	assert_int(queries.get_effective_zone_cp(0, 3)) \
		.override_failure_message("off-column card is not doubled") \
		.is_equal(4000)


func test_5_19_1_double_includes_modifiers_applied_at_first_application() -> void:
	# Q266: "if “Gorosaurus” with 1000 Counter Power is in the same column and
	# meets “【Awakening 4】 this gets +3000,” making it 4000, then this effect
	# will increase it to 8000." The increase is fixed at resolution: when
	# the +3,000 later stops applying, the +8,000 stays (5,000 + 8,000).
	var state := _biollante_state()
	var s := _session(state)
	var probe := _probe_column_card(s, state)
	probe.bonus = 3000
	await _resolve_counter_phase_start(s)
	var queries: EffectQueries = (s["effect_handler"] as EffectHandler).queries
	assert_int(queries.get_effective_zone_cp(0, 0)).is_equal(16000)
	probe.bonus = 0
	assert_int(queries.get_effective_zone_cp(0, 0)).is_equal(13000)


func test_5_19_1_double_lasts_for_the_rest_of_the_turn() -> void:
	# "for the rest of the turn": the increase is gone next turn.
	var state := _biollante_state()
	var s := _session(state)
	await _resolve_counter_phase_start(s)
	var queries: EffectQueries = (s["effect_handler"] as EffectHandler).queries
	state.current_phase = CardEnums.GamePhase.END
	assert_int(queries.get_effective_zone_cp(0, 0)).is_equal(10000)
	state.turn_number += 1
	state.current_player_id = 1
	state.current_phase = CardEnums.GamePhase.MAIN
	assert_int(queries.get_effective_zone_cp(0, 0)).is_equal(5000)


func test_5_19_1_double_applies_to_the_cards_in_the_column_at_resolution() -> void:
	# The affected cards are fixed when the ability resolves: Biollante
	# moving afterwards changes nothing, and a card arriving in the column
	# afterwards is not doubled.
	var state := _biollante_state()
	var s := _session(state)
	await _resolve_counter_phase_start(s)
	var queries: EffectQueries = (s["effect_handler"] as EffectHandler).queries
	state.players[1].set_monster_zone(2)  # column of P0 idx 3 and 6
	assert_int(queries.get_effective_zone_cp(0, 0)).is_equal(10000)
	assert_int(queries.get_effective_zone_cp(0, 3)).is_equal(4000)


func test_5_19_1_double_ends_when_the_card_leaves_the_zones() -> void:
	# 10.8.2: a continuous effect from a non-continuous ability no longer
	# applies to a card that moved to another area. Back in play the same
	# turn, the card is not doubled.
	var state := _biollante_state()
	var s := _session(state)
	await _resolve_counter_phase_start(s)
	var handler: EffectHandler = s["effect_handler"]
	var card: Dictionary = handler.leave_zone.leave(0, 0, LeaveZone.Destination.HAND)
	state.players[0].remove_from_hand(card)
	state.players[0].push_zone_card(0, card)
	assert_int(handler.queries.get_effective_zone_cp(0, 0)).is_equal(5000)


func test_5_19_1_double_breakdown_names_the_source() -> void:
	var state := _biollante_state()
	var s := _session(state)
	await _resolve_counter_phase_start(s)
	var entries: Array = (s["effect_handler"] as EffectHandler).queries.get_zone_cp_breakdown(0)[0]
	assert_int(entries.size()).is_equal(1)
	assert_str(str(entries[0]["stat"])).is_equal("cp_double")
	assert_int(int(entries[0]["amount"])).is_equal(5000)
	assert_str(str(entries[0]["source"])).is_equal("EBP02-029")
	assert_int(int(entries[0]["owner"])).is_equal(1)
	assert_str(str(entries[0]["src_loc"])).is_equal("monster")


func test_5_19_1_double_is_projected_in_counter_views_before_it_resolves() -> void:
	# Before the counter phase the ability has not resolved, but the counter
	# view (bots, board labels) shows the counter the turn player will make:
	# the increase it would add if it resolved now.
	var state := _biollante_state()
	state.current_phase = CardEnums.GamePhase.MAIN
	var queries: EffectQueries = (_session(state)["effect_handler"] as EffectHandler).queries
	assert_int(queries.get_effective_zone_cp(0, 0)).is_equal(5000)
	var viewed: int = queries.in_counter_view(0, func() -> int: return queries.get_effective_zone_cp(0, 0))
	assert_int(viewed).is_equal(10000)


func test_5_19_1_1_triple_adds_twice_the_value_at_first_application() -> void:
	# 5.19.1.1: "The same applies to "triple" and so on."
	assert_int(ValueChange.double_increase(5000)).is_equal(5000)
	assert_int(ValueChange.double_increase(5000, 3)).is_equal(10000)
	var state := _biollante_state()
	var handler: EffectHandler = _session(state)["effect_handler"]
	var source: Dictionary = state.players[1].current_monster
	handler.value_change.double_counter_power_for_turn(0, [0] as Array[int], source, 1, 3)
	assert_int(handler.queries.get_effective_zone_cp(0, 0)).is_equal(15000)


func test_5_19_1_applied_double_survives_save_and_rollout_snapshots() -> void:
	# The increase is per-copy state on the card dict; a save / KAIJU rollout
	# snapshot (ids only) carries it, so a restored counter phase keeps it.
	var state := _biollante_state()
	var real_card := Real.instance("EBP02-068")
	state.players[0].clear_zone(0)
	state.players[0].push_zone_card(0, real_card)
	var s := _session(state)
	var queries: EffectQueries = (s["effect_handler"] as EffectHandler).queries
	var cp_at_resolution: int = queries.get_effective_zone_cp(0, 0)
	await _resolve_counter_phase_start(s)
	var data := GameSerializer.serialize_player_state(state.players[0])
	var restored := GameSerializer.deserialize_to_player_state(JSON.parse_string(JSON.stringify(data)))
	assert_str(str(restored.get_zone_top_card(0).get("id"))).is_equal(str(real_card["id"]))
	var increases := ValueChange.turn_cp_increases(restored.get_zone_top_card(0), state.turn_number)
	assert_int(increases.size()).is_equal(1)
	if increases.size() == 1:
		assert_int(int(increases[0]["amount"])).is_equal(cp_at_resolution)


func test_5_19_1_double_ends_for_a_covered_card_leaving_with_its_stack() -> void:
	# 10.8.2 for every card of a leaving stack: a doubled card later covered
	# by another card goes to the discard pile with the stack and loses it.
	var state := _biollante_state()
	var s := _session(state)
	await _resolve_counter_phase_start(s)
	var doubled: Dictionary = state.players[0].get_zone_top_card(0)
	state.players[0].push_zone_card(0, Cards.battle(2, 1000, "ON-TOP"))
	(s["effect_handler"] as EffectHandler).leave_zone.leave(0, 0, LeaveZone.Destination.DISCARD)
	assert_array(ValueChange.turn_cp_increases(doubled, state.turn_number)).is_empty()


func test_5_19_1_breakdown_sums_match_the_zone_modifiers() -> void:
	# The cp_double entries (projected and applied) are in the same sum as
	# get_zone_cp_modifiers, so the zoom breakdown adds up to the label.
	var state := _biollante_state()
	state.current_phase = CardEnums.GamePhase.MAIN
	var s := _session(state)
	var q: EffectQueries = (s["effect_handler"] as EffectHandler).queries
	var projected: Array = q.in_counter_view(0, func() -> Array: return q.get_zone_cp_breakdown(0))
	var projected_sums: Array = q.in_counter_view(0, func() -> Array: return q.get_zone_cp_modifiers(0))
	assert_int(ModifierBreakdown.sum(projected[0])).is_equal(int(projected_sums[0]))
	assert_int(int(projected_sums[0])).is_equal(5000)
	state.current_phase = CardEnums.GamePhase.COUNTER
	await _resolve_counter_phase_start(s)
	assert_int(ModifierBreakdown.sum(q.get_zone_cp_breakdown(0)[0])).is_equal(q.get_zone_cp_modifiers(0)[0])
	assert_int(q.get_zone_cp_modifiers(0)[0]).is_equal(5000)
