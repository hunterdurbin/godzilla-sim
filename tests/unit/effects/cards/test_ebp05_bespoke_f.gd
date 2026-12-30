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


# --- EBP05-052: Cocoon Threads Across the Sky — <Opponent's Turn> with 2+ of
# --- your battle cards in zones, the opponent's rank ≤6 battle cards cannot
# --- engage your monster (current field rank,
# --- hunterdurbin/godzilla-sim-issue-tracker#65 row 5) ---


func _silk_state(own_battle_cards: int, current_player_id: int = 0) -> GameState:
	# P1 holds Cocoon Threads; P0 counters on its own turn with a rank-6 and a
	# rank-7 card.
	var p1_zones: Dictionary = {}
	for i in range(own_battle_cards):
		p1_zones[2 + i] = Cards.battle(1, 1000, "P1_%d" % i)
	var state := States.make_state({"current_player_id": current_player_id,
		"p0": {"monster_zone": 1, "zone_cards": {1: Cards.battle(6, 6000, "SIX"), 2: Cards.battle(7, 7000, "SEVEN")}},
		"p1": {"monster_zone": 1, "zone_cards": p1_zones, "strategy_zones": [Real.instance("EBP05-052")]}})
	state.current_phase = CardEnums.GamePhase.COUNTER
	return state


func test_ebp05_052_rank_6_or_lower_cannot_engage_with_2_battle_cards() -> void:
	var state := _silk_state(2)
	var queries: EffectQueries = _handler(state).queries

	assert_bool(queries.cannot_engage(0, 1)).is_true()
	assert_bool(queries.cannot_engage(0, 2)).is_false()
	var why: Dictionary = queries.non_engagement_source(0, 1)
	assert_int(int(why.get("owner", -1))).is_equal(1)
	assert_str(CardUtils.base_id(why.get("card", {}))).is_equal("EBP05-052")


func test_ebp05_052_needs_2_of_your_battle_cards() -> void:
	var state := _silk_state(1)

	assert_bool(_handler(state).queries.cannot_engage(0, 1)).is_false()


func test_ebp05_052_reads_the_current_field_rank() -> void:
	# A rank-7 card whose field rank is lowered to 6 cannot engage either.
	var state := _silk_state(2)
	var lowerer := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "LOWERER")
	lowerer["effect_script"] = "test://lowers_field_rank"
	state.players[1].current_monster = lowerer
	var handler := _handler(state)
	handler.registry.register_for_test("test://lowers_field_rank", LowersFieldRank.new(),
			["get_opponent_field_rank_modifier"])

	assert_bool(handler.queries.cannot_engage(0, 2)).is_true()


# --- EBP05-059: Relentless Menace — <Opponent's Turn> when the opponent's
# --- effect discards a Destoroyah battle card from your hand, you may play it ---


func _destoroyah(id: String = "DESTO", rank: int = 7) -> Dictionary:
	return Cards.battle(rank, 7000, id, [CardEnums.CardTrait.DESTOROYAH])


func _discard_by(handler: EffectHandler, discarder_id: int, victim_id: int, cards: Array[Dictionary]) -> void:
	# The discard happens inside an ability of `discarder_id`.
	var source := Cards.strategy(1, "DISCARDER")
	await handler.check_timing.run_effect(discarder_id, source, func() -> void:
		handler.mover.discard_from_hand(victim_id, cards, CardMover.DiscardCause.EFFECT))
	await handler.check_timing.resolve()


func test_ebp05_059_plays_a_destoroyah_discarded_by_the_opponents_effect() -> void:
	# Rank 7 against an opponent monster in zone 1: its rank is ignored.
	var desto := _destoroyah()
	var state := States.make_state({"current_player_id": 0,
		"p1": {"monster_zone": 1, "hand": [desto], "strategy_zones": [Real.instance("EBP05-059")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [4]}
	var handler := _handler(state, input)

	await _discard_by(handler, 0, 1, [desto] as Array[Dictionary])

	assert_array(_ids(state.players[1].get_zone_stack(4))).is_equal(["DESTO"])
	assert_array(state.players[1].discard_pile).is_empty()


func test_ebp05_059_may_decline() -> void:
	var desto := _destoroyah()
	var state := States.make_state({"current_player_id": 0,
		"p1": {"monster_zone": 1, "hand": [desto], "strategy_zones": [Real.instance("EBP05-059")]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [-1]}
	var handler := _handler(state, input)

	await _discard_by(handler, 0, 1, [desto] as Array[Dictionary])

	assert_array(_ids(state.players[1].discard_pile)).is_equal(["DESTO"])


func test_ebp05_059_ignores_your_own_effects_and_other_cards() -> void:
	# Own effect discard, and a non-Destoroyah card discarded by the opponent.
	var desto := _destoroyah()
	var other := Cards.battle(2, 2000, "OTHER")
	var state := States.make_state({"current_player_id": 0,
		"p1": {"monster_zone": 1, "hand": [desto, other], "strategy_zones": [Real.instance("EBP05-059")]}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _discard_by(handler, 1, 1, [desto] as Array[Dictionary])
	await _discard_by(handler, 0, 1, [other] as Array[Dictionary])

	assert_int(input.count_calls("select_zone")).is_equal(0)
	assert_array(_ids(state.players[1].discard_pile)).contains_exactly_in_any_order(["DESTO", "OTHER"])


func test_ebp05_059_only_on_the_opponents_turn() -> void:
	var desto := _destoroyah()
	var state := States.make_state({"current_player_id": 1,
		"p1": {"monster_zone": 1, "hand": [desto], "strategy_zones": [Real.instance("EBP05-059")]}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await _discard_by(handler, 0, 1, [desto] as Array[Dictionary])

	assert_int(input.count_calls("select_zone")).is_equal(0)


# --- EBP05-060: Bonds of Kinship ---


func _rank_iv_godzilla() -> Dictionary:
	return Cards.monster(4, 12000, [CardEnums.CardTrait.GODZILLA], "G4")


func test_ebp05_060_can_be_activated_ignoring_its_rank_with_a_rank_iv_godzilla() -> void:
	# Rank 7 with the monster in zone 2: playable only by its own text.
	var bond := Real.instance("EBP05-060")
	var state := States.make_state({"p0": {"hand": [bond], "monster_zone": 2,
		"current_monster": _rank_iv_godzilla()}})
	var rules: RulesEngine = _session(state)["rules"]

	assert_array(rules.get_playable_strategy_cards(state.players[0])).is_equal([0])


func test_ebp05_060_needs_rank_iv_and_godzilla_to_ignore_its_rank() -> void:
	for monster: Dictionary in [Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "G3"),
			Cards.monster(4, 12000, [CardEnums.CardTrait.MOTHRA], "M4")]:
		var state := States.make_state({"p0": {"hand": [Real.instance("EBP05-060")], "monster_zone": 2,
			"current_monster": monster}})
		var rules: RulesEngine = _session(state)["rules"]
		assert_array(rules.get_playable_strategy_cards(state.players[0])).is_empty()


func test_ebp05_060_adds_10000_to_the_total_with_an_offspring_battle_card() -> void:
	var state := States.make_state({"p0": {"strategy_zones": [Real.instance("EBP05-060")],
		"zone_cards": {3: Cards.battle(2, 2000, "LITTLE", [CardEnums.CardTrait.LITTLE_GODZILLA])}}})
	var queries: EffectQueries = _handler(state).queries

	assert_int((TotalBreakdown.sum(queries.totals.cp(0)) - queries.game_state.players[0].get_total_counter_power())).is_equal(10000)
	state.players[0].zones[3][0]["traits"] = [CardEnums.CardTrait.GODZILLA]
	assert_int((TotalBreakdown.sum(queries.totals.cp(0)) - queries.game_state.players[0].get_total_counter_power())).is_equal(0)


func test_ebp05_060_your_godzilla_monster_loses_its_abilities_on_the_opponents_turn() -> void:
	# EBP05-005 (Godzilla, <Overlord>) topmost: on the opponent's turn it has
	# lost its abilities, so it can be ranked up on; on your turn it has them.
	var overlord := Real.instance("EBP05-005")
	var state := States.make_state({"current_player_id": 1,
		"p0": {"current_monster": overlord, "strategy_zones": [Real.instance("EBP05-060")],
			"monster_deck": [Cards.monster(int(overlord.get("rank", 4)) + 1, 15000, [CardEnums.CardTrait.GODZILLA], "NEXT")]}})
	var session := _session(state)
	var queries: EffectQueries = session["effect_handler"].queries

	assert_bool(queries.has_abilities(overlord)).is_false()
	assert_bool(EnterZone.can_play_monster_on_top(state.players[0], queries)).is_true()
	state.current_player_id = 0
	assert_bool(queries.has_abilities(overlord)).is_true()
	assert_bool(EnterZone.can_play_monster_on_top(state.players[0], queries)).is_false()


func test_ebp05_060_leaves_a_non_godzilla_monster_its_abilities() -> void:
	var monster := Cards.monster(2, 7000, [CardEnums.CardTrait.MOTHRA], "MOTHRA")
	var state := States.make_state({"current_player_id": 1,
		"p0": {"current_monster": monster, "strategy_zones": [Real.instance("EBP05-060")]}})

	assert_bool(_handler(state).queries.has_abilities(monster)).is_true()


# --- EBP05-064: Operation Narukami ---


func test_ebp05_064_adds_2_rage_if_your_monster_invaded_this_turn() -> void:
	for invaded: bool in [true, false]:
		var narukami := Real.instance("EBP05-064")
		var state := States.make_state({"p0": {"hand": [narukami], "has_invaded_this_turn": invaded}})
		var handler := _handler(state)

		handler.play_strategy_from_effect(0, narukami)
		await handler.check_timing.resolve()

		assert_int(state.players[0].rage).is_equal(2 if invaded else 0)


func test_ebp05_064_adds_5000_on_your_turn_with_a_ghidorah_monster() -> void:
	for case: Array in [[CardEnums.CardTrait.GHIDORAH, 0, 5000], [CardEnums.CardTrait.KING_GHIDORAH, 0, 5000],
			[CardEnums.CardTrait.GODZILLA, 0, 0], [CardEnums.CardTrait.KING_GHIDORAH, 1, 0]]:
		var state := States.make_state({"current_player_id": case[1],
			"p0": {"current_monster": Cards.monster(2, 7000, [case[0]], "MON"),
				"strategy_zones": [Real.instance("EBP05-064")]}})
		assert_int((TotalBreakdown.sum(_handler(state).totals.cp(0)) - _handler(state).game_state.players[0].get_total_counter_power())) \
			.override_failure_message(str(case)).is_equal(case[2])


# --- EBP05-065: M Space Hunter Nebula Aliens' Trap — <Opponent's Turn> battle
# --- cards in the opponent's hand get +1 rank ---


func test_ebp05_065_raises_the_opponents_hand_battle_cards_on_their_turn() -> void:
	# P1's monster in zone 3: a rank-3 battle card no longer fits (4 > 3).
	var state := States.make_state({"current_player_id": 0,
		"p0": {"hand": [Cards.battle(3, 3000, "THREE"), Cards.battle(2, 2000, "TWO")]},
		"p1": {"monster_zone": 3, "strategy_zones": [Real.instance("EBP05-065")]}})
	var rules: RulesEngine = _session(state)["rules"]

	assert_array(rules.get_playable_battle_cards(state.players[0], state.players[1])).is_equal([1])


func test_ebp05_065_does_nothing_on_its_owners_turn_or_to_strategy_cards() -> void:
	var state := States.make_state({"current_player_id": 1,
		"p0": {"hand": [Cards.battle(3, 3000, "THREE")], "monster_zone": 3},
		"p1": {"monster_zone": 3, "strategy_zones": [Real.instance("EBP05-065")]}})
	var queries: EffectQueries = _handler(state).queries

	assert_int(queries.get_play_rank_modifier(0, state.players[0].hand[0])).is_equal(0)
	state.current_player_id = 0
	assert_int(queries.get_play_rank_modifier(0, Cards.strategy(3, "STRAT"))).is_equal(0)
	assert_int(queries.get_play_rank_modifier(0, state.players[0].hand[0])).is_equal(1)


class CannotBePlayed:
	extends CardEffect
	func can_be_played(_ctx: EffectContext) -> bool:
		return false


func test_ebp05_065_counts_only_cards_its_raise_keeps_out() -> void:
	# THREE is kept out by the +1; RESTRICTED would be out anyway (its own
	# play restriction), so the raise decided nothing for it.
	var restricted := Cards.battle(3, 3000, "RESTRICTED")
	restricted["effect_script"] = "test://cannot_be_played"
	var state := States.make_state({"current_player_id": 0,
		"p0": {"hand": [Cards.battle(3, 3000, "THREE"), restricted]},
		"p1": {"monster_zone": 3, "strategy_zones": [Real.instance("EBP05-065")]}})
	var session := _session(state)
	session["effect_handler"].registry.register_for_test("test://cannot_be_played", CannotBePlayed.new(),
			["can_be_played"])
	var rules: RulesEngine = session["rules"]

	assert_array(rules.get_battle_cards_raised_out_by_opponent(state.players[0], state.players[1])).is_equal([0])
