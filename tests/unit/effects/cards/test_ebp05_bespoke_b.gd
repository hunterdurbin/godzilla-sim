extends GdUnitTestSuite

## Tier C bespoke tests for the EBP05 monster cards scripted by
## hunterdurbin/godzilla-sim-issue-tracker#57 (classification.md § EBP05);
## the battle and strategy cards live in test_ebp05_bespoke_c.gd.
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


func _mz(id: String) -> Dictionary:
	return Cards.battle(2, 2000, id, [CardEnums.CardTrait.MINUS_ZERO])


func _colored(card: Dictionary, color: int) -> Dictionary:
	card["colors"] = [color]
	return card


func _threat(handler: EffectHandler, pid: int = 0) -> int:
	return handler.get_effective_threat_level(pid)


func _phase_start(state: GameState, handler: EffectHandler, phase: CardEnums.GamePhase) -> void:
	state.current_phase = phase
	handler.dispatcher.trigger_phase_start(phase)
	await handler.check_timing.resolve()


func _enter(handler: EffectHandler, pid: int = 0) -> void:
	handler.dispatcher.trigger_enter(pid, handler.game_state.players[pid].current_monster)
	await handler.check_timing.resolve()


# --- EBP05-001: <Dominate> end-phase start, invaded this turn: may lower its
# --- Rage by 1; if you do, advance the opponent's monster card by 1 zone ---


func _ebp05_001_state(invaded: bool, rage: int, my_zone: int = 4, opp_zone: int = 3) -> GameState:
	return States.make_state({
		"p0": {"current_monster": Real.instance("EBP05-001"), "monster_zone": my_zone,
			"rage": rage, "has_invaded_this_turn": invaded},
		"p1": {"monster_zone": opp_zone},
	})


func test_ebp05_001_pays_one_rage_to_advance_the_opponent() -> void:
	var state := _ebp05_001_state(true, 2)
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _phase_start(state, handler, CardEnums.GamePhase.END)

	assert_int(input.count_calls("choose_option")).is_equal(1)
	assert_int(state.players[0].rage).is_equal(1)
	assert_int(state.players[1].monster_zone).is_equal(4)


func test_ebp05_001_declining_keeps_rage_and_position() -> void:
	var state := _ebp05_001_state(true, 2)
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [1]}
	var handler := _handler(state, input)

	await _phase_start(state, handler, CardEnums.GamePhase.END)

	assert_int(state.players[0].rage).is_equal(2)
	assert_int(state.players[1].monster_zone).is_equal(3)


func test_ebp05_001_needs_invasion_rage_and_dominate() -> void:
	for case: Array in [[false, 2, 4, 3], [true, 0, 4, 3], [true, 2, 2, 3]]:
		var state := _ebp05_001_state(case[0], case[1], case[2], case[3])
		var input := ScriptedPlayerInput.new()
		var handler := _handler(state, input)

		await _phase_start(state, handler, CardEnums.GamePhase.END)

		assert_int(input.count_calls("choose_option")).is_equal(0)
		assert_int(state.players[1].monster_zone).is_equal(3)


# --- EBP05-002: <When Invading> advanced into zone 6: reveal the top 5, add
# --- 1 MINUS ZERO card to the hand, shuffle the rest back ---


func test_ebp05_002_into_zone_6_adds_a_minus_zero_card() -> void:
	var deck := [Cards.battle(1, 1000, "A"), _mz("MZ"), Cards.battle(1, 1000, "B"),
		Cards.battle(1, 1000, "C"), Cards.battle(1, 1000, "D"), Cards.battle(1, 1000, "SIXTH")]
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-002"),
		"monster_zone": 6, "main_deck": deck}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	handler.dispatcher.trigger_when_invading(0, 5, 6)
	await handler.check_timing.resolve()

	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(1)
	if picks.size() != 1:
		return
	assert_array(_ids(picks[0]["matching"])).is_equal(["MZ"])
	assert_array(_ids(state.players[0].hand)).is_equal(["MZ"])
	assert_int(state.players[0].main_deck.size()).is_equal(5)


## EBP05-065 has the MINUS ZERO trait: a strategy card among the 5 qualifies.
func test_ebp05_002_offers_the_aliens_trap() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-002"),
		"monster_zone": 6, "main_deck": [Cards.battle(1, 1000, "A"), Real.instance("EBP05-065")]}})
	var handler := _handler(state, ScriptedPlayerInput.new())

	handler.dispatcher.trigger_when_invading(0, 5, 6)
	await handler.check_timing.resolve()

	assert_array(state.players[0].hand.map(CardUtils.base_id)).is_equal(["EBP05-065"])


func test_ebp05_002_other_zones_do_nothing() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-002"),
		"monster_zone": 7, "main_deck": [_mz("MZ")]}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	handler.dispatcher.trigger_when_invading(0, 6, 7)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("search_cards")).is_equal(0)
	assert_array(state.players[0].hand).is_empty()


# --- EBP05-003: <Enter> may reveal zone-number cards, add 1 Step 2 card,
# --- shuffle the rest back, then destroy all your battle cards; Awakening 6 ---


func test_ebp05_003_reveal_adds_a_step_2_card_then_destroys_own_battle_cards() -> void:
	var step2 := Cards.battle(3, 3000, "STEP2", [], 2)
	var deck := [Cards.battle(1, 1000, "A"), step2, Cards.battle(1, 1000, "C"), Cards.battle(1, 1000, "D")]
	var state := States.make_state({
		"p0": {"current_monster": Real.instance("EBP05-003"), "monster_zone": 3, "main_deck": deck,
			"zone_cards": {0: Cards.battle(1, 1000, "MINE-0"), 5: Cards.battle(1, 1000, "MINE-5")}},
		"p1": {"zone_cards": {3: Cards.battle(1, 1000, "THEIRS")}},
	})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _enter(handler)

	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(1)
	if picks.size() != 1:
		return
	assert_array(_ids(picks[0]["matching"])).is_equal(["STEP2"])
	assert_array(_ids(state.players[0].hand)).is_equal(["STEP2"])
	assert_int(state.players[0].main_deck.size()).is_equal(3)
	assert_array(state.players[0].get_battle_card_zone_indices()).is_empty()
	assert_bool(state.players[1].zone_has_battle_card(3)).is_true()


func test_ebp05_003_declining_reveals_nothing_and_destroys_nothing() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-003"),
		"monster_zone": 3, "main_deck": [Cards.battle(3, 3000, "STEP2", [], 2)],
		"zone_cards": {0: Cards.battle(1, 1000, "MINE")}}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [1]}
	var handler := _handler(state, input)

	await _enter(handler)

	assert_array(state.players[0].hand).is_empty()
	assert_bool(state.players[0].zone_has_battle_card(0)).is_true()


func test_ebp05_003_awakening_6_gains_5000_threat() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-003"), "monster_zone": 5}})
	var handler := _handler(state)
	assert_int(_threat(handler)).is_equal(23000)
	state.players[0].monster_zone = 6
	assert_int(_threat(handler)).is_equal(28000)


# --- EBP05-004: <Enter> MINUS ZERO card in discard: advance to zone 5 ---


func test_ebp05_004_advances_to_zone_5_with_minus_zero_in_discard() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-004"), "monster_zone": 2}})
	state.players[0].discard_pile.append(_mz("MZ"))
	var handler := _handler(state)

	await _enter(handler)

	assert_int(state.players[0].monster_zone).is_equal(5)


func test_ebp05_004_counts_the_aliens_trap() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-004"), "monster_zone": 2}})
	state.players[0].discard_pile.append(Real.instance("EBP05-065"))
	var handler := _handler(state)

	await _enter(handler)

	assert_int(state.players[0].monster_zone).is_equal(5)


func test_ebp05_004_no_minus_zero_or_already_past_zone_5_stays() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-004"), "monster_zone": 2}})
	var handler := _handler(state)
	await _enter(handler)
	assert_int(state.players[0].monster_zone).is_equal(2)

	state.players[0].discard_pile.append(_mz("MZ"))
	state.players[0].monster_zone = 6
	await _enter(handler)
	assert_int(state.players[0].monster_zone).is_equal(6)


# --- EBP05-006: <Burst 2>; own counter start with 2+ Rage: +1 Rage ---


func test_ebp05_006_burst_2_and_counter_phase_rage_tick() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-006"), "rage": 2}})
	var handler := _handler(state)
	assert_int(handler.queries.get_burst_rank(state.players[0].current_monster)).is_equal(2)

	await _phase_start(state, handler, CardEnums.GamePhase.COUNTER)
	assert_int(state.players[0].rage).is_equal(3)


func test_ebp05_006_below_2_rage_or_opponent_turn_no_tick() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-006"), "rage": 1}})
	var handler := _handler(state)
	await _phase_start(state, handler, CardEnums.GamePhase.COUNTER)
	assert_int(state.players[0].rage).is_equal(1)

	state.players[0].set_rage(2)
	state.current_player_id = 1
	await _phase_start(state, handler, CardEnums.GamePhase.COUNTER)
	assert_int(state.players[0].rage).is_equal(2)


# --- EBP05-007: <Your Turn> each advance into an even zone: draw 2, discard 2 ---


func test_ebp05_007_advancing_into_even_zones_draws_and_discards_each_time() -> void:
	var deck: Array = []
	for i in range(6):
		deck.append(Cards.battle(1, 1000, "D%d" % i))
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-007"),
		"monster_zone": 1, "main_deck": deck, "hand": [Cards.battle(1, 1000, "H")]}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	handler.advance_monster_to_zone(0, 4)  # 2 and 4 are even, 3 is odd
	await handler.check_timing.resolve()

	assert_int(input.count_calls("choose_hand_discards")).is_equal(2)
	assert_int(state.players[0].hand.size()).is_equal(1)
	assert_int(state.players[0].main_deck.size()).is_equal(2)
	assert_int(state.players[0].discard_pile.size()).is_equal(4)


func test_ebp05_007_opponent_turn_does_not_trigger() -> void:
	var state := States.make_state({"current_player_id": 1, "p0": {"current_monster": Real.instance("EBP05-007"),
		"monster_zone": 1, "main_deck": [Cards.battle(1, 1000, "D0"), Cards.battle(1, 1000, "D1")]}})
	var handler := _handler(state)

	handler.advance_monster_to_zone(0, 2)
	await handler.check_timing.resolve()

	assert_array(state.players[0].hand).is_empty()


# --- EBP05-008: <Enter> odd zone: play 1 Evolution Baby/Little Godzilla
# --- battle card from the discard pile ---


func test_ebp05_008_odd_zone_plays_an_evolution_baby_or_little_godzilla() -> void:
	var little := Real.instance("EBP05-033")  # Little Godzilla, Evolution 7
	var plain_baby := Real.instance("EBP05-031")  # Baby Godzilla, no Evolution
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-008"), "monster_zone": 3}})
	state.players[0].discard_pile.append_array([plain_baby, little])
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _enter(handler)

	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(1)
	if picks.size() != 1:
		return
	assert_array(_ids(picks[0]["matching"])).is_equal([str(little["id"])])
	assert_array(_ids(state.players[0].discard_pile)).is_equal([str(plain_baby["id"])])
	assert_int(state.players[0].get_battle_card_zone_indices().size()).is_equal(1)


func test_ebp05_008_even_zone_plays_nothing() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-008"), "monster_zone": 4}})
	state.players[0].discard_pile.append(Real.instance("EBP05-033"))
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _enter(handler)

	assert_int(input.count_calls("search_cards")).is_equal(0)
	assert_int(state.players[0].discard_pile.size()).is_equal(1)


# --- EBP05-009: odd zone +5000 threat; even zone +5000 counter power to the
# --- total; <Enter> in zones 1-5: opponent's Rage -1 ---


func test_ebp05_009_odd_zone_threat_even_zone_counter_power() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-009"), "monster_zone": 3}})
	var handler := _handler(state)
	assert_int(_threat(handler)).is_equal(25000)
	assert_int((TotalBreakdown.sum(handler.totals.cp(0)) - handler.game_state.players[0].get_total_counter_power())).is_equal(0)
	state.players[0].monster_zone = 4
	assert_int(_threat(handler)).is_equal(20000)
	assert_int((TotalBreakdown.sum(handler.totals.cp(0)) - handler.game_state.players[0].get_total_counter_power())).is_equal(5000)


func test_ebp05_009_enter_in_zones_1_to_5_lowers_opponent_rage() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-009"), "monster_zone": 5},
		"p1": {"rage": 2}})
	var handler := _handler(state)
	await _enter(handler)
	assert_int(state.players[1].rage).is_equal(1)

	state.players[0].monster_zone = 6
	await _enter(handler)
	assert_int(state.players[1].rage).is_equal(1)


# --- EBP05-010: zones 6-8 -30000 threat; odd zone: adjacent Baby/Little/Jr.
# --- battle cards +5000 CP; <Enter> even zone: opponent's Rage -1 per blue
# --- battle card in your zones ---


func test_ebp05_010_threat_drops_in_zones_6_to_8() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-010"), "monster_zone": 5}})
	var handler := _handler(state)
	assert_int(_threat(handler)).is_equal(50000)
	state.players[0].monster_zone = 6
	assert_int(_threat(handler)).is_equal(20000)


func test_ebp05_010_odd_zone_boosts_adjacent_godzilla_offspring() -> void:
	# Monster in zone 3 (idx 2): adjacent zones are 2, 4 and 8 (idx 1, 3, 7).
	var baby := Cards.battle(2, 1000, "BABY", [CardEnums.CardTrait.BABY_GODZILLA])
	var jr := Cards.battle(7, 5000, "JR", [CardEnums.CardTrait.GODZILLA_JR])
	var far_little := Cards.battle(4, 3000, "FAR", [CardEnums.CardTrait.LITTLE_GODZILLA])
	var other := Cards.battle(2, 2000, "OTHER")
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-010"), "monster_zone": 3,
		"zone_cards": {1: baby, 7: jr, 5: far_little, 3: other}}})
	var handler := _handler(state)
	assert_array(handler.queries.get_zone_cp_modifiers(0)).is_equal([0, 5000, 0, 0, 0, 0, 0, 5000])
	state.players[0].monster_zone = 4
	state.players[0].zones[3] = []
	assert_array(handler.queries.get_zone_cp_modifiers(0)).is_equal([0, 0, 0, 0, 0, 0, 0, 0])


func test_ebp05_010_enter_even_zone_lowers_rage_per_blue_battle_card() -> void:
	var blue_a := _colored(Cards.battle(1, 1000, "BLUE-A"), CardEnums.CardColor.BLUE)
	var blue_b := _colored(Cards.battle(1, 1000, "BLUE-B"), CardEnums.CardColor.BLUE)
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-010"), "monster_zone": 4,
		"zone_cards": {0: blue_a, 1: blue_b, 2: Cards.battle(1, 1000, "RED")}}, "p1": {"rage": 3}})
	var handler := _handler(state)
	await _enter(handler)
	assert_int(state.players[1].rage).is_equal(1)

	state.players[0].monster_zone = 5
	await _enter(handler)
	assert_int(state.players[1].rage).is_equal(1)


# --- EBP05-014: <Enter> search the deck for up to 1 King Ghidorah card, send it to
# --- the discard pile, shuffle ---


func test_ebp05_014_sends_a_king_ghidorah_card_from_deck_to_discard() -> void:
	var kg := Cards.battle(2, 2000, "KG", [CardEnums.CardTrait.KING_GHIDORAH])
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-014"),
		"main_deck": [Cards.battle(1, 1000, "A"), kg, Cards.battle(1, 1000, "B")]}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _enter(handler)

	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(1)
	if picks.size() != 1:
		return
	assert_array(_ids(picks[0]["matching"])).is_equal(["KG"])
	assert_array(_ids(state.players[0].discard_pile)).is_equal(["KG"])
	assert_int(state.players[0].main_deck.size()).is_equal(2)


func _enter_014_counting_shuffles(deck: Array, input: ScriptedPlayerInput) -> Dictionary:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-014"),
		"main_deck": deck}})
	var handler := _handler(state, input)
	var shuffles: Array[int] = [0]
	handler.events.card_flight.connect(func(flight: Dictionary) -> void:
		if flight[CardFlight.KEY_CAUSE] == CardFlight.CAUSE_DECK_SHUFFLE:
			shuffles[0] += 1)
	await _enter(handler)
	return {"state": state, "shuffles": shuffles[0]}


func test_ebp05_014_found_discards_it_and_shuffles_q799() -> void:
	var kg := Cards.battle(2, 2000, "KG", [CardEnums.CardTrait.KING_GHIDORAH])
	var r := await _enter_014_counting_shuffles([Cards.battle(1, 1000, "A"), kg], ScriptedPlayerInput.new())
	var state: GameState = r["state"]
	assert_array(_ids(state.players[0].discard_pile)).is_equal(["KG"])
	assert_int(state.players[0].main_deck.size()).is_equal(1)
	assert_int(r["shuffles"]).is_equal(1)


## "up to 1" / 「１枚まで」: the player may take none; the deck is shuffled.
func test_ebp05_014_may_take_no_card() -> void:
	var kg := Cards.battle(2, 2000, "KG", [CardEnums.CardTrait.KING_GHIDORAH])
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{}]}
	var r := await _enter_014_counting_shuffles([Cards.battle(1, 1000, "A"), kg], input)
	var state: GameState = r["state"]
	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(1)
	if picks.size() == 1:
		assert_bool(picks[0]["allow_skip"]).is_true()
	assert_array(state.players[0].discard_pile).is_empty()
	assert_int(state.players[0].main_deck.size()).is_equal(2)
	assert_int(r["shuffles"]).is_equal(1)


func test_ebp05_014_nothing_found_leaves_the_deck_but_still_shuffles_q799() -> void:
	var input := ScriptedPlayerInput.new()
	var r := await _enter_014_counting_shuffles([Cards.battle(1, 1000, "A")], input)
	var state: GameState = r["state"]
	assert_array(state.players[0].discard_pile).is_empty()
	assert_int(state.players[0].main_deck.size()).is_equal(1)
	assert_int(r["shuffles"]).is_equal(1)
	# Nothing matches: the prompt must still offer a skip (no human softlock).
	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(1)
	if picks.size() == 1:
		assert_bool(picks[0]["allow_skip"]).is_true()


# --- EBP05-015 / -017: <When Invading> if a MINUS ZERO card was discarded
# --- from the hand for this invasion (twice on an invade 2) ---


func _invade_state(monster_id: String, cost: Dictionary, opp: Dictionary = {}, opp_rage: int = 0) -> GameState:
	return States.make_state({
		"p0": {"current_monster": Real.instance(monster_id), "monster_zone": 1, "hand": [cost]},
		"p1": {"monster_zone": 8, "zone_cards": opp, "rage": opp_rage},
	})


func _invade(state: GameState, input: ScriptedPlayerInput) -> void:
	var session := States.make_session(state, input)
	await session["action_handler"].execute(CardEnums.ActionType.INVADE, {"hand_index": 0}, state)
	await session["effect_handler"].check_timing.resolve()


func test_ebp05_015_minus_zero_cost_destroys_rank_6_or_lower_per_zone() -> void:
	var cost := Cards.battle(2, 2000, "MZ-COST", [CardEnums.CardTrait.MINUS_ZERO], 2)
	var state := _invade_state("EBP05-015", cost, {
		0: Cards.battle(6, 1000, "R6"), 1: Cards.battle(7, 1000, "R7"), 2: Cards.battle(3, 1000, "R3")})
	var input := ScriptedPlayerInput.new()

	await _invade(state, input)

	var picks := input.calls_of("select_zone")
	assert_int(picks.size()).is_equal(2)
	if picks.size() != 2:
		return
	assert_array(picks[0]["valid"]).is_equal([0, 2])
	assert_array(state.players[1].get_battle_card_zone_indices()).is_equal([1])


func test_ebp05_015_other_cost_destroys_nothing() -> void:
	var state := _invade_state("EBP05-015", Cards.battle(2, 2000, "PLAIN", [], 1),
		{0: Cards.battle(1, 1000, "R1")})
	var input := ScriptedPlayerInput.new()

	await _invade(state, input)

	assert_int(input.count_calls("select_zone")).is_equal(0)
	assert_bool(state.players[1].zone_has_battle_card(0)).is_true()


func test_ebp05_017_minus_zero_cost_lowers_opponent_rage_per_zone() -> void:
	var cost := Cards.monster(2, 12000, [CardEnums.CardTrait.MINUS_ZERO], "MZ-MON", 2)
	var state := _invade_state("EBP05-017", cost, {}, 3)

	await _invade(state, ScriptedPlayerInput.new())

	assert_int(state.players[0].monster_zone).is_equal(3)
	assert_int(state.players[1].rage).is_equal(1)


func test_ebp05_017_other_cost_keeps_opponent_rage() -> void:
	var state := _invade_state("EBP05-017", Cards.battle(2, 2000, "PLAIN", [], 1), {}, 3)

	await _invade(state, ScriptedPlayerInput.new())

	assert_int(state.players[1].rage).is_equal(3)


## Run `body` as an ability of `card` controlled by `pid` (CheckTiming.run_effect),
## so the engine sees whose effect is acting.
func _as_effect_of(handler: EffectHandler, pid: int, card: Dictionary, body: Callable) -> void:
	await handler.check_timing.run_effect(pid, card, body)
	await handler.check_timing.resolve()


# --- EBP05-005: <Overlord>; own counter start with an empty hand: destroy
# --- every non-Godzilla battle card of each player, +3 Rage; <Opponent's
# --- Turn> <Dominate> its Rage cannot be reduced below 3 ---


func test_ebp05_005_empty_hand_wipes_non_godzilla_battle_cards_and_gains_3_rage() -> void:
	var gz := Cards.battle(3, 3000, "MY-GZ", [CardEnums.CardTrait.GODZILLA])
	var state := States.make_state({
		"p0": {"current_monster": Real.instance("EBP05-005"), "monster_zone": 4,
			"zone_cards": {0: gz, 1: Cards.battle(2, 2000, "MY-OTHER")}},
		"p1": {"zone_cards": {2: Cards.battle(2, 2000, "OPP-GZ", [CardEnums.CardTrait.GODZILLA]),
			3: Cards.battle(2, 2000, "OPP-OTHER")}},
	})
	var handler := _handler(state)

	await _phase_start(state, handler, CardEnums.GamePhase.COUNTER)

	assert_array(state.players[0].get_battle_card_zone_indices()).is_equal([0])
	assert_array(state.players[1].get_battle_card_zone_indices()).is_equal([2])
	assert_int(state.players[0].rage).is_equal(3)


func test_ebp05_005_cards_in_hand_do_nothing() -> void:
	var state := States.make_state({
		"p0": {"current_monster": Real.instance("EBP05-005"), "monster_zone": 4,
			"hand": [Cards.battle(1, 1000, "H")], "zone_cards": {1: Cards.battle(2, 2000, "MINE")}},
	})
	var handler := _handler(state)

	await _phase_start(state, handler, CardEnums.GamePhase.COUNTER)

	assert_bool(state.players[0].zone_has_battle_card(1)).is_true()
	assert_int(state.players[0].rage).is_equal(0)


func test_ebp05_005_opponent_turn_dominate_keeps_rage_at_3() -> void:
	var state := States.make_state({"current_player_id": 1,
		"p0": {"current_monster": Real.instance("EBP05-005"), "monster_zone": 5, "rage": 5},
		"p1": {"monster_zone": 4}})
	var handler := _handler(state)
	var source := Cards.battle(1, 1000, "REDUCER")

	await _as_effect_of(handler, 1, source,
			func() -> void: handler.reduce_rage(0, 4))
	assert_int(state.players[0].rage).is_equal(3)
	await _as_effect_of(handler, 1, source,
			func() -> void: handler.reduce_rage(0, 1))
	assert_int(state.players[0].rage).is_equal(3)


func test_ebp05_005_rage_floor_off_without_dominate_or_on_own_turn() -> void:
	var state := States.make_state({"current_player_id": 1,
		"p0": {"current_monster": Real.instance("EBP05-005"), "monster_zone": 3, "rage": 5},
		"p1": {"monster_zone": 4}})
	var handler := _handler(state)
	handler.reduce_rage(0, 4)
	assert_int(state.players[0].rage).is_equal(1)

	state.players[0].set_rage(5)
	state.players[0].monster_zone = 5
	state.current_player_id = 0
	handler.reduce_rage(0, 4)
	assert_int(state.players[0].rage).is_equal(1)


# --- EBP05-011: <Enter> choose up to 1 "Godzilla vs. Destoroyah" strategy
# --- card from the discard pile; with 1 or fewer strategy cards in play,
# --- play and activate it ---


func test_ebp05_011_plays_godzilla_vs_destoroyah_from_discard() -> void:
	var gvd := Real.instance("ESD04-006")
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-011"),
		"strategy_zones": [Cards.strategy(1, "IN-PLAY")]}})
	state.players[0].discard_pile.append_array([Cards.strategy(5, "OTHER-STR"), gvd])
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _enter(handler)

	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(1)
	if picks.size() != 1:
		return
	assert_array(_ids(picks[0]["matching"])).is_equal([str(gvd["id"])])
	assert_dict(state.players[0].strategy_zones[1]).is_same(gvd)
	assert_array(_ids(state.players[0].discard_pile)).is_equal(["OTHER-STR"])


func test_ebp05_011_two_strategy_cards_in_play_plays_nothing() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-011"),
		"strategy_zones": [Cards.strategy(1, "S1"), Cards.strategy(1, "S2")]}})
	state.players[0].discard_pile.append(Real.instance("ESD04-006"))
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _enter(handler)

	assert_int(input.count_calls("search_cards")).is_equal(0)
	assert_int(state.players[0].discard_pile.size()).is_equal(1)


# --- EBP05-012: cannot be advanced by the opponent's effects; +5000 threat
# --- per strategy card you have in play ---


func test_ebp05_012_opponent_effects_cannot_advance_it() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-012"), "monster_zone": 3}})
	var handler := _handler(state)

	await _as_effect_of(handler, 1, Real.instance("EBP05-067"),
			func() -> void: handler.advance_monster_to_zone(0, 8))
	assert_int(state.players[0].monster_zone).is_equal(3)

	# Its owner's own effects still advance it.
	await _as_effect_of(handler, 0, Cards.battle(1, 1000, "MINE"),
			func() -> void: handler.advance_monster_to_zone(0, 5))
	assert_int(state.players[0].monster_zone).is_equal(5)


func test_ebp05_012_threat_per_own_strategy_card_in_play() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-012"),
		"strategy_zones": [Cards.strategy(1, "S1"), Cards.strategy(1, "S2")]},
		"p1": {"strategy_zones": [Cards.strategy(1, "OPP")]}})
	var handler := _handler(state)
	assert_int(_threat(handler)).is_equal(44000)


# --- EBP05-016: <Enter> play 1 <Revenge> battle card from the discard pile
# --- in a zone adjacent to this card ---


func test_ebp05_016_plays_a_revenge_card_adjacent_to_the_monster() -> void:
	var revenge := Real.instance("EBP05-042")  # KIDS, <Revenge>
	var plain := Cards.battle(3, 3000, "PLAIN")
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-016"), "monster_zone": 3}})
	state.players[0].discard_pile.append_array([plain, revenge])
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _enter(handler)

	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(1)
	var zones := input.calls_of("select_zone")
	assert_int(zones.size()).is_equal(1)
	if picks.size() != 1 or zones.size() != 1:
		return
	assert_array(_ids(picks[0]["matching"])).is_equal([str(revenge["id"])])
	assert_array(zones[0]["valid"]).is_equal([1, 3, 7])
	assert_dict(state.players[0].get_zone_top_card(1)).is_same(revenge)


# --- EBP05-020: the discard pile cannot be returned to the deck by the
# --- opponent's battle card effects ---


func test_ebp05_020_opponent_battle_card_effect_only_shuffles_the_deck() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-020"),
		"main_deck": [Cards.battle(1, 1000, "DECK")]}})
	state.players[0].discard_pile.append_array([Cards.battle(1, 1000, "D1"), Cards.battle(1, 1000, "D2")])
	var handler := _handler(state)

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP-BATTLE"),
			func() -> void: handler.shuffle_discard_into_deck(0))

	assert_int(state.players[0].discard_pile.size()).is_equal(2)
	assert_int(state.players[0].main_deck.size()).is_equal(1)


func test_ebp05_020_other_sources_still_return_the_discard_pile() -> void:
	for source: Array in [[1, Cards.strategy(1, "OPP-STR")], [1, Cards.monster(1, 5000, [], "OPP-MON")],
			[0, Cards.battle(1, 1000, "MY-BATTLE")]]:
		var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-020")}})
		state.players[0].discard_pile.append(Cards.battle(1, 1000, "D1"))
		var handler := _handler(state)

		await _as_effect_of(handler, source[0], source[1],
				func() -> void: handler.shuffle_discard_into_deck(0))

		assert_array(state.players[0].discard_pile).is_empty()
		assert_int(state.players[0].main_deck.size()).is_equal(1)


# --- EBP05-018: <Enter> 5+ MINUS ZERO cards in your discard pile: the
# --- opponent discards down to 2 cards, their choice (Q788) ---


func _enter_018(minus_zero: int, opponent_hand: int, input: ScriptedPlayerInput, pid: int = 0) -> GameState:
	var hand: Array = range(opponent_hand).map(func(i: int) -> Dictionary: return Cards.battle(1, 1000, "H%d" % i))
	var me := {"current_monster": Real.instance("EBP05-018")}
	var state := States.make_state({"p%d" % pid: me, "p%d" % (1 - pid): {"hand": hand}})
	for i in range(minus_zero):
		state.players[pid].discard_pile.append(_mz("MZ%d" % i))
	state.players[pid].discard_pile.append(Cards.battle(2, 2000, "PLAIN"))
	await _enter(_handler(state, input), pid)
	return state


## Q788 "Q: When an effect makes the opponent discard cards, who chooses which
## cards are discarded? A: The opponent chooses."
func test_ebp05_018_the_opponent_chooses_what_they_discard_q788(pid: int, test_parameters := [[0], [1]]) -> void:
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_hand_discards": [[0, 2, 3]]}
	var state := await _enter_018(5, 5, input, pid)

	var picks := input.calls_of("choose_hand_discards")
	assert_int(picks.size()).is_equal(1)
	if picks.size() == 1:
		assert_int(picks[0]["player_id"]).is_equal(1 - pid)
		assert_int(picks[0]["count"]).is_equal(3)
	assert_array(_ids(state.players[1 - pid].hand)).is_equal(["H1", "H4"])
	assert_array(_ids(state.players[1 - pid].discard_pile)).contains_exactly_in_any_order(["H0", "H2", "H3"])


func test_ebp05_018_does_nothing_with_4_minus_zero_cards() -> void:
	var input := ScriptedPlayerInput.new()
	var state := await _enter_018(4, 5, input)
	assert_int(state.players[1].hand.size()).is_equal(5)
	assert_int(input.count_calls("choose_hand_discards")).is_equal(0)


func test_ebp05_018_a_hand_of_2_or_fewer_is_left_alone(cards: int, test_parameters := [[2], [1], [0]]) -> void:
	var input := ScriptedPlayerInput.new()
	var state := await _enter_018(6, cards, input)
	assert_int(state.players[1].hand.size()).is_equal(cards)
	assert_int(input.count_calls("choose_hand_discards")).is_equal(0)


func test_ebp05_018_bot_hint_needs_the_minus_zero_cards_and_a_hand_to_cut(minus_zero: int, hand: int, expected: bool,
		test_parameters := [[5, 3, true], [4, 3, false], [5, 2, false]]) -> void:
	var state := States.make_state({"p1": {"hand": range(hand).map(func(_i: int) -> Dictionary: return Cards.battle(1, 1000))}})
	for i in range(minus_zero):
		state.players[0].discard_pile.append(_mz("MZ%d" % i))
	var effect: CardEffect = load("res://scripts/effects/ebp05/ebp05_018.gd").new()
	assert_bool(effect.bot_can_fulfill_on_enter(state.players[0], state.players[1])).is_equal(expected)
	assert_array(effect.get_bot_tags()).is_equal(["disrupts_hand"])
