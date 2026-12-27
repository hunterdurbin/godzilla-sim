extends GdUnitTestSuite

## LastingModifier — the engine primitive for "until end of turn" modifiers
## an ability applies (hunterdurbin/godzilla-sim-issue-tracker#129;
## hunterdurbin/godzilla-sim-issue-tracker#123 row 23). The engine stores
## the modifier on the target card, applies it in the queries, logs it
## inside the ability that applied it and ends it with the turn (7.5.6).
## Seams: LastingModifier.apply (EffectHandler.apply_lasting_modifier for card scripts),
## EffectQueries (what the rules read), the log tokens, and the save /
## wire formats (GameSerializer, StateCodec, KaijuRollout).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const CP := LastingModifier.Stat.COUNTER_POWER
const PREVENTION := LastingModifier.Stat.COUNTER_PREVENTION
const END_OF_TURN := LastingModifier.Duration.END_OF_TURN
const PATH_BUFF := "test://lasting_buff"

var _tokens: Array[Dictionary] = []


## An ability that only buffs: "+2000 counter power until end of turn" on
## itself when it enters.
class SelfBuff:
	extends CardEffect

	func on_enter(ctx: EffectContext) -> void:
		ctx.effect_handler.apply_lasting_modifier(ctx.owner.player_id, ctx.card_data, CP, 2000, END_OF_TURN)


func _session(state: GameState) -> Dictionary:
	var session := States.make_session(state)
	_tokens = []
	(session["effect_handler"] as EffectHandler).log_message.connect(
			func(t: Dictionary) -> void: _tokens.append(t))
	return session


func _handler(state: GameState) -> EffectHandler:
	return _session(state)["effect_handler"]


func _of(type: String) -> Array:
	return _tokens.filter(func(t: Dictionary) -> bool: return t.get("type") == type)


func _buffer_state() -> GameState:
	var buffer := Cards.battle(2, 3000, "BUFF")
	buffer["effect_script"] = PATH_BUFF
	return States.make_state({"p0": {"zone_cards": {2: buffer}}})


# --- Log line and cause scope -------------------------------------------------


func test_a_buff_only_ability_logs_its_modifier_inside_its_resolution() -> void:
	var state := _buffer_state()
	var handler := _handler(state)
	handler.registry.register_for_test(PATH_BUFF, SelfBuff.new(), ["on_enter"])
	handler.dispatcher.trigger_enter(0, state.players[0].get_zone_top_card(2))
	await handler.check_timing.resolve()

	var resolved: Array = _of("ability_resolved")
	var lines: Array = _of("counter_power_increased")
	assert_int(resolved.size()).is_equal(1)
	assert_int(lines.size()).is_equal(1)
	if resolved.size() != 1 or lines.size() != 1:
		return
	# Not "(no effect)": the ability did something, and the line says what.
	assert_bool((resolved[0] as Dictionary).has(CauseScope.KEY_RESULT)).is_false()
	assert_int(int(lines[0][CauseScope.KEY_CAUSE])).is_equal(int(resolved[0][CauseScope.KEY_EID]))
	assert_int(int(lines[0]["amount"])).is_equal(2000)
	assert_int(int(lines[0]["zone_index"])).is_equal(2)
	assert_str(str(lines[0]["card_id"])).is_equal("BUFF")


func test_the_counter_prevention_line_names_the_monster_and_threshold() -> void:
	var monster := Cards.monster(2, 5000, [CardEnums.CardTrait.GODZILLA], "MON")
	var state := States.make_state({"p0": {"current_monster": monster}})
	var handler := _handler(state)
	assert_bool(handler.lasting_modifier.apply(0, monster, PREVENTION, 30000, END_OF_TURN)).is_true()
	assert_array(_of("counter_prevention_granted").map(_unstamped)).contains_exactly([
		GameLog.counter_prevention_granted(0, "MON", 30000)])


func _unstamped(token: Dictionary) -> Dictionary:
	var plain := token.duplicate()
	for key in [CauseScope.KEY_EID, CauseScope.KEY_CAUSE, CauseScope.KEY_FROM, CauseScope.KEY_RESULT,
			LogPlace.KEY_PLACES]:
		plain.erase(key)
	return plain


func test_a_target_not_where_the_stat_applies_gets_nothing() -> void:
	var state := _buffer_state()
	var handler := _handler(state)
	var buffer: Dictionary = state.players[0].get_zone_top_card(2)
	# A battle card is not the monster card; a card in hand is in no zone.
	assert_bool(handler.lasting_modifier.apply(0, buffer, PREVENTION, 30000, END_OF_TURN)).is_false()
	assert_bool(handler.lasting_modifier.apply(0, Cards.battle(2, 1000, "HAND"), CP, 1000, END_OF_TURN)).is_false()
	assert_bool(handler.lasting_modifier.apply(0, buffer, CP, 0, END_OF_TURN)).is_false()
	assert_array(_tokens).is_empty()


# --- Apply: what the rules read ----------------------------------------------


func test_a_counter_power_modifier_adds_to_the_card_and_names_its_source() -> void:
	var state := _buffer_state()
	var handler := _handler(state)
	var buffer: Dictionary = state.players[0].get_zone_top_card(2)
	handler.lasting_modifier.apply(0, buffer, CP, 2000, END_OF_TURN)
	handler.lasting_modifier.apply(0, buffer, CP, 1000, END_OF_TURN)
	assert_int(handler.queries.get_effective_zone_cp(0, 2)).is_equal(6000)
	var entries: Array = handler.queries.get_zone_cp_breakdown(0)[2]
	assert_int(entries.size()).is_equal(2)
	if entries.size() == 2:
		assert_str(str(entries[0]["stat"])).is_equal("cp")
		assert_int(int(entries[0]["amount"])).is_equal(2000)
		# Applied outside an ability resolution: the card is its own source.
		assert_str(str(entries[0]["source"])).is_equal("BUFF")


func test_the_source_is_the_effect_controller_card_not_the_resolving_ability() -> void:
	# p1's ability resolves, but the buff is p0's card code
	# (hunterdurbin/godzilla-sim-issue-tracker#146).
	var state := _buffer_state()
	var handler := _handler(state)
	var buffer: Dictionary = state.players[0].get_zone_top_card(2)
	await handler.check_timing.run_effect(1, {"id": "P1-FX"}, func() -> void:
		await States.as_card_code_of(handler, 0, func() -> void:
			handler.lasting_modifier.apply(0, buffer, CP, 2000, END_OF_TURN)))
	var entries: Array = handler.queries.get_zone_cp_breakdown(0)[2]
	assert_int(entries.size()).is_equal(1)
	if entries.size() == 1:
		assert_str(str(entries[0]["source"])).is_equal("FX-0")


func test_counter_prevention_stops_a_counter_at_or_below_the_threshold() -> void:
	var monster := Cards.monster(2, 5000, [CardEnums.CardTrait.GODZILLA], "MON")
	var state := States.make_state({"p0": {"current_monster": monster}})
	var handler := _handler(state)
	handler.lasting_modifier.apply(0, monster, PREVENTION, 30000, END_OF_TURN)
	assert_bool(handler.queries.is_counter_prevented(0, 30000)).is_true()
	assert_bool(handler.queries.is_counter_prevented(0, 30001)).is_false()


# --- Expiry ---------------------------------------------------------------------


func test_end_turn_ends_every_modifier() -> void:
	var monster := Cards.monster(2, 5000, [CardEnums.CardTrait.GODZILLA], "MON")
	var state := States.make_state({"p0": {"current_monster": monster, "zone_cards": {2: Cards.battle(2, 3000, "BUFF")}}})
	var handler := _handler(state)
	handler.lasting_modifier.apply(0, state.players[0].get_zone_top_card(2), CP, 2000, END_OF_TURN)
	handler.lasting_modifier.apply(0, monster, PREVENTION, 30000, END_OF_TURN)
	handler.lasting_modifier.end_turn()
	assert_int(handler.queries.get_effective_zone_cp(0, 2)).is_equal(3000)
	assert_bool(handler.queries.is_counter_prevented(0, 1000)).is_false()


## An end-of-turn ability that records the counter power of zone 3 (index 2)
## when it resolves.
class EndOfTurnCpRecorder:
	extends CardEffect
	var seen: Array[int] = []

	func on_phase_end(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
		seen.append(ctx.effect_handler.queries.get_effective_zone_cp(ctx.owner.player_id, 2))


func test_an_end_phase_ability_at_the_7_5_5_check_timing_still_sees_it() -> void:
	# 7.5.6 comes after the 7.5.5 check timing: the end-of-turn ability sees
	# the modifier, and it is gone once the turn has ended.
	var deck: Array = []
	for i in range(12):
		deck.append(Cards.battle(1, 5000, "DECK-%d" % i))
	# 0 + 1000 counter power: the counter fails, so no rank-up ends the game.
	var buffed := Cards.battle(1, 0, "BUFF")
	var recorder := Cards.battle(1, 0, "EOT")
	recorder["effect_script"] = "test://end_of_turn_cp_recorder"
	var state := States.make_state({"turn_number": 0,
		"p0": {"main_deck": deck.duplicate(true), "zone_cards": {2: buffed, 4: recorder}},
		"p1": {"main_deck": deck.duplicate(true)}})
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	var effect := EndOfTurnCpRecorder.new()
	tm.effect_handler.registry.register_for_test("test://end_of_turn_cp_recorder", effect,
			["on_phase_end"], {"on_phase_end": [{"phase": CardEnums.GamePhase.END, "own_turn": true}]})
	tm.start_game(0)
	tm.effect_handler.lasting_modifier.apply(0, buffed, CP, 1000, END_OF_TURN)

	await tm.submit_action(CardEnums.ActionType.PASS)

	assert_array(effect.seen).is_equal([1000] as Array[int])
	assert_int(state.current_player_id).is_equal(1)
	assert_bool(buffed.has(LastingModifier.KEY)).is_false()
	tm.teardown()


func test_a_modifier_applies_only_in_the_turn_it_was_applied() -> void:
	var state := _buffer_state()
	var handler := _handler(state)
	handler.lasting_modifier.apply(0, state.players[0].get_zone_top_card(2), CP, 2000, END_OF_TURN)
	state.current_player_id = 1
	assert_int(handler.queries.get_effective_zone_cp(0, 2)).is_equal(3000)
	state.current_player_id = 0
	state.turn_number += 2
	assert_int(handler.queries.get_effective_zone_cp(0, 2)).is_equal(3000)


func test_a_counter_view_of_a_later_turn_does_not_see_it() -> void:
	var state := _buffer_state()
	var handler := _handler(state)
	handler.lasting_modifier.apply(0, state.players[0].get_zone_top_card(2), CP, 2000, END_OF_TURN)
	var own_view: int = handler.queries.in_counter_view(0, func() -> int: return handler.queries.get_effective_zone_cp(0, 2))
	var later_view: int = handler.queries.in_counter_view(1, func() -> int: return handler.queries.get_effective_zone_cp(0, 2))
	assert_int(own_view).is_equal(5000)
	assert_int(later_view).is_equal(3000)


func test_a_counter_power_modifier_ends_when_the_card_leaves_the_zones() -> void:
	# 10.8.2: it does not follow the card to another area.
	var state := _buffer_state()
	var handler := _handler(state)
	var buffer: Dictionary = state.players[0].get_zone_top_card(2)
	handler.lasting_modifier.apply(0, buffer, CP, 2000, END_OF_TURN)
	handler.leave_zone.leave(0, 2, LeaveZone.Destination.HAND)
	assert_bool(buffer.has(LastingModifier.KEY)).is_false()


func test_a_counter_power_modifier_follows_the_card_between_zones() -> void:
	var state := _buffer_state()
	var handler := _handler(state)
	handler.lasting_modifier.apply(0, state.players[0].get_zone_top_card(2), CP, 2000, END_OF_TURN)
	state.players[0].move_zone_stack(2, 5)
	assert_int(handler.queries.get_effective_zone_cp(0, 5)).is_equal(5000)


# --- Save / restore -------------------------------------------------------------


func _modified_state() -> GameState:
	var state := GameState.new()
	state.turn_number = 6
	state.current_player_id = 0
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.players[0].current_monster = Real.instance("EBP04-014")
	state.players[0].monster_zone = 4
	state.players[0].push_zone_card(2, Real.instance("EBP03-032"))
	state.players[1].current_monster = Real.instance("ESD01-001")
	return state


func _apply_both(state: GameState) -> void:
	var handler := _handler(state)
	handler.lasting_modifier.apply(0, state.players[0].get_zone_top_card(2), CP, 3000, END_OF_TURN)
	handler.lasting_modifier.apply(0, state.players[0].current_monster, PREVENTION, 30000, END_OF_TURN)


func _assert_restored(queries: EffectQueries) -> void:
	assert_int((TotalBreakdown.sum(queries.totals.cp(0)) - queries.game_state.players[0].get_total_counter_power())).is_equal(3000)
	assert_bool(queries.is_counter_prevented(0, 25000)).is_true()
	assert_bool(queries.is_counter_prevented(0, 40000)).is_false()


func test_a_saved_game_keeps_the_modifiers() -> void:
	var state := _modified_state()
	_apply_both(state)
	var save := GameSerializer.serialize_game_state(state, 0, "solo", "", [] as Array[String])
	var tm := TurnManager.new()
	tm.player_input = ScriptedPlayerInput.new()
	tm.setup_from_save(JSON.parse_string(JSON.stringify(save)))
	_assert_restored(tm.effect_handler.queries)
	tm.teardown()


func test_a_kaiju_rollout_keeps_the_modifiers() -> void:
	var state := _modified_state()
	_apply_both(state)
	var rollout := KaijuRollout.new(KaijuRollout.snapshot(state), 0, BotConfig.kaiju())
	_assert_restored(rollout.queries())
	rollout.release()


func test_the_multiplayer_client_state_carries_the_modifiers() -> void:
	var state := _modified_state()
	_apply_both(state)
	var client := GameState.new()
	client.turn_number = state.turn_number
	client.current_player_id = state.current_player_id
	client.current_phase = state.current_phase
	for i in range(2):
		var wire: Variant = JSON.parse_string(JSON.stringify(StateCodec.serialize_player_state(state.players[i])))
		client.players[i] = StateCodec.dict_to_player_state(wire, i == 0)
	_assert_restored(_handler(client).queries)


func test_a_state_delta_clears_a_modifier_that_ended() -> void:
	var state := _modified_state()
	_apply_both(state)
	var old_state := {"players": [StateCodec.serialize_player_state(state.players[0])]}
	LastingModifier.end_on_leaving_the_zones(state.players[0].get_zone_top_card(2))
	var new_state := {"players": [StateCodec.serialize_player_state(state.players[0])]}
	var synced := StateCodec.apply_delta(old_state, StateCodec.compute_delta(old_state, new_state))
	var client := StateCodec.dict_to_player_state(synced["players"][0], true)
	assert_bool(client.get_zone_top_card(2).has(LastingModifier.KEY)).is_false()
	assert_bool(client.current_monster.has(LastingModifier.KEY)).is_true()
