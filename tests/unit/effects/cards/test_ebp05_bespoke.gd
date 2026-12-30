extends GdUnitTestSuite

## Tier C bespoke tests for EBP05 effect scripts (classification.md § EBP05).
## No official EBP05 rulings exist yet (qa.txt / qa-ja.txt have none).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")


func _ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for c in cards:
		out.append(str(c.get("id", "")))
	return out


# --- EBP05-021: King Ghidorah(1972) — each time this card's Rage increases,
# --- you may place 1 King Ghidorah monster card from the discard pile under it ---


func _ebp05_021_state(discard: Array, monster_deck: Array = []) -> GameState:
	var state := States.make_state({"p0": {
		"current_monster": Real.instance("EBP05-021"), "monster_deck": monster_deck}})
	for card: Dictionary in discard:
		state.players[0].discard_pile.append(card)
	return state


func test_ebp05_021_rage_increase_places_a_king_ghidorah_monster_under_it() -> void:
	var kg_monster := Cards.monster(2, 12000, [CardEnums.CardTrait.KING_GHIDORAH], "KG-MON")
	var kg_battle := Cards.battle(2, 2000, "KG-BTL", [CardEnums.CardTrait.KING_GHIDORAH])
	var other_monster := Cards.monster(2, 12000, [CardEnums.CardTrait.GODZILLA], "GZ-MON")
	var state := _ebp05_021_state([kg_battle, other_monster, kg_monster])
	var input := ScriptedPlayerInput.new()
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]
	var top: Dictionary = state.players[0].current_monster

	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	# Only King Ghidorah MONSTER cards are offered, and the pick is optional.
	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(1)
	if picks.size() != 1:
		return
	assert_array(_ids(picks[0]["matching"])).is_equal(["KG-MON"])
	assert_dict(state.players[0].current_monster).is_same(top)
	assert_array(_ids(state.players[0].monster_stack)).is_equal(["KG-MON"])
	assert_array(_ids(state.players[0].discard_pile)).is_equal(["KG-BTL", "GZ-MON"])


func test_ebp05_021_rage_plus_two_is_two_increases_each_placing_one() -> void:
	# Q381: "For an ability that triggers “each time 【Rage】 increases,” if
	# Rage increases by 3 at once, can you resolve the effect three times
	# together? A: No, you may not. In general, effects are resolved one at a
	# time."
	var kg_a := Cards.monster(2, 12000, [CardEnums.CardTrait.KING_GHIDORAH], "KG-A")
	var kg_b := Cards.monster(1, 8000, [CardEnums.CardTrait.KING_GHIDORAH], "KG-B")
	var state := _ebp05_021_state([kg_a, kg_b])
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{"id": "KG-B"}, {"id": "KG-A"}]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	handler.rage_mover.increase(0, 2, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	var picks := input.calls_of("search_cards")
	assert_int(picks.size()).is_equal(2)
	if picks.size() != 2:
		return
	# The second resolution sees the pile the first one left.
	assert_array(_ids(picks[1]["matching"])).is_equal(["KG-A"])
	assert_array(_ids(state.players[0].monster_stack)).is_equal(["KG-B", "KG-A"])
	assert_array(state.players[0].discard_pile).is_empty()


func test_ebp05_021_declining_places_nothing() -> void:
	var kg := Cards.monster(2, 12000, [CardEnums.CardTrait.KING_GHIDORAH], "KG-MON")
	var state := _ebp05_021_state([kg])
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{}]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("search_cards")).is_equal(1)
	assert_array(state.players[0].monster_stack).is_empty()
	assert_array(_ids(state.players[0].discard_pile)).is_equal(["KG-MON"])


func test_ebp05_021_no_king_ghidorah_monster_in_discard_no_prompt() -> void:
	var state := _ebp05_021_state([Cards.battle(2, 2000, "KG-BTL", [CardEnums.CardTrait.KING_GHIDORAH])])
	var input := ScriptedPlayerInput.new()
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("search_cards")).is_equal(0)
	assert_array(state.players[0].monster_stack).is_empty()


func test_ebp05_021_rage_decrease_does_not_trigger() -> void:
	var kg := Cards.monster(2, 12000, [CardEnums.CardTrait.KING_GHIDORAH], "KG-MON")
	var state := _ebp05_021_state([kg])
	state.players[0].rage = 2
	var input := ScriptedPlayerInput.new()
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	handler.rage_mover.decrease(0, 1)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("search_cards")).is_equal(0)
	assert_array(state.players[0].monster_stack).is_empty()


func test_ebp05_021_placed_cards_survive_a_rank_up() -> void:
	var kg := Cards.monster(2, 12000, [CardEnums.CardTrait.KING_GHIDORAH], "KG-MON")
	var rank4 := Cards.monster(4, 30000, [CardEnums.CardTrait.KING_GHIDORAH], "RANK4")
	var state := _ebp05_021_state([kg], [rank4])
	var input := ScriptedPlayerInput.new()
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]
	var kg1972: Dictionary = state.players[0].current_monster
	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	assert_bool(handler.enter_zone.play_monster(0, rank4, EnterZone.MonsterSource.MONSTER_DECK)).is_true()
	await handler.check_timing.resolve()

	assert_dict(state.players[0].current_monster).is_same(rank4)
	assert_array(_ids(state.players[0].monster_stack)).is_equal([str(kg1972["id"]), "KG-MON"])


func test_ebp05_021_buried_under_another_monster_does_not_trigger() -> void:
	# 3.2.3.1: only the topmost card's information is referenced.
	var kg := Cards.monster(2, 12000, [CardEnums.CardTrait.KING_GHIDORAH], "KG-MON")
	var state := States.make_state()
	state.players[0].monster_stack.append(Real.instance("EBP05-021"))
	state.players[0].discard_pile.append(kg)
	var input := ScriptedPlayerInput.new()
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	handler.rage_mover.increase(0, 1, RageMover.Cause.EFFECT)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("search_cards")).is_equal(0)


# --- EBP05-019: King Ghidorah(2026) — <When Invading> you may place 3 MINUS
# --- ZERO cards from the discard pile under it; if you do, destroy 3 of the
# --- opponent's battle cards, mill 3, then play up to 3 King Ghidorah battle
# --- cards from the discard pile ---


func _mz(id: String, monster: bool = false) -> Dictionary:
	if monster:
		return Cards.monster(4, 30000, [CardEnums.CardTrait.GODZILLA, CardEnums.CardTrait.MINUS_ZERO], id)
	return Cards.battle(2, 2000, id, [CardEnums.CardTrait.MINUS_ZERO])


func _ebp05_019_state(discard: Array, main_deck: Array = [], opp_zones: Dictionary = {}) -> GameState:
	var state := States.make_state({
		"p0": {"current_monster": Real.instance("EBP05-019"), "monster_zone": 4, "main_deck": main_deck},
		"p1": {"monster_zone": 8, "zone_cards": opp_zones},
	})
	for card: Dictionary in discard:
		state.players[0].discard_pile.append(card)
	return state


func test_ebp05_019_when_invading_full_chain() -> void:
	var kg_in_discard := Cards.battle(3, 3000, "KG-DISC", [CardEnums.CardTrait.KING_GHIDORAH])
	var kg_milled := Cards.battle(2, 2000, "KG-MILL", [CardEnums.CardTrait.KING_GHIDORAH])
	var plain := Cards.battle(2, 2000, "PLAIN")
	var discard := [_mz("MZ-1"), plain, _mz("MZ-2", true), kg_in_discard, _mz("MZ-3"), _mz("MZ-4")]
	# main_deck top is the front of the array (mill_cards pops front).
	var deck := [kg_milled, Cards.battle(1, 1000, "MILL-2"), Cards.battle(1, 1000, "MILL-3"), Cards.battle(1, 1000, "DECK-REST")]
	var opp := {0: Cards.battle(1, 1000, "OPP-0"), 1: Cards.battle(1, 1000, "OPP-1"),
		4: Cards.battle(1, 1000, "OPP-4"), 5: Cards.battle(1, 1000, "OPP-5")}
	var state := _ebp05_019_state(discard, deck, opp)
	var input := ScriptedPlayerInput.new()
	input.answers = {
		"select_cards": [
			[{"id": "MZ-1"}, {"id": "MZ-2"}, {"id": "MZ-4"}],
			[{"id": "KG-DISC"}, {"id": "KG-MILL"}],
		],
		"select_zones": [[0, 4, 5]],
	}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]
	var p0 := state.players[0]
	var top: Dictionary = p0.current_monster

	handler.dispatcher.trigger_when_invading(0, 3, 4)
	await handler.check_timing.resolve()

	var picks := input.calls_of("select_cards")
	assert_int(picks.size()).is_equal(2)
	if picks.size() != 2:
		return
	# Any MINUS ZERO card is offered (battle or monster); exactly 3.
	assert_array(_ids(picks[0]["matching"])).is_equal(["MZ-1", "MZ-2", "MZ-3", "MZ-4"])
	assert_int(picks[0]["min"]).is_equal(3)
	assert_int(picks[0]["max"]).is_equal(3)
	assert_dict(p0.current_monster).is_same(top)
	assert_array(_ids(p0.monster_stack)).is_equal(["MZ-1", "MZ-2", "MZ-4"])
	# Destroy 3 of the opponent's battle cards (not "up to").
	var destroys := input.calls_of("select_zones")
	assert_int(destroys.size()).is_equal(1)
	if destroys.size() == 1:
		assert_int(destroys[0]["count"]).is_equal(3)
		assert_bool(destroys[0]["up_to"]).is_false()
	assert_bool(state.players[1].zone_has_cards(1)).is_true()
	for z in [0, 4, 5]:
		assert_bool(state.players[1].zone_has_cards(z)).is_false()
	# Top 3 milled before the play, so a milled King Ghidorah qualifies;
	# "up to 3" battle cards with King Ghidorah.
	assert_array(_ids(p0.main_deck)).is_equal(["DECK-REST"])
	assert_array(_ids(picks[1]["matching"])).is_equal(["KG-DISC", "KG-MILL"])
	assert_int(picks[1]["min"]).is_equal(0)
	assert_int(picks[1]["max"]).is_equal(3)
	var played: Array[String] = []
	for z in range(8):
		if p0.zone_has_cards(z):
			played.append_array(_ids(p0.get_zone_stack(z)))
	played.sort()
	assert_array(played).is_equal(["KG-DISC", "KG-MILL"])
	assert_array(_ids(p0.discard_pile)).is_equal(["PLAIN", "MZ-3", "MILL-2", "MILL-3"])


func test_ebp05_019_fewer_than_three_minus_zero_does_nothing() -> void:
	var state := _ebp05_019_state([_mz("MZ-1"), _mz("MZ-2")], [Cards.battle(1, 1000, "DECK")],
			{0: Cards.battle(1, 1000, "OPP-0")})
	var input := ScriptedPlayerInput.new()
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	handler.dispatcher.trigger_when_invading(0, 3, 4)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("select_cards")).is_equal(0)
	assert_array(state.players[0].monster_stack).is_empty()
	assert_bool(state.players[1].zone_has_cards(0)).is_true()
	assert_int(state.players[0].main_deck.size()).is_equal(1)


func test_ebp05_019_the_aliens_trap_is_one_of_the_three() -> void:
	var state := _ebp05_019_state([_mz("MZ-1"), _mz("MZ-2"), Real.instance("EBP05-065")])
	var input := ScriptedPlayerInput.new()
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	handler.dispatcher.trigger_when_invading(0, 3, 4)
	await handler.check_timing.resolve()

	assert_array(state.players[0].monster_stack.map(CardUtils.base_id)).contains(["EBP05-065"])


func test_ebp05_019_declining_skips_the_rest() -> void:
	var state := _ebp05_019_state([_mz("MZ-1"), _mz("MZ-2"), _mz("MZ-3")],
			[Cards.battle(1, 1000, "DECK")], {0: Cards.battle(1, 1000, "OPP-0")})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_cards": [[]]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	handler.dispatcher.trigger_when_invading(0, 3, 4)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("select_cards")).is_equal(1)
	assert_array(state.players[0].monster_stack).is_empty()
	assert_int(state.players[0].discard_pile.size()).is_equal(3)
	assert_bool(state.players[1].zone_has_cards(0)).is_true()
	assert_int(state.players[0].main_deck.size()).is_equal(1)


# --- EBP05-026 Rodan(1964) / EBP05-029 Godzilla(1964): without a <《Mothra》>
# --- battle card in your zones, this card does not engage (rule 5.16.1) ---


func _mothra(id: String = "MOTHRA") -> Dictionary:
	return Cards.battle(3, 2000, id, [CardEnums.CardTrait.MOTHRA])


## P0 counters P1's 1000-threat monster with `card_id` (zone 2) and `others`.
func _engage_state(card_id: String, others: Dictionary = {}) -> GameState:
	var zones := {2: Real.instance(card_id)}
	zones.merge(others)
	return States.make_state({
		"p0": {"zone_cards": zones},
		"p1": {"current_monster": Cards.monster(1, 1000)},
	})


func _total_cp(state: GameState) -> int:
	var rules := States.make_rules(state)
	return int(RulesEngine.counter_numbers(rules.queries, state.players[0], state.players[1])["total_cp"])


func test_ebp05_does_not_engage_without_mothra(card_id: String, printed: int,
		test_parameters := [["EBP05-026", 7000], ["EBP05-029", 9000]]) -> void:
	# A non-Mothra partner engages; the card itself adds nothing.
	var state := _engage_state(card_id, {4: Cards.battle(2, 3000, "OTHER")})
	assert_int(state.players[0].get_total_counter_power()).is_equal(printed + 3000)
	assert_int(_total_cp(state)).is_equal(3000)


func test_ebp05_engages_with_a_mothra_battle_card_in_zones(card_id: String, printed: int,
		test_parameters := [["EBP05-026", 7000], ["EBP05-029", 9000]]) -> void:
	var state := _engage_state(card_id, {5: _mothra()})
	assert_int(_total_cp(state)).is_equal(printed + 2000)


func test_ebp05_026_mothra_outside_the_zone_tops_does_not_count() -> void:
	# In the discard pile, under another card, or on the opponent's side.
	var state := _engage_state("EBP05-026", {4: Cards.battle(2, 3000, "TOP")})
	state.players[0].discard_pile.append(_mothra("M-DISCARD"))
	state.players[0].zones[4].push_back(_mothra("M-UNDER"))
	state.players[1].zones[3] = [_mothra("M-OPP")]
	assert_int(_total_cp(state)).is_equal(3000)


func test_ebp05_026_whole_counter_power_is_left_out_but_kept() -> void:
	# EBP02-021 (monster in zone 2) gives +3000 to the adjacent rank-5 Rodan:
	# the boosted 10000 stays its counter power, none of it is added.
	var state := States.make_state({
		"p0": {"current_monster": Real.instance("EBP02-021"), "monster_zone": 2,
			"zone_cards": {2: Real.instance("EBP05-026"), 5: Cards.battle(2, 1000, "FAR")}},
		"p1": {"current_monster": Cards.monster(1, 1000)},
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var q: EffectQueries = States.make_rules(state).queries
	assert_bool(q.cannot_engage(0, 2)).is_true()
	assert_int(q.get_effective_zone_cp(0, 2)).is_equal(10000)
	assert_int(int(RulesEngine.counter_numbers(q, state.players[0], state.players[1])["total_cp"])).is_equal(1000)


func test_ebp05_026_status_only_in_its_masters_counter_phase() -> void:
	# 5.16.1: "for the counter phase of that battle card's master's turn".
	var state := _engage_state("EBP05-026")
	var q: EffectQueries = States.make_rules(state).queries
	state.current_phase = CardEnums.GamePhase.MAIN
	assert_bool(q.cannot_engage(0, 2)).is_false()
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.current_player_id = 1
	assert_bool(q.cannot_engage(0, 2)).is_false()
	state.current_player_id = 0
	assert_bool(q.cannot_engage(0, 2)).is_true()
	# The board/bot view of P0's coming counter, from any phase or turn.
	state.current_player_id = 1
	assert_bool(q.in_counter_view(0, func() -> bool: return q.cannot_engage(0, 2))).is_true()


func test_ebp05_026_board_shows_it_left_out_of_the_counter_total() -> void:
	# The board's view from P0's main phase: the CP label leaves the Rodan
	# out, the packed breakdown (what clients receive) flags its zone.
	var state := _engage_state("EBP05-026", {4: Cards.battle(2, 3000, "OTHER")})
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	var totals := ModifierBreakdown.board_totals(handler.queries, state.players.size())
	assert_int(TotalBreakdown.sum(totals["cp"][0])).is_equal(3000)
	var packed: Dictionary = ModifierBreakdown.build_board(handler, state)
	var flags := ModifierBreakdown.non_engaging_zones(packed["zone_cp"][0])
	assert_array(flags).is_equal([false, false, true, false, false, false, false, false])
	# With a Mothra battle card in play it engages: nothing is flagged.
	state.players[0].zones[5] = [_mothra()]
	packed = ModifierBreakdown.build_board(handler, state)
	assert_bool(ModifierBreakdown.non_engaging_zones(packed["zone_cp"][0]).has(true)).is_false()


func test_ebp05_026_counted_zone_cp_is_zero_for_the_bots() -> void:
	# The bots' per-zone counter value (TotalBreakdown.zone_cps) agrees with
	# counter_numbers: the non-engaging Rodan adds 0, the partner its CP.
	var state := _engage_state("EBP05-026", {4: Cards.battle(2, 3000, "OTHER")})
	var q: EffectQueries = States.make_rules(state).queries
	var counted: Array[int] = q.in_counter_view(0, func() -> Array[int]: return TotalBreakdown.zone_cps(q.totals.cp(0)))
	assert_array(counted).is_equal([0, 0, 0, 0, 3000, 0, 0, 0])
	state.players[0].zones[5] = [_mothra()]
	counted = q.in_counter_view(0, func() -> Array[int]: return TotalBreakdown.zone_cps(q.totals.cp(0)))
	assert_array(counted).is_equal([0, 0, 7000, 0, 3000, 2000, 0, 0])
