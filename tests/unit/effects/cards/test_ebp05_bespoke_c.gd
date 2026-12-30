extends GdUnitTestSuite

## Tier C bespoke tests for the EBP05 battle and strategy cards scripted by
## hunterdurbin/godzilla-sim-issue-tracker#57 (classification.md § EBP05);
## the monster cards live in test_ebp05_bespoke_b.gd.
## No official EBP05 rulings exist yet (qa.txt / qa-ja.txt have none).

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


# --- EBP05-023: Mothra(larva)(1964) — red Godzilla / red Rodan battle cards
# --- from your hand are played with their rank reduced by 1 ---


func test_ebp05_023_reduces_red_godzilla_and_rodan_from_hand() -> void:
	var red_gz := Cards.battle(5, 5000, "RED-GZ", [CardEnums.CardTrait.GODZILLA])
	var red_rodan := Cards.battle(5, 5000, "RED-RODAN", [CardEnums.CardTrait.RODAN])
	var blue_gz := _colored(Cards.battle(5, 5000, "BLUE-GZ", [CardEnums.CardTrait.GODZILLA]), CardEnums.CardColor.BLUE)
	var red_other := Cards.battle(5, 5000, "RED-OTHER", [CardEnums.CardTrait.MOTHRA])
	var state := States.make_state({
		"p0": {"zone_cards": {1: Real.instance("EBP05-023")}, "hand": [red_gz, red_rodan, blue_gz, red_other]},
		"p1": {"monster_zone": 4},
	})
	var session := States.make_session(state)
	var rules: RulesEngine = session["rules"]

	assert_array(rules.get_playable_battle_cards(state.players[0], state.players[1])).is_equal([0, 1])


func test_ebp05_023_off_the_field_reduces_nothing() -> void:
	var state := States.make_state({
		"p0": {"hand": [Cards.battle(5, 5000, "RED-GZ", [CardEnums.CardTrait.GODZILLA])]},
		"p1": {"monster_zone": 4},
	})
	state.players[0].discard_pile.append(Real.instance("EBP05-023"))
	var rules: RulesEngine = States.make_session(state)["rules"]

	assert_array(rules.get_playable_battle_cards(state.players[0], state.players[1])).is_empty()


# --- EBP05-024: Anguirus(1972) — each time you play a Godzilla battle card,
# --- look at the top 3, keep any on top in any order, discard the rest ---


func test_ebp05_024_playing_a_godzilla_battle_card_arranges_the_top_3() -> void:
	var gz := Cards.battle(2, 2000, "GZ", [CardEnums.CardTrait.GODZILLA])
	var deck := [Cards.battle(1, 1000, "T1"), Cards.battle(1, 1000, "T2"),
		Cards.battle(1, 1000, "T3"), Cards.battle(1, 1000, "T4")]
	var state := States.make_state({"p0": {"zone_cards": {1: Real.instance("EBP05-024")},
		"hand": [gz, Cards.battle(2, 2000, "PLAIN")], "main_deck": deck}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	handler.play_battle_card_from_hand(0, state.players[0].hand[1], 3)
	await handler.check_timing.resolve()
	assert_int(input.count_calls("arrange_deck")).is_equal(0)

	handler.play_battle_card_from_hand(0, gz, 4)
	await handler.check_timing.resolve()
	var looks := input.calls_of("arrange_deck")
	assert_int(looks.size()).is_equal(1)
	if looks.size() != 1:
		return
	assert_array(_ids(looks[0]["cards"])).is_equal(["T1", "T2", "T3"])


func test_ebp05_024_opponent_playing_godzilla_does_not_trigger() -> void:
	var state := States.make_state({"current_player_id": 1,
		"p0": {"zone_cards": {1: Real.instance("EBP05-024")}, "main_deck": [Cards.battle(1, 1000, "T1")]},
		"p1": {"hand": [Cards.battle(2, 2000, "GZ", [CardEnums.CardTrait.GODZILLA])]}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	handler.play_battle_card_from_hand(1, state.players[1].hand[0], 3)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("arrange_deck")).is_equal(0)


# --- EBP05-025: Godzilla(1972) — own counter start: may mill 1; a <Step 2>
# --- card goes under this card; a card under it: +5000 CP ---


func test_ebp05_025_milled_step_2_card_goes_under_it_for_5000() -> void:
	var step2 := Cards.battle(3, 3000, "STEP2", [], 2)
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-025")}, "main_deck": [step2]}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 2)).is_equal(3000)

	await _phase_start(state, handler, CardEnums.GamePhase.COUNTER)

	assert_array(_ids(handler.get_cards_under_top(state.players[0], 2))).is_equal(["STEP2"])
	assert_array(state.players[0].discard_pile).is_empty()
	assert_int(_zone_cp(handler, 2)).is_equal(8000)


func test_ebp05_025_other_milled_card_stays_in_discard() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-025")},
		"main_deck": [Cards.battle(3, 3000, "STEP1", [], 1)]}})
	var handler := _handler(state)

	await _phase_start(state, handler, CardEnums.GamePhase.COUNTER)

	assert_array(_ids(state.players[0].discard_pile)).is_equal(["STEP1"])
	assert_array(handler.get_cards_under_top(state.players[0], 2)).is_empty()


func test_ebp05_025_declining_mills_nothing() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-025")},
		"main_deck": [Cards.battle(3, 3000, "STEP2", [], 2)]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [1]}
	var handler := _handler(state, input)

	await _phase_start(state, handler, CardEnums.GamePhase.COUNTER)

	assert_int(state.players[0].main_deck.size()).is_equal(1)


# --- EBP05-028: Godzilla & Rodan(1965) — Awakening 6 +3000, Dominate +3000 ---


func test_ebp05_028_awakening_and_dominate_bonuses() -> void:
	var state := States.make_state({"p0": {"zone_cards": {0: Real.instance("EBP05-028")}, "monster_zone": 5},
		"p1": {"monster_zone": 6}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 0)).is_equal(3000)
	state.players[0].monster_zone = 6
	assert_int(_zone_cp(handler, 0)).is_equal(9000)
	state.players[1].monster_zone = 7
	assert_int(_zone_cp(handler, 0)).is_equal(6000)


# --- EBP05-030: Godzilla(2023) — empty hand +10000 CP; destroyed → deck
# --- bottom instead; <Dominate> play from hand with rank -1 ---


func test_ebp05_030_empty_hand_bonus_and_deck_bottom_replacement() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-030")},
		"hand": [Cards.battle(1, 1000, "H")], "main_deck": [Cards.battle(1, 1000, "DECK")]}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 2)).is_equal(6000)
	state.players[0].hand.clear()
	assert_int(_zone_cp(handler, 2)).is_equal(16000)

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.destroy_zones(state.players[0], [2] as Array[int]))

	assert_bool(state.players[0].zone_has_cards(2)).is_false()
	assert_array(state.players[0].discard_pile).is_empty()
	assert_str(CardUtils.base_id(state.players[0].main_deck.back())).is_equal("EBP05-030")


func test_ebp05_030_dominate_plays_it_at_rank_6() -> void:
	var gz := Real.instance("EBP05-030")
	var state := States.make_state({"p0": {"hand": [gz], "monster_zone": 6}, "p1": {"monster_zone": 6}})
	var session := States.make_session(state)
	var rules: RulesEngine = session["rules"]
	assert_array(rules.get_playable_battle_cards(state.players[0], state.players[1])).is_equal([0])
	# Not dominating (5 behind 6): rank 7 does not fit under zone 6.
	state.players[0].monster_zone = 5
	assert_array(rules.get_playable_battle_cards(state.players[0], state.players[1])).is_empty()


# --- EBP05-031: Baby Godzilla — Little Godzilla battle cards from hand may
# --- be played on top of it, ignoring their rank ---


func test_ebp05_031_little_godzilla_stacks_on_it_ignoring_rank() -> void:
	var baby := Real.instance("EBP05-031")
	var little := Real.instance("EBP05-033")  # rank 4
	var state := States.make_state({"p0": {"zone_cards": {1: baby}, "hand": [little]},
		"p1": {"monster_zone": 1}})
	var session := States.make_session(state)
	var rules: RulesEngine = session["rules"]

	assert_array(rules.get_playable_battle_cards(state.players[0], state.players[1])).is_equal([0])
	assert_array(rules.get_valid_zones_for_card(little, state.players[0], state.players[1])).is_equal([1])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 1}, state)
	await session["effect_handler"].check_timing.resolve()

	assert_dict(state.players[0].get_zone_top_card(1)).is_same(little)
	# Zone stacks list the top card first.
	assert_array(_ids(state.players[0].get_zone_stack(1))).is_equal([str(little["id"]), str(baby["id"])])
	assert_array(state.players[0].discard_pile).is_empty()


func test_ebp05_031_other_cards_still_pay_their_rank() -> void:
	var state := States.make_state({"p0": {"zone_cards": {1: Real.instance("EBP05-031")},
		"hand": [Cards.battle(4, 3000, "OTHER")]}, "p1": {"monster_zone": 1}})
	var rules: RulesEngine = States.make_session(state)["rules"]
	assert_array(rules.get_playable_battle_cards(state.players[0], state.players[1])).is_empty()


# --- EBP05-032: Rodan(1993) — <Enter> Baby/Little/Jr. battle card in your
# --- zones: opponent's Rage -1 ---


func test_ebp05_032_lowers_opponent_rage_with_godzilla_offspring_in_zones() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-032")}}, "p1": {"rage": 2}})
	var handler := _handler(state)
	await _enter_zone_card(handler, 2)
	assert_int(state.players[1].rage).is_equal(2)

	state.players[0].push_zone_card(4, Cards.battle(2, 1000, "BABY", [CardEnums.CardTrait.BABY_GODZILLA]))
	await _enter_zone_card(handler, 2)
	assert_int(state.players[1].rage).is_equal(1)


# --- EBP05-033: Little Godzilla — <Evolution7> <《Godzilla Jr.》> ---


func test_ebp05_033_evolves_into_godzilla_jr_at_main_start() -> void:
	var jr := Real.instance("EBP05-039")
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-033")}, "main_deck": [jr]}})
	var handler := _handler(state)

	await _phase_start(state, handler, CardEnums.GamePhase.MAIN)

	assert_dict(state.players[0].get_zone_top_card(2)).is_same(jr)
	assert_int(state.players[0].get_zone_stack(2).size()).is_equal(2)


# --- EBP05-034: Destoroyah Aggregate Form — destroyed by the opponent's
# --- effect: search the deck for up to 1 copy, play it in zones 1-5 ---


func test_ebp05_034_destroyed_by_opponent_effect_plays_a_copy_from_deck() -> void:
	var copy := Real.instance("EBP05-034", 1)
	var state := States.make_state({"p0": {"zone_cards": {6: Real.instance("EBP05-034")},
		"main_deck": [Cards.battle(1, 1000, "OTHER"), copy]}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.destroy_zones(state.players[0], [6] as Array[int]))

	var zones := input.calls_of("select_zone")
	assert_int(zones.size()).is_equal(1)
	if zones.size() != 1:
		return
	assert_array(zones[0]["valid"]).is_equal([1, 2, 3, 4])
	assert_dict(state.players[0].get_zone_top_card(1)).is_same(copy)
	assert_array(_ids(state.players[0].main_deck)).is_equal(["OTHER"])


## Q800 "Q: Does “same card” mean cards with the same card name? A: No. “Same
## card” refers to cards with the same card number.": the other Destoroyah
## Aggregate Forms share the name, not the number.
func test_ebp05_034_finds_the_same_card_number_only_q800() -> void:
	var same_name := Real.instance("EBP01-049")
	assert_str(same_name["name"]).is_equal(Real.instance("EBP05-034")["name"])
	var state := States.make_state({"p0": {"zone_cards": {6: Real.instance("EBP05-034")},
		"main_deck": [same_name, Real.instance("EBP05-034", 1)]}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.destroy_zones(state.players[0], [6] as Array[int]))

	assert_array(input.calls_of("search_cards").map(func(c: Dictionary) -> Array:
		return c["matching"].map(CardUtils.base_id))).is_equal([["EBP05-034"]])


func _count_deck_shuffles(handler: EffectHandler) -> Array[int]:
	var n: Array[int] = [0]
	handler.events.card_flight.connect(func(flight: Dictionary) -> void:
		if flight[CardFlight.KEY_CAUSE] == CardFlight.CAUSE_DECK_SHUFFLE:
			n[0] += 1)
	return n


func test_ebp05_034_shuffles_the_deck_when_a_copy_is_found() -> void:
	var state := States.make_state({"p0": {"zone_cards": {6: Real.instance("EBP05-034")},
		"main_deck": [Cards.battle(1, 1000, "OTHER"), Real.instance("EBP05-034", 1)]}})
	var handler := _handler(state, ScriptedPlayerInput.new())
	var shuffles := _count_deck_shuffles(handler)
	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.destroy_zones(state.players[0], [6] as Array[int]))
	assert_int(shuffles[0]).is_equal(1)


func test_ebp05_034_shuffles_the_deck_when_no_copy_is_left_q799() -> void:
	var state := States.make_state({"p0": {"zone_cards": {6: Real.instance("EBP05-034")},
		"main_deck": [Cards.battle(1, 1000, "OTHER")]}})
	var handler := _handler(state, ScriptedPlayerInput.new())
	var shuffles := _count_deck_shuffles(handler)
	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.destroy_zones(state.players[0], [6] as Array[int]))
	assert_int(shuffles[0]).is_equal(1)
	assert_int(state.players[0].main_deck.size()).is_equal(1)


func test_ebp05_034_own_effect_or_crush_does_not_trigger() -> void:
	var state := States.make_state({"p0": {"zone_cards": {6: Real.instance("EBP05-034")},
		"main_deck": [Real.instance("EBP05-034", 1)]}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _as_effect_of(handler, 0, Cards.battle(1, 1000, "MINE"),
			func() -> void: await handler.destroy_zones(state.players[0], [6] as Array[int]))

	assert_int(input.count_calls("search_cards")).is_equal(0)
	assert_int(state.players[0].main_deck.size()).is_equal(1)

	state.players[0].push_zone_card(1, Real.instance("EBP05-034", 2))
	handler.advance_monster_to_zone(0, 2)  # crushes zone 2
	await handler.check_timing.resolve()
	assert_int(input.count_calls("search_cards")).is_equal(0)


# --- EBP05-037: Destoroyah Flying Form — another Destoroyah battle card in
# --- your zones: +3000 CP ---


func test_ebp05_037_another_destoroyah_boosts_it() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-037")}}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 2)).is_equal(5000)
	state.players[0].push_zone_card(4, Cards.battle(4, 3000, "DEST", [CardEnums.CardTrait.DESTOROYAH]))
	assert_int(_zone_cp(handler, 2)).is_equal(8000)


# --- EBP05-038: Fire Rodan — discarded by the opponent's effect with their
# --- monster in zones 4-8: may play it; Baby/Little/Jr. in discard: +5000 ---


func test_ebp05_038_opponent_discard_lets_it_be_played() -> void:
	var rodan := Real.instance("EBP05-038")
	var state := States.make_state({"p0": {"hand": [rodan]}, "p1": {"monster_zone": 4}})
	var handler := _handler(state)

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.discard_hand_to(0, 0))

	assert_int(state.players[0].get_battle_card_zone_indices().size()).is_equal(1)


func test_ebp05_038_opponent_monster_below_zone_4_keeps_it_discarded() -> void:
	var state := States.make_state({"p0": {"hand": [Real.instance("EBP05-038")]}, "p1": {"monster_zone": 3}})
	var handler := _handler(state)

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.discard_hand_to(0, 0))

	assert_array(state.players[0].get_battle_card_zone_indices()).is_empty()
	assert_int(state.players[0].discard_pile.size()).is_equal(1)


func test_ebp05_038_godzilla_offspring_in_discard_adds_5000() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-038")}}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 2)).is_equal(4000)
	state.players[0].discard_pile.append(Cards.battle(7, 5000, "JR", [CardEnums.CardTrait.GODZILLA_JR]))
	assert_int(_zone_cp(handler, 2)).is_equal(9000)


# --- EBP05-039: Godzilla Jr. — opponent has no strategy in play: +5000 CP;
# --- <Enter> destroy 1 opponent strategy, all of them with a card under it ---


func test_ebp05_039_enter_destroys_one_strategy() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-039")}},
		"p1": {"strategy_zones": [Cards.strategy(1, "S1"), Cards.strategy(1, "S2")]}})
	var handler := _handler(state)
	await _enter_zone_card(handler, 2)
	assert_int(state.players[1].count_strategies_in_play()).is_equal(1)


func test_ebp05_039_with_a_card_under_it_destroys_all_strategies() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-033")}},
		"p1": {"strategy_zones": [Cards.strategy(1, "S1"), Cards.strategy(1, "S2")]}})
	state.players[0].push_zone_card(2, Real.instance("EBP05-039"))
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)
	await _enter_zone_card(handler, 2)
	assert_int(state.players[1].count_strategies_in_play()).is_equal(0)
	assert_int(input.count_calls("select_strategy")).is_equal(0)


func test_ebp05_039_bonus_while_opponent_has_no_strategy() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-039")}}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 2)).is_equal(10000)
	state.players[1].strategy_zones[0] = Cards.strategy(1, "S1")
	assert_int(_zone_cp(handler, 2)).is_equal(5000)


# --- EBP05-040: Destoroyah Perfect Form — Awakening 6: the opponent's
# --- monster card effects cannot destroy it; Awakening 8: no opponent effect ---


func _ebp05_040_survives(monster_zone: int, source: Dictionary) -> bool:
	var state := States.make_state({"p0": {"zone_cards": {0: Real.instance("EBP05-040")}, "monster_zone": monster_zone}})
	var handler := _handler(state)
	await _as_effect_of(handler, 1, source,
			func() -> void: await handler.destroy_zones(state.players[0], [0] as Array[int]))
	return state.players[0].zone_has_cards(0)


func test_ebp05_040_awakening_protection() -> void:
	var opp_monster := Cards.monster(3, 20000, [], "OPP-MON")
	var opp_battle := Cards.battle(3, 3000, "OPP-BTL")
	assert_bool(await _ebp05_040_survives(5, opp_monster)).is_false()
	assert_bool(await _ebp05_040_survives(6, opp_monster)).is_true()
	assert_bool(await _ebp05_040_survives(6, opp_battle)).is_false()
	assert_bool(await _ebp05_040_survives(8, opp_battle)).is_true()


# --- EBP05-041: MOTHER — Awakening 4: adjacent green battle cards +3000 ---


func test_ebp05_041_awakening_4_boosts_adjacent_green_battle_cards() -> void:
	var green := _colored(Cards.battle(2, 2000, "GREEN"), CardEnums.CardColor.GREEN)
	var far_green := _colored(Cards.battle(2, 2000, "FAR"), CardEnums.CardColor.GREEN)
	var state := States.make_state({"p0": {"monster_zone": 3, "zone_cards": {
		0: Real.instance("EBP05-041"), 1: green, 4: far_green}}})
	var handler := _handler(state)
	assert_array(handler.queries.get_zone_cp_modifiers(0)).is_equal([0, 0, 0, 0, 0, 0, 0, 0])
	state.players[0].monster_zone = 4
	assert_array(handler.queries.get_zone_cp_modifiers(0)).is_equal([0, 3000, 0, 0, 0, 0, 0, 0])


func test_ebp05_041_in_zone_8_boosts_green_battle_card_in_opponents_zone_8() -> void:
	# 4.4.5.2: your zone 8 and your opponent's zone 8 are adjacent. MOTHER
	# reads "All green battle cards", so the opponent's count too.
	var own_green := _colored(Cards.battle(2, 2000, "OWN-GREEN"), CardEnums.CardColor.GREEN)
	var opp_green := _colored(Cards.battle(2, 2000, "OPP-GREEN"), CardEnums.CardColor.GREEN)
	var opp_red := _colored(Cards.battle(2, 2000, "OPP-RED"), CardEnums.CardColor.RED)
	var state := States.make_state({
		"p0": {"monster_zone": 4, "zone_cards": {7: Real.instance("EBP05-041"), 6: own_green}},
		"p1": {"zone_cards": {7: opp_green, 6: _colored(Cards.battle(2, 2000, "OPP-7"), CardEnums.CardColor.GREEN)}},
	})
	var handler := _handler(state)
	assert_array(handler.queries.get_zone_cp_modifiers(0)).is_equal([0, 0, 0, 0, 0, 0, 3000, 0])
	assert_array(handler.queries.get_zone_cp_modifiers(1)).is_equal([0, 0, 0, 0, 0, 0, 0, 3000])
	# Not green: no boost.
	state.players[1].clear_zone(7)
	state.players[1].push_zone_card(7, opp_red)
	assert_array(handler.queries.get_zone_cp_modifiers(1)).is_equal([0, 0, 0, 0, 0, 0, 0, 0])


# --- EBP05-042: KIDS — <Revenge> return another 23rd century battle card;
# --- <Dominate> +3000 CP ---


func test_ebp05_042_revenge_returns_another_23rd_century_battle_card() -> void:
	var other := Cards.battle(1, 0, "MOTHER", [CardEnums.CardTrait.TWENTY_THIRD_CENTURY])
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-042")}}})
	state.players[0].discard_pile.append(other)
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.destroy_zones(state.players[0], [2] as Array[int]))

	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(1)
	if picks.size() != 1:
		return
	assert_array(_ids(picks[0]["matching"])).is_equal(["MOTHER"])
	assert_array(_ids(state.players[0].hand)).is_equal(["MOTHER"])


func test_ebp05_042_dominate_bonus() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-042")}, "monster_zone": 2},
		"p1": {"monster_zone": 2}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 2)).is_equal(3000)
	state.players[1].monster_zone = 3
	assert_int(_zone_cp(handler, 2)).is_equal(0)


# --- EBP05-044: Godzilla Tower — cannot be moved; +3000 in the opponent
# --- monster's column; <Your Turn> adds the nearest opponent battle card's
# --- counter power in its column ---


func test_ebp05_044_cannot_be_moved() -> void:
	var tower := Real.instance("EBP05-044")
	var state := States.make_state({"p0": {"zone_cards": {2: tower, 4: Cards.battle(1, 1000, "OTHER")}}})
	var handler := _handler(state)

	handler.move_zone_stack(state.players[0], 2, 3)
	handler.swap_zones(state.players[0], 2, 4)
	handler.move_zone_card_under_zone(state.players[0], 2, 4)

	assert_dict(state.players[0].get_zone_top_card(2)).is_same(tower)
	assert_str(str(state.players[0].get_zone_top_card(4).get("id"))).is_equal("OTHER")
	assert_bool(state.players[0].zone_has_cards(3)).is_false()


func test_ebp05_044_same_column_as_opponent_monster_gains_3000() -> void:
	# Own zone 3 (idx 2) faces the opponent's zones 3 and 8 (idx 2, 7).
	var state := States.make_state({"current_player_id": 1,
		"p0": {"zone_cards": {2: Real.instance("EBP05-044")}}, "p1": {"monster_zone": 8}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 2)).is_equal(3000)
	state.players[1].monster_zone = 7
	assert_int(_zone_cp(handler, 2)).is_equal(0)


func test_ebp05_044_your_turn_adds_the_nearest_opposing_battle_card() -> void:
	# Opponent zone 8 (front row) is nearer than opponent zone 3.
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-044")}},
		"p1": {"monster_zone": 1, "zone_cards": {2: Cards.battle(2, 2000, "BACK"), 7: Cards.battle(5, 7000, "FRONT")}}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 2)).is_equal(7000)
	state.players[1].zones[7] = []
	assert_int(_zone_cp(handler, 2)).is_equal(2000)
	state.current_player_id = 1
	assert_int(_zone_cp(handler, 2)).is_equal(0)


# --- EBP05-045: Gigan(1972) — Godzilla Tower in your zones: +3000;
# --- <Opponent's Turn> opponent with no strategy in play cannot play
# --- strategy cards of original rank = this card's zone number ---


func test_ebp05_045_godzilla_tower_bonus() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-045")}}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 2)).is_equal(3000)
	state.players[0].push_zone_card(4, Real.instance("EBP05-044"))
	assert_int(_zone_cp(handler, 2)).is_equal(6000)


func test_ebp05_045_blocks_opponent_strategy_of_its_zone_rank() -> void:
	# Gigan in zone 3: rank-3 strategies are blocked, rank-2 ones are not.
	var state := States.make_state({"current_player_id": 1,
		"p0": {"zone_cards": {2: Real.instance("EBP05-045")}},
		"p1": {"monster_zone": 5, "hand": [Cards.strategy(3, "R3"), Cards.strategy(2, "R2")]}})
	var rules: RulesEngine = States.make_session(state)["rules"]
	assert_array(rules.get_playable_strategy_cards(state.players[1])).is_equal([1])

	# With a strategy card already in play the lock is off.
	state.players[1].strategy_zones[0] = Cards.strategy(1, "IN-PLAY")
	assert_array(rules.get_playable_strategy_cards(state.players[1])).is_equal([0, 1])


func test_ebp05_045_lock_is_off_on_its_owners_turn() -> void:
	var state := States.make_state({"current_player_id": 0,
		"p0": {"zone_cards": {2: Real.instance("EBP05-045")}, "monster_zone": 5,
			"hand": [Cards.strategy(3, "MINE")]},
		"p1": {"monster_zone": 5, "hand": [Cards.strategy(3, "R3")]}})
	var rules: RulesEngine = States.make_session(state)["rules"]
	assert_array(rules.get_playable_strategy_cards(state.players[1])).is_equal([0])
	assert_array(rules.get_playable_strategy_cards(state.players[0])).is_equal([0])


func test_ebp05_045_effect_play_from_hand_is_blocked_too() -> void:
	var r3 := Cards.strategy(3, "R3")
	var state := States.make_state({"current_player_id": 1,
		"p0": {"zone_cards": {2: Real.instance("EBP05-045")}}, "p1": {"hand": [r3]}})
	var handler := _handler(state)
	assert_int(handler.play_strategy_from_effect(1, r3)).is_equal(-1)
	assert_array(_ids(state.players[1].hand)).is_equal(["R3"])


# --- EBP05-049: Mecha-King Ghidorah — rank -2 per non-rank-23 King Ghidorah
# --- card in your discard pile; Awakening 6 +5000 ---


func test_ebp05_049_rank_reduction_per_king_ghidorah_in_discard() -> void:
	var mkg := Real.instance("EBP05-049")
	var state := States.make_state({"p0": {"hand": [mkg]}})
	for i in range(3):
		state.players[0].discard_pile.append(Cards.battle(2, 2000, "KG%d" % i, [CardEnums.CardTrait.KING_GHIDORAH]))
	state.players[0].discard_pile.append(Real.instance("EBP05-049", 1))  # rank 23: not counted
	var handler := _handler(state)
	assert_int(handler.queries.get_play_rank_modifier(0, mkg)).is_equal(-6)


func test_ebp05_049_awakening_6_bonus() -> void:
	var state := States.make_state({"p0": {"zone_cards": {0: Real.instance("EBP05-049")}, "monster_zone": 5}})
	var handler := _handler(state)
	assert_int(_zone_cp(handler, 0)).is_equal(7000)
	state.players[0].monster_zone = 6
	assert_int(_zone_cp(handler, 0)).is_equal(12000)


# --- EBP05-067: Operation Yahata — advance the opponent's monster card to
# --- zone 8 ---


func test_ebp05_067_advances_the_opponent_to_zone_8() -> void:
	var hachiman := Real.instance("EBP05-067")
	var state := States.make_state({"p0": {"monster_zone": 8, "hand": [hachiman]},
		"p1": {"monster_zone": 3, "zone_cards": {4: Cards.battle(1, 1000, "CRUSHED")}}})
	var handler := _handler(state)

	handler.play_strategy_from_effect(0, hachiman)
	await handler.check_timing.resolve()

	assert_int(state.players[1].monster_zone).is_equal(8)
	assert_bool(state.players[1].zone_has_cards(4)).is_false()


func test_ebp05_034_copy_played_mid_sweep_survives_the_same_destroy() -> void:
	# A "destroy all" sweep targets the cards in play when it starts: the copy
	# played into a later zone of the same sweep is not one of them.
	var copy := Real.instance("EBP05-034", 1)
	var state := States.make_state({"p0": {"zone_cards": {1: Real.instance("EBP05-034"),
		2: Cards.battle(1, 1000, "SWEPT")}, "main_deck": [copy]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [3]}
	var handler := _handler(state, input)

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.destroy_zones(state.players[0], [1, 2, 3, 4] as Array[int]))

	assert_dict(state.players[0].get_zone_top_card(3)).is_same(copy)
	assert_bool(state.players[0].zone_has_cards(2)).is_false()


func test_ebp05_044_move_prompts_do_not_offer_it() -> void:
	# EBP02-069 swaps 2 of the opponent's battle cards: the Tower is no choice.
	var state := States.make_state({
		"p0": {"strategy_zones": [Real.instance("EBP02-069")]},
		"p1": {"zone_cards": {2: Real.instance("EBP05-044"), 3: Cards.battle(1, 1000, "A"),
			4: Cards.battle(1, 1000, "B")}}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	handler.dispatcher.trigger_enter(0, state.players[0].strategy_zones[0])
	await handler.check_timing.resolve()

	var picks := input.calls_of("select_zone")
	assert_int(picks.size()).is_equal(2)
	if picks.size() != 2:
		return
	assert_array(picks[0]["valid"]).is_equal([3, 4])
	assert_str(CardUtils.base_id(state.players[1].get_zone_top_card(2))).is_equal("EBP05-044")
	assert_str(str(state.players[1].get_zone_top_card(3).get("id"))).is_equal("B")
