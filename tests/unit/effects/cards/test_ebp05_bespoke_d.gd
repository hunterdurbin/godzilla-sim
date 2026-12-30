extends GdUnitTestSuite

## Tier C bespoke tests for the EBP05 batch-2 battle and monster cards
## scripted by hunterdurbin/godzilla-sim-issue-tracker#67 (classification.md
## § EBP05) and the engine primitives they added: the effect draw
## (EffectHandler.draw_cards → on_opponent_draw), "once per turn" automatic
## abilities ("once_per_turn" in <METHOD>_ABILITIES) and battle cards' "add … to your
## total" (get_total_cp_modifier on zone cards).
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


func _handler(state: GameState, input: PlayerInput = null) -> EffectHandler:
	return States.make_session(state, input)["effect_handler"]


func _colored(card: Dictionary, color: int) -> Dictionary:
	card["colors"] = [color]
	return card


func _zone_cp(handler: EffectHandler, zone_idx: int, pid: int = 0) -> int:
	return handler.queries.get_effective_zone_cp(pid, zone_idx)


func _total_cp(handler: EffectHandler, pid: int = 0) -> int:
	var players := handler.game_state.players
	return int(RulesEngine.counter_numbers(handler.queries, players[pid], players[1 - pid])["total_cp"])


func _as_effect_of(handler: EffectHandler, pid: int, card: Dictionary, body: Callable) -> void:
	await handler.check_timing.run_effect(pid, card, body)
	await handler.check_timing.resolve()


func _phase_start(state: GameState, handler: EffectHandler, phase: CardEnums.GamePhase) -> void:
	state.current_phase = phase
	handler.dispatcher.trigger_phase_start(phase)
	await handler.check_timing.resolve()


func _enter_zone_card(handler: EffectHandler, zone_idx: int, pid: int = 0) -> void:
	handler.dispatcher.trigger_enter(pid, handler.game_state.players[pid].get_zone_top_card(zone_idx))
	await handler.check_timing.resolve()


func _deck(count: int, prefix: String = "D") -> Array:
	var deck: Array = []
	for i in range(count):
		deck.append(Cards.battle(1, 1000, "%s%d" % [prefix, i]))
	return deck


# --- EBP05-013: Ghidorah — when its Rage increases, mill 2; once per turn
# --- (hunterdurbin/godzilla-sim-issue-tracker#65 row 7: once in each turn, either player's; +N Rage mills 2 once) ---


func _ebp05_013_state(current_player_id: int = 0) -> GameState:
	return States.make_state({"current_player_id": current_player_id, "turn_number": 3,
		"p0": {"current_monster": Real.instance("EBP05-013"), "main_deck": _deck(8)}})


func test_ebp05_013_rage_increase_mills_2() -> void:
	var state := _ebp05_013_state()
	var handler := _handler(state)

	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	assert_array(_ids(state.players[0].discard_pile)).is_equal(["D0", "D1"])


func test_ebp05_013_rage_plus_two_still_mills_2_once() -> void:
	var state := _ebp05_013_state()
	var handler := _handler(state)

	handler.rage_mover.increase(0, 2, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	assert_int(state.players[0].discard_pile.size()).is_equal(2)


func test_ebp05_013_second_increase_in_the_same_turn_mills_nothing() -> void:
	var state := _ebp05_013_state()
	var handler := _handler(state)

	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()
	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	assert_int(state.players[0].discard_pile.size()).is_equal(2)
	assert_bool(handler.check_timing.has_pending()).is_false()


func test_ebp05_013_two_increases_pending_together_activate_once() -> void:
	# Both increases trigger before either resolves: the second one in
	# standby can no longer be played once the first has (10.6.3.2).
	var state := _ebp05_013_state()
	var handler := _handler(state)

	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	assert_int(state.players[0].discard_pile.size()).is_equal(2)


func test_ebp05_013_mills_again_next_turn() -> void:
	var state := _ebp05_013_state()
	var handler := _handler(state)

	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()
	state.turn_number += 1
	state.current_player_id = 1
	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	assert_int(state.players[0].discard_pile.size()).is_equal(4)


func test_ebp05_013_mills_on_the_opponents_turn() -> void:
	var state := _ebp05_013_state(1)
	var handler := _handler(state)

	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	assert_int(state.players[0].discard_pile.size()).is_equal(2)


func test_ebp05_013_rage_decrease_does_not_mill() -> void:
	var state := _ebp05_013_state()
	state.players[0].rage = 2
	var handler := _handler(state)

	handler.reduce_rage(0, 1)
	await handler.check_timing.resolve()

	assert_array(state.players[0].discard_pile).is_empty()


func test_ebp05_013_used_this_turn_survives_a_save_round_trip() -> void:
	var state := _ebp05_013_state()
	var handler := _handler(state)
	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	var restored := GameSerializer.deserialize_to_player_state(
			GameSerializer.serialize_player_state(state.players[0]))

	var key := "%s:on_rage_changed" % state.players[0].current_monster["id"]
	assert_bool(restored.ability_activated_in_turn(key, 3)).is_true()
	assert_bool(restored.ability_activated_in_turn(key, 4)).is_false()


# --- EBP05-022: RESTRICTED ZONE GINZA, TOKYO — a strategy card with a
# --- trait in play: +4,000 to your total ---


func test_ebp05_022_adds_4000_to_the_total_with_a_traited_strategy() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-022")},
		"strategy_zones": [Real.instance("EBP05-066")]}})
	var handler := _handler(state)

	assert_int(_total_cp(handler)).is_equal(4000)
	# The bonus is the total's, not this card's counter power.
	assert_int(_zone_cp(handler, 2)).is_equal(0)


func test_ebp05_022_counts_the_aliens_trap() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-022")},
		"strategy_zones": [Real.instance("EBP05-065")]}})

	assert_int(_total_cp(_handler(state))).is_equal(4000)


func test_ebp05_022_no_bonus_without_a_traited_strategy() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-022")},
		"strategy_zones": [Cards.strategy(1, "PLAIN-STR")]},
		"p1": {"strategy_zones": [Real.instance("EBP05-066")]}})
	var handler := _handler(state)

	assert_int(_total_cp(handler)).is_equal(0)


func test_ebp05_022_bonus_is_a_counter_passive_term() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-022")},
		"strategy_zones": [Real.instance("EBP05-066")]}})
	var handler := _handler(state)

	var sources: Array[String] = []
	for term: Dictionary in handler.queries.get_counter_passive_terms(0, 1):
		sources.append(str(term.get("source", "")))
	assert_array(sources).contains(["EBP05-022"])


# --- EBP05-027: Godzilla(2026) — <Enter> if your monster invaded this turn,
# --- +1 Rage ---


func test_ebp05_027_enter_after_invading_gains_1_rage() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Real.instance("EBP05-027")},
		"has_invaded_this_turn": true}})
	var handler := _handler(state)

	await _enter_zone_card(handler, 3)

	assert_int(state.players[0].rage).is_equal(1)


func test_ebp05_027_enter_without_invading_gains_nothing() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Real.instance("EBP05-027")}}})
	var handler := _handler(state)

	await _enter_zone_card(handler, 3)

	assert_int(state.players[0].rage).is_equal(0)


# --- EBP05-035: Super X3 — <Enter> may place 「Operation Freezing Maser!」
# --- from hand under it; own counter start: may send all under-cards to the
# --- discard pile → opponent's Rage −3 ---


func test_ebp05_035_enter_places_freezing_maser_from_hand_under_it() -> void:
	var maser := Real.instance("EBP05-057")
	var state := States.make_state({"p0": {"zone_cards": {3: Real.instance("EBP05-035")},
		"hand": [Cards.battle(1, 1000, "OTHER"), maser]}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _enter_zone_card(handler, 3)

	var picks := input.calls_of("select_hand_card")
	assert_int(picks.size()).is_equal(1)
	if picks.size() != 1:
		return
	assert_array(picks[0]["valid"]).is_equal([1])
	assert_array(_ids(handler.get_cards_under_top(state.players[0], 3))).is_equal([maser["id"]])
	assert_array(_ids(state.players[0].hand)).is_equal(["OTHER"])


func test_ebp05_035_enter_declined_keeps_it_in_hand() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Real.instance("EBP05-035")},
		"hand": [Real.instance("EBP05-057")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [-1]}
	var handler := _handler(state, input)

	await _enter_zone_card(handler, 3)

	assert_array(handler.get_cards_under_top(state.players[0], 3)).is_empty()
	assert_int(state.players[0].hand.size()).is_equal(1)


func test_ebp05_035_counter_start_sends_under_cards_away_for_rage_minus_3() -> void:
	var maser := Real.instance("EBP05-057")
	var state := States.make_state({"p0": {"zone_cards": {3: Real.instance("EBP05-035")}},
		"p1": {"rage": 4}})
	state.players[0].add_card_under_zone(3, maser)
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [0]}
	var handler := _handler(state, input)

	await _phase_start(state, handler, CardEnums.GamePhase.COUNTER)

	assert_array(handler.get_cards_under_top(state.players[0], 3)).is_empty()
	assert_array(_ids(state.players[0].discard_pile)).is_equal([maser["id"]])
	assert_int(state.players[1].rage).is_equal(1)


func test_ebp05_035_counter_start_declined_keeps_everything() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Real.instance("EBP05-035")}},
		"p1": {"rage": 4}})
	state.players[0].add_card_under_zone(3, Real.instance("EBP05-057"))
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [1]}
	var handler := _handler(state, input)

	await _phase_start(state, handler, CardEnums.GamePhase.COUNTER)

	assert_int(handler.get_cards_under_top(state.players[0], 3).size()).is_equal(1)
	assert_int(state.players[1].rage).is_equal(4)


func test_ebp05_035_counter_start_with_nothing_under_asks_nothing() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Real.instance("EBP05-035")}},
		"p1": {"rage": 4}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _phase_start(state, handler, CardEnums.GamePhase.COUNTER)

	assert_int(input.count_calls("choose_option")).is_equal(0)
	assert_int(state.players[1].rage).is_equal(4)


# --- EBP05-036: Mechagodzilla(1993) — <Dominate> +5,000; own end start: its
# --- counter power 5,000 or more → destroy it (full CP: hunterdurbin/godzilla-sim-issue-tracker#65 row 6) ---


func test_ebp05_036_dominating_end_start_destroys_it() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Real.instance("EBP05-036")}}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 3)).is_equal(9000)

	await _phase_start(state, handler, CardEnums.GamePhase.END)

	assert_bool(state.players[0].zone_has_cards(3)).is_false()


func test_ebp05_036_below_5000_survives() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Real.instance("EBP05-036")}},
		"p1": {"monster_zone": 2}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 3)).is_equal(4000)

	await _phase_start(state, handler, CardEnums.GamePhase.END)

	assert_bool(state.players[0].zone_has_cards(3)).is_true()


func test_ebp05_036_other_increases_count_toward_5000() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#65 row 6: the full counter power, not just <Dominate>.
	var mecha := Real.instance("EBP05-036")
	var state := States.make_state({"p0": {"zone_cards": {3: mecha}}, "p1": {"monster_zone": 2}})
	var handler := _handler(state)
	handler.double_counter_power_for_turn(0, [3] as Array[int], Cards.battle(1, 0, "SRC"), 0)
	assert_int(_zone_cp(handler, 3)).is_equal(8000)

	await _phase_start(state, handler, CardEnums.GamePhase.END)

	assert_bool(state.players[0].zone_has_cards(3)).is_false()


func test_ebp05_036_opponents_end_phase_does_nothing() -> void:
	var state := States.make_state({"current_player_id": 1,
		"p0": {"zone_cards": {3: Real.instance("EBP05-036")}}})
	var handler := _handler(state)

	await _phase_start(state, handler, CardEnums.GamePhase.END)

	assert_bool(state.players[0].zone_has_cards(3)).is_true()


# --- EBP05-043: Ghidorah — <Revenge> may discard 1; if you do, return
# --- another green MINUS ZERO card from the discard pile ---


func _ebp05_043_destroyed(answers: Dictionary, hand: Array, discard: Array) -> Dictionary:
	var ghidorah := Real.instance("EBP05-043")
	var state := States.make_state({"p0": {"zone_cards": {2: ghidorah}, "hand": hand}})
	for card: Dictionary in discard:
		state.players[0].discard_pile.append(card)
	var input := ScriptedPlayerInput.new()
	input.answers = answers
	var handler := _handler(state, input)
	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.destroy_zones(state.players[0], [2] as Array[int]))
	return {"state": state, "input": input, "card": ghidorah}


func test_ebp05_043_revenge_discards_1_and_returns_a_green_minus_zero() -> void:
	var green_mz := _colored(Cards.battle(2, 2000, "GREEN-MZ", [CardEnums.CardTrait.MINUS_ZERO]), CardEnums.CardColor.GREEN)
	var red_mz := Cards.battle(2, 2000, "RED-MZ", [CardEnums.CardTrait.MINUS_ZERO])
	var green_plain := _colored(Cards.battle(2, 2000, "GREEN-PLAIN"), CardEnums.CardColor.GREEN)
	var r := await _ebp05_043_destroyed({}, [Cards.battle(1, 1000, "FODDER")], [green_mz, red_mz, green_plain])
	var state: GameState = r["state"]
	var input: ScriptedPlayerInput = r["input"]

	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(1)
	if picks.size() != 1:
		return
	# Itself (green MINUS ZERO, now in the discard pile) cannot be returned.
	assert_array(_ids(picks[0]["matching"])).is_equal(["GREEN-MZ"])
	assert_array(_ids(state.players[0].hand)).is_equal(["GREEN-MZ"])
	assert_array(_ids(state.players[0].discard_pile)).contains(["FODDER", r["card"]["id"]])


func test_ebp05_043_returns_the_aliens_trap() -> void:
	var r := await _ebp05_043_destroyed({}, [Cards.battle(1, 1000, "FODDER")], [Real.instance("EBP05-065")])
	var state: GameState = r["state"]

	assert_array(state.players[0].hand.map(CardUtils.base_id)).is_equal(["EBP05-065"])


func test_ebp05_043_declining_the_discard_returns_nothing() -> void:
	var green_mz := _colored(Cards.battle(2, 2000, "GREEN-MZ", [CardEnums.CardTrait.MINUS_ZERO]), CardEnums.CardColor.GREEN)
	var r := await _ebp05_043_destroyed({"select_hand_card": [-1]}, [Cards.battle(1, 1000, "FODDER")], [green_mz])
	var state: GameState = r["state"]
	var input: ScriptedPlayerInput = r["input"]

	assert_int(input.count_calls("search_cards")).is_equal(0)
	assert_array(_ids(state.players[0].hand)).is_equal(["FODDER"])


func test_ebp05_043_nothing_to_return_offers_only_skip() -> void:
	var r := await _ebp05_043_destroyed({"select_hand_card": [-1]}, [Cards.battle(1, 1000, "FODDER")],
			[Cards.battle(2, 2000, "RED-MZ", [CardEnums.CardTrait.MINUS_ZERO])])
	var state: GameState = r["state"]
	var input: ScriptedPlayerInput = r["input"]

	assert_array(input.calls_of("select_hand_card").map(func(c: Dictionary) -> Array: return c["valid"])).is_equal([[]])
	assert_array(_ids(state.players[0].hand)).is_equal(["FODDER"])


func test_ebp05_043_green_minus_zero_in_hand_can_be_discarded_and_returned() -> void:
	var green_mz := _colored(Cards.battle(2, 2000, "GREEN-MZ", [CardEnums.CardTrait.MINUS_ZERO]), CardEnums.CardColor.GREEN)
	var r := await _ebp05_043_destroyed({}, [green_mz], [])
	var state: GameState = r["state"]

	assert_array(_ids(state.players[0].hand)).is_equal(["GREEN-MZ"])


func test_ebp05_043_empty_hand_asks_nothing() -> void:
	var green_mz := _colored(Cards.battle(2, 2000, "GREEN-MZ", [CardEnums.CardTrait.MINUS_ZERO]), CardEnums.CardColor.GREEN)
	var r := await _ebp05_043_destroyed({}, [], [green_mz])
	var input: ScriptedPlayerInput = r["input"]

	assert_int(input.count_calls("select_hand_card")).is_equal(0)
	assert_int(input.count_calls("search_cards")).is_equal(0)


# --- EBP05-046: King Ghidorah(2026) — in zone 8, each time the opponent draws
# --- with a battle card effect: +1 Rage per card drawn ---


func test_ebp05_046_opponent_battle_card_draw_gains_rage_per_card() -> void:
	var state := States.make_state({"p0": {"zone_cards": {7: Real.instance("EBP05-046")}},
		"p1": {"main_deck": _deck(4)}})
	var handler := _handler(state)

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP-DRAWER"),
			func() -> void: handler.draw_cards(1, 2))

	assert_int(state.players[1].hand.size()).is_equal(2)
	assert_int(state.players[0].rage).is_equal(2)


func test_ebp05_046_judges_the_controller_card_not_the_resolving_ability() -> void:
	# p1's strategy ability resolves, but the draw is p1's battle card code
	# nested in it: the source_card_type gate judges the battle card
	# (hunterdurbin/godzilla-sim-issue-tracker#146).
	var state := States.make_state({"p0": {"zone_cards": {7: Real.instance("EBP05-046")}},
		"p1": {"main_deck": _deck(4)}})
	var handler := _handler(state)

	await _as_effect_of(handler, 1, Cards.strategy(1, "OPP-STR"), func() -> void:
		await States.as_card_code_of(handler, 1, func() -> void: handler.draw_cards(1, 1),
				Cards.battle(1, 1000, "OPP-DRAWER")))

	assert_int(state.players[0].rage).is_equal(1)


func test_ebp05_046_judges_an_opponents_hook_outside_run_effect() -> void:
	var state := States.make_state({"p0": {"zone_cards": {7: Real.instance("EBP05-046")}},
		"p1": {"main_deck": _deck(4)}})
	var handler := _handler(state)

	await States.as_card_code_of(handler, 1, func() -> void: handler.draw_cards(1, 1),
			Cards.battle(1, 1000, "OPP-DRAWER"))
	await handler.check_timing.resolve()

	assert_int(state.players[0].rage).is_equal(1)


func test_ebp05_046_strategy_card_draw_does_not_trigger() -> void:
	var state := States.make_state({"p0": {"zone_cards": {7: Real.instance("EBP05-046")}},
		"p1": {"main_deck": _deck(4)}})
	var handler := _handler(state)

	await _as_effect_of(handler, 1, Cards.strategy(1, "OPP-STR"),
			func() -> void: handler.draw_cards(1, 2))

	assert_int(state.players[0].rage).is_equal(0)


func test_ebp05_046_outside_zone_8_does_not_trigger() -> void:
	var state := States.make_state({"p0": {"zone_cards": {6: Real.instance("EBP05-046")}},
		"p1": {"main_deck": _deck(4)}})
	var handler := _handler(state)

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP-DRAWER"),
			func() -> void: handler.draw_cards(1, 2))

	assert_int(state.players[0].rage).is_equal(0)


func test_ebp05_046_draw_outside_zone_8_puts_nothing_in_standby() -> void:
	# Zone 8 and the battle card source are the trigger condition.
	var state := States.make_state({"p0": {"zone_cards": {6: Real.instance("EBP05-046")}},
		"p1": {"main_deck": _deck(4)}})
	var handler := _handler(state)

	await handler.check_timing.run_effect(1, Cards.battle(1, 1000, "OPP-DRAWER"),
			func() -> void: handler.draw_cards(1, 2))

	assert_bool(handler.check_timing.has_pending()).is_false()


func test_ebp05_046_leaving_zone_8_before_it_resolves_still_gains() -> void:
	# 10.6.7: an ability in standby resolves even after its card moved.
	var state := States.make_state({"p0": {"zone_cards": {7: Real.instance("EBP05-046")}},
		"p1": {"main_deck": _deck(4)}})
	var handler := _handler(state)

	await handler.check_timing.run_effect(1, Cards.battle(1, 1000, "OPP-DRAWER"),
			func() -> void: handler.draw_cards(1, 2))
	handler.move_zone_stack(state.players[0], 7, 5)
	await handler.check_timing.resolve()

	assert_int(state.players[0].rage).is_equal(2)


func test_ebp05_046_own_draw_does_not_trigger() -> void:
	var state := States.make_state({"p0": {"zone_cards": {7: Real.instance("EBP05-046")},
		"main_deck": _deck(4)}})
	var handler := _handler(state)

	await _as_effect_of(handler, 0, Cards.battle(1, 1000, "OWN-DRAWER"),
			func() -> void: handler.draw_cards(0, 2))

	assert_int(state.players[0].rage).is_equal(0)


func test_ebp05_046_counts_the_cards_actually_drawn() -> void:
	var state := States.make_state({"p0": {"zone_cards": {7: Real.instance("EBP05-046")}},
		"p1": {"main_deck": _deck(1)}})
	var handler := _handler(state)

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP-DRAWER"),
			func() -> void: handler.draw_cards(1, 2))

	assert_int(state.players[0].rage).is_equal(1)


func test_ebp05_046_real_draw_2_discard_2_battle_card_gains_2() -> void:
	# The card's own example: "if they draw 2 and discard 2, increase <Rage>
	# by 2" — EBP02-037's <Enter> draws through the primitive.
	var state := States.make_state({"current_player_id": 1,
		"p0": {"zone_cards": {7: Real.instance("EBP05-046")}},
		"p1": {"zone_cards": {3: Real.instance("EBP02-037")}, "main_deck": _deck(4)}})
	var handler := _handler(state)

	await _enter_zone_card(handler, 3, 1)

	assert_int(state.players[1].discard_pile.size()).is_equal(2)
	assert_int(state.players[0].rage).is_equal(2)


func test_ebp05_046_real_strategy_draw_does_not_trigger() -> void:
	# EBP01-032 Heat Ray Charge is a strategy card.
	var state := States.make_state({"current_player_id": 1,
		"p0": {"zone_cards": {7: Real.instance("EBP05-046")}},
		"p1": {"main_deck": _deck(4)}})
	var handler := _handler(state)
	var charge := Real.instance("EBP01-032")

	handler.play_strategy_from_effect(1, charge)
	await handler.check_timing.resolve()

	assert_int(state.players[1].hand.size()).is_equal(2)
	assert_int(state.players[0].rage).is_equal(0)


# --- EBP05-047: Godzilla(1991) — 7+ cards under your monster card: +10,000 ---


func test_ebp05_047_seven_cards_under_the_monster_adds_10000() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Real.instance("EBP05-047")}}})
	var handler := _handler(state)
	var under: Array[Dictionary] = []
	for i in range(6):
		under.append(Cards.battle(1, 1000, "U%d" % i))
	state.players[0].add_cards_under_monster(under)
	assert_int(_zone_cp(handler, 3)).is_equal(6000)

	state.players[0].add_cards_under_monster([Cards.battle(1, 1000, "U6")] as Array[Dictionary])

	assert_int(_zone_cp(handler, 3)).is_equal(16000)


# --- EBP05-048: G Ghidorah — −2 rank played on top of your Godzilla or
# --- MINUS ZERO battle card; a Godzilla battle card under it: +5,000 ---


func test_ebp05_048_stacks_at_minus_2_on_godzilla_or_minus_zero() -> void:
	var g := Real.instance("EBP05-048")
	var state := States.make_state({"p0": {"hand": [g], "zone_cards": {
		2: Cards.battle(5, 3000, "GZ", [CardEnums.CardTrait.GODZILLA]),
		3: Cards.battle(5, 3000, "MZ", [CardEnums.CardTrait.MINUS_ZERO]),
		4: Cards.battle(5, 3000, "PLAIN")}}})
	var handler := _handler(state)

	for zone_idx in [2, 3]:
		assert_bool(handler.queries.should_stack_on_play(0, g, zone_idx)).is_true()
		assert_int(handler.queries.get_zone_play_rank_modifier(0, g, zone_idx)).is_equal(-2)
	assert_bool(handler.queries.should_stack_on_play(0, g, 4)).is_false()
	assert_int(handler.queries.get_zone_play_rank_modifier(0, g, 4)).is_equal(0)
	assert_bool(handler.queries.should_stack_on_play(0, g, 5)).is_false()


func test_ebp05_048_godzilla_battle_card_under_it_adds_5000() -> void:
	var state := States.make_state({"p0": {"zone_cards": {
		2: Cards.battle(5, 3000, "GZ", [CardEnums.CardTrait.GODZILLA]),
		3: Cards.battle(5, 3000, "MZ", [CardEnums.CardTrait.MINUS_ZERO])}}})
	state.players[0].push_zone_card(2, Real.instance("EBP05-048"))
	state.players[0].push_zone_card(3, Real.instance("EBP05-048", 1))
	var handler := _handler(state)

	assert_int(_zone_cp(handler, 2)).is_equal(14000)
	assert_int(_zone_cp(handler, 3)).is_equal(9000)


# --- EBP05-050: Godzilla(2026) — +5,000 per 「Heat Ray」 you have in play;
# --- <Dominate> 5+ MINUS ZERO in the discard pile: −2 rank from hand ---


func test_ebp05_050_gains_5000_per_heat_ray_in_play() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Real.instance("EBP05-050")},
		"strategy_zones": [Real.instance("EBP05-066"), Real.instance("EBP05-066", 1)]},
		"p1": {"strategy_zones": [Real.instance("EBP05-066", 2)]}})
	var handler := _handler(state)

	assert_int(_zone_cp(handler, 3)).is_equal(20000)


func _ebp05_050_hand_state(minus_zero_count: int, opp_zone: int) -> GameState:
	var g := Real.instance("EBP05-050")
	var state := States.make_state({"p0": {"hand": [g], "monster_zone": 2},
		"p1": {"monster_zone": opp_zone}})
	for i in range(minus_zero_count):
		state.players[0].discard_pile.append(Cards.battle(1, 1000, "MZ%d" % i, [CardEnums.CardTrait.MINUS_ZERO]))
	return state


func test_ebp05_050_dominate_with_5_minus_zero_reduces_rank_by_2() -> void:
	var state := _ebp05_050_hand_state(5, 2)
	var handler := _handler(state)

	assert_int(handler.queries.get_play_rank_modifier(0, state.players[0].hand[0])).is_equal(-2)


func test_ebp05_050_counts_the_aliens_trap() -> void:
	var state := _ebp05_050_hand_state(4, 2)
	state.players[0].discard_pile.append(Real.instance("EBP05-065"))

	assert_int(_handler(state).queries.get_play_rank_modifier(0, state.players[0].hand[0])).is_equal(-2)


func test_ebp05_050_no_reduction_with_4_minus_zero_or_without_dominate() -> void:
	var four := _ebp05_050_hand_state(4, 2)
	assert_int(_handler(four).queries.get_play_rank_modifier(0, four.players[0].hand[0])).is_equal(0)
	var behind := _ebp05_050_hand_state(5, 3)
	assert_int(_handler(behind).queries.get_play_rank_modifier(0, behind.players[0].hand[0])).is_equal(0)


# --- Engine: EffectHandler.draw_cards ---


func test_draw_cards_draws_and_reports_the_drawn_cards() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(3)}})
	var handler := _handler(state)

	var drawn := handler.draw_cards(0, 2)

	assert_array(_ids(drawn)).is_equal(["D0", "D1"])
	assert_array(_ids(state.players[0].hand)).is_equal(["D0", "D1"])


func test_draw_cards_emits_cards_drawn() -> void:
	var state := States.make_state({"p0": {"main_deck": _deck(3)}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var events: GameEvents = session["events"]
	var seen: Array = []
	events.cards_drawn.connect(func(pid: int, n: int) -> void: seen.append([pid, n]))

	handler.draw_cards(0, 2)

	assert_array(seen).is_equal([[0, 2]])


func test_draw_cards_blocked_in_the_end_phase_by_ebp04_030() -> void:
	# Q518: "Does this also prevent the standard End Phase action of drawing
	# up to 5 cards? A: Yes, it does." — effect draws in the end phase too.
	var state := States.make_state({"p0": {"main_deck": _deck(3)},
		"p1": {"zone_cards": {3: Real.instance("EBP04-030")}}})
	var handler := _handler(state)
	state.current_phase = CardEnums.GamePhase.END

	assert_array(handler.draw_cards(0, 1)).is_empty()
	assert_array(state.players[0].hand).is_empty()

	state.current_phase = CardEnums.GamePhase.MAIN
	assert_int(handler.draw_cards(0, 1).size()).is_equal(1)


func test_once_per_turn_filter_is_declared_on_automatic_methods_only() -> void:
	# TriggerGate honours "once_per_turn" on every automatic method
	# (TriggerEvent.AUTOMATIC_KEYS), never on a query virtual.
	var offenders: Array[String] = []
	var root := "res://scripts/effects"
	for set_dir in DirAccess.get_directories_at(root):
		for file in DirAccess.get_files_at("%s/%s" % [root, set_dir]):
			if not file.ends_with(".gd"):
				continue
			var path := "%s/%s/%s" % [root, set_dir, file]
			var declarations := EffectRegistry.declared_abilities(load(path) as Script)
			for method: String in declarations:
				for ability: Dictionary in declarations[method]:
					if ability.get("once_per_turn", false) and not TriggerEvent.is_automatic(method):
						offenders.append("%s:%s" % [file, method])
	assert_array(offenders).is_empty()
