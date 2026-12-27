extends GdUnitTestSuite

## A card's own zone limit binds every play of it, by an effect too:
## EBP04-067 Godzilla Earth, "This card can only be played in zone 8."
## (JA 「これはエリア８にしか出現できない。」)
## (hunterdurbin/godzilla-sim-issue-tracker#387; the assumptions are EC-1 to
## EC-3 in comprehensive_rules/edge-cases.md). Closest rulings: Q215
## (EBP01-073) "Q: Even when played by another effect or swapped with a card
## in hand, must this card still meet its appearance conditions? A: Yes, it
## does." and Q269 (EBP02-055) "Q: If there is a mandatory effect to “play” a
## card and another effect that says it “cannot be played,” what happens? A:
## It cannot be played. In general, “cannot” takes priority."

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const EARTH := "EBP04-067"
const TOKEN := "EBP04-T01"
const ZONE_8 := 7  # index
const ONLY_ZONE_8 := "test://only_zone_8_open"


## Opponent card: p0 can play battle cards in zone 8 alone.
class OnlyZone8Open:
	extends CardEffect

	func get_blocked_opponent_zones(_ctx: EffectContext) -> Array[int]:
		return [0, 1, 2, 3, 4, 5, 6]


func _session(state: GameState, answers: Dictionary = {}) -> Dictionary:
	var input := ScriptedPlayerInput.new()
	input.answers = answers
	var s := States.make_session(state, input)
	s["state"] = state
	return s


func _teardown(s: Dictionary) -> void:
	var ah: ActionHandler = s["action_handler"]
	ah.teardown()
	var handler: EffectHandler = s["effect_handler"]
	handler.teardown()


## p1's options: SpaceGodzilla in zone 8 with 3 Crystals, so p0 can't play
## battle cards in zones 3 and 8 (EBP02-055).
func _space_godzilla() -> Dictionary:
	return {"current_monster": Real.instance("EBP02-055"), "monster_zone": 8, "zone_cards": {
		0: _crystal(0), 1: _crystal(1), 3: _crystal(2)}}


func _crystal(copy: int) -> Dictionary:
	return Real.instance("EBP02-T03", copy)


func _ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for c: Dictionary in cards:
		out.append(str(c.get("id", "")))
	return out


func _godzilla(id: String, rank: int = 7) -> Dictionary:
	return Cards.battle(rank, 5000, id, [CardEnums.CardTrait.GODZILLA])


func _top_base(player: PlayerState, zone: int) -> String:
	return CardUtils.base_id(player.get_zone_top_card(zone))


## Asserts the prompts' offered zones, one array per select_zone call.
func _assert_zone_prompts(s: Dictionary, expected: Array) -> void:
	var offered: Array = []
	for asked: Dictionary in s["input"].calls_of("select_zone"):
		offered.append(asked["valid"])
	assert_array(offered).is_equal(expected)


# --- EBP03-080 Odo Island: from the hand, "may" ---

func _odo(hand: Array, monster_zone: int, p1: Dictionary = {}, answers: Dictionary = {}) -> Dictionary:
	var state := States.make_state({"p0": {"strategy_zones": [Real.instance("EBP03-080")],
		"hand": hand, "monster_zone": monster_zone}, "p1": p1})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var s := _session(state, answers)
	var handler: EffectHandler = s["effect_handler"]
	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER)
	await handler.check_timing.resolve()
	return s


func test_odo_island_plays_it_in_zone_8_only() -> void:
	var s := await _odo([Real.instance(EARTH)], 1, {}, {"select_hand_card": [0]})
	var p0: PlayerState = s["state"].players[0]

	_assert_zone_prompts(s, [[ZONE_8]])
	assert_str(_top_base(p0, ZONE_8)).is_equal(EARTH)
	# Its <Enter> names zone 3 for the token, which has no limit of its own.
	assert_str(_top_base(p0, 2)).is_equal(TOKEN)
	_teardown(s)


func test_odo_island_does_not_offer_it_while_your_monster_is_in_zone_8() -> void:
	var s := await _odo([Real.instance(EARTH), _godzilla("GOJI")], 8, {}, {"select_hand_card": [-1]})

	var picks: Array = s["input"].calls_of("select_hand_card")
	assert_array(picks.map(func(c: Dictionary) -> Array: return c["valid"])).is_equal([[1]])
	assert_int(s["state"].players[0].hand.size()).is_equal(2)
	_teardown(s)


func test_odo_island_does_not_offer_it_while_the_opponent_blocks_zone_8() -> void:
	var s := await _odo([Real.instance(EARTH), _godzilla("GOJI")], 1, _space_godzilla(),
			{"select_hand_card": [-1]})

	var picks: Array = s["input"].calls_of("select_hand_card")
	assert_array(picks.map(func(c: Dictionary) -> Array: return c["valid"])).is_equal([[1]])
	_teardown(s)


func test_the_bot_counts_it_for_odo_island_only_while_zone_8_is_legal() -> void:
	for case: Array in [[1, true], [8, false]]:
		var state := States.make_state({"p0": {"hand": [Real.instance(EARTH)], "monster_zone": case[0]}})
		var s := _session(state)
		var handler: EffectHandler = s["effect_handler"]
		var odo := handler.registry.get_effect(Real.instance("EBP03-080"))
		assert_bool(odo.bot_can_fulfill_on_phase_start(state.players[0], state.players[1], handler)) \
				.is_equal(case[1])
		_teardown(s)


# --- ESD05-005 Engineered Future: from the discard pile, highest rank (EC-2) ---

## p0 destroys its 3 battle cards (ranks 1-3, zones 1-3) with `discard` in
## its discard pile; its monster is in `monster_zone`.
func _engineered(discard: Array, monster_zone: int, answers: Dictionary = {}) -> Dictionary:
	var state := States.make_state({"p0": {"monster_zone": monster_zone, "zone_cards": {
		0: Cards.battle(1, 1000, "R1"), 1: Cards.battle(2, 1000, "R2"), 2: Cards.battle(3, 1000, "R3")}}})
	state.players[0].add_cards_to_discard(discard)
	var s := _session(state, answers)
	var handler: EffectHandler = s["effect_handler"]
	handler.dispatcher.trigger_enter(0, Real.instance("ESD05-005"))
	await handler.check_timing.resolve()
	return s


func test_engineered_future_plays_it_in_zone_8_only() -> void:
	var s := await _engineered([Real.instance(EARTH)], 5)

	_assert_zone_prompts(s, [[ZONE_8]])
	assert_str(_top_base(s["state"].players[0], ZONE_8)).is_equal(EARTH)
	_teardown(s)


func test_engineered_future_plays_nothing_when_the_highest_rank_card_cannot_be_played() -> void:
	# EC-2: it is still the highest rank there, so the rank-6 card does not
	# qualify, and it stays in the discard pile.
	var earth := Real.instance(EARTH)
	var s := await _engineered([earth, Cards.battle(6, 5000, "SIX")], 8)
	var p0: PlayerState = s["state"].players[0]

	_assert_zone_prompts(s, [])
	assert_array(p0.get_battle_card_zone_indices()).is_empty()
	assert_array(_ids(p0.discard_pile)).contains_exactly_in_any_order([earth["id"], "SIX", "R1", "R2", "R3"])
	_teardown(s)


func test_engineered_future_offers_only_the_playable_card_of_the_highest_rank() -> void:
	# EC-2: another card shares the rank.
	var earth := Real.instance(EARTH)
	var s := await _engineered([earth, _godzilla("SEVEN")], 8, {"select_zone": [4]})
	var p0: PlayerState = s["state"].players[0]

	var searches: Array = s["input"].calls_of("search_cards")
	assert_array(searches.map(func(c: Dictionary) -> Array: return _ids(c["matching"]))).is_equal([["SEVEN"]])
	assert_str(str(p0.get_zone_top_card(4).get("id"))).is_equal("SEVEN")
	assert_array(_ids(p0.discard_pile)).contains([earth["id"]])
	_teardown(s)


## What the bot's hint says about casting it with p0's battle cards
## `zone_cards` and `discard`, its monster in `monster_zone`.
func _bot_casts(zone_cards: Dictionary, discard: Array, monster_zone: int) -> bool:
	var state := States.make_state({"p0": {"monster_zone": monster_zone}})
	var p0: PlayerState = state.players[0]
	for zone: int in zone_cards:
		var stack: Array = zone_cards[zone]
		for i in range(stack.size() - 1, -1, -1):
			p0.push_zone_card(zone, stack[i])
	p0.add_cards_to_discard(discard)
	var s := _session(state)
	var handler: EffectHandler = s["effect_handler"]
	var hint := handler.registry.get_effect(Real.instance("ESD05-005"))
	var casts: bool = hint.bot_can_fulfill_on_enter(p0, state.players[1], handler)
	_teardown(s)
	return casts


func _low(id: String, rank: int = 1) -> Dictionary:
	return Cards.battle(rank, 1000, id)


func test_the_bot_casts_engineered_future_only_for_a_card_it_could_play() -> void:
	var three := {0: [_low("A")], 1: [_low("B")], 2: [_low("C")]}
	var earth := Real.instance(EARTH)
	assert_bool(_bot_casts(three, [earth], 5)).is_true()
	assert_bool(_bot_casts(three, [earth], 8)).is_false()
	# A lower card does not qualify; one sharing the highest rank does.
	assert_bool(_bot_casts(three, [earth, _low("SIX", 6)], 8)).is_false()
	assert_bool(_bot_casts(three, [earth, _low("SEVEN", 7)], 8)).is_true()


func test_the_bot_counts_the_cards_the_three_stacks_send_to_the_discard_pile() -> void:
	# Cards under a destroyed card go to the discard pile with it.
	var earth := Real.instance(EARTH)
	var six := _low("SIX", 6)
	var three := {0: [_low("A"), earth], 1: [_low("B")], 2: [_low("C")]}
	assert_bool(_bot_casts(three, [], 5)).is_true()
	assert_bool(_bot_casts(three, [six], 8)).is_false()
	# The rank-4 stack is not among the three lowest, so its Earth stays put.
	var four := {0: [_low("D", 4), earth], 1: [_low("A")], 2: [_low("B")], 3: [_low("C")]}
	assert_bool(_bot_casts(four, [six], 8)).is_true()
	assert_bool(_bot_casts(four, [], 5)).is_false()
	# Four share the lowest rank: which three go is not known yet, so it must
	# pay off with Earth's stack among them and without.
	var tied := {0: [_low("A"), earth], 1: [_low("B")], 2: [_low("C")], 3: [_low("D")]}
	assert_bool(_bot_casts(tied, [six], 8)).is_false()
	assert_bool(_bot_casts(tied, [], 5)).is_false()
	assert_bool(_bot_casts(tied, [six], 5)).is_true()


# --- EBP05-051 Find the Anomaly!: the milled card, mandatory ---

func _anomaly(monster_zone: int) -> Dictionary:
	var state := States.make_state({"p0": {"monster_zone": monster_zone,
		"main_deck": [Real.instance(EARTH), Cards.battle(1, 1000, "NEXT")]}})
	var s := _session(state)
	var handler: EffectHandler = s["effect_handler"]
	handler.dispatcher.trigger_enter(0, Real.instance("EBP05-051"))
	await handler.check_timing.resolve()
	return s


func test_find_the_anomaly_plays_it_in_zone_8_only() -> void:
	var s := await _anomaly(7)

	_assert_zone_prompts(s, [[ZONE_8]])
	assert_str(_top_base(s["state"].players[0], ZONE_8)).is_equal(EARTH)
	_teardown(s)


func test_find_the_anomaly_leaves_it_in_the_discard_pile_while_zone_8_is_not_legal() -> void:
	var s := await _anomaly(8)
	var p0: PlayerState = s["state"].players[0]

	_assert_zone_prompts(s, [])
	assert_array(p0.discard_pile.map(CardUtils.base_id)).is_equal([EARTH])
	assert_array(p0.get_battle_card_zone_indices()).is_empty()
	_teardown(s)


# --- EBP05-058 Crystal Prison: the release (EC-3) ---

## Releases Earth (on UNDER) and any `others` (zone index -> card) from under
## Crystal Prison, with p0's monster in `monster_zone` by then.
func _release(monster_zone: int, others: Dictionary = {}, answers: Dictionary = {}) -> Dictionary:
	var zones: Dictionary = {ZONE_8: Cards.battle(2, 1000, "UNDER")}
	zones.merge(others)
	var state := States.make_state({"p0": {"strategy_zones": [Real.instance("EBP05-058")],
		"monster_zone": 1, "zone_cards": zones}})
	var p0: PlayerState = state.players[0]
	p0.push_zone_card(ZONE_8, Real.instance(EARTH))
	var s := _session(state, answers)
	var handler: EffectHandler = s["effect_handler"]
	var placed: Array[int] = []
	placed.assign(zones.keys())
	handler.place_battle_cards_under_strategy(0, placed, p0.strategy_zones[0])
	p0.monster_zone = monster_zone
	await handler.play_stacks_under_strategy(0, p0.strategy_zones[0])
	return s


func test_crystal_prison_releases_it_into_zone_8_only() -> void:
	var s := await _release(2)
	var p0: PlayerState = s["state"].players[0]

	_assert_zone_prompts(s, [[ZONE_8]])
	assert_array(p0.get_zone_stack(ZONE_8).map(CardUtils.base_id)).is_equal([EARTH, "UNDER"])
	_teardown(s)


func test_crystal_prison_discards_its_stack_while_zone_8_is_not_legal() -> void:
	var s := await _release(8)
	var p0: PlayerState = s["state"].players[0]

	_assert_zone_prompts(s, [])
	assert_array(p0.discard_pile.map(CardUtils.base_id)).contains_exactly_in_any_order([EARTH, "UNDER"])
	assert_array(p0.get_battle_card_zone_indices()).is_empty()
	_teardown(s)


func test_a_discarded_release_does_not_reopen_the_zones_already_used() -> void:
	# 5.11.1.3: the other stacks still go to different zones.
	var s := await _release(8, {1: Cards.battle(1, 1000, "A"), 2: Cards.battle(1, 1000, "B")},
			{"search_cards": [{"id": "A"}, {"id": Real.instance(EARTH)["id"]}], "select_zone": [4, 5]})

	_assert_zone_prompts(s, [[0, 1, 2, 3, 4, 5, 6], [0, 1, 2, 3, 5, 6]])
	_teardown(s)


func test_a_release_leaves_zone_8_to_the_stack_that_can_only_go_there() -> void:
	# 5.11.1.3 "they must be played to different zones if possible." / 「可能な
	# 限りそれらは互いに異なるエリアに出る必要があります。」: while Earth waits,
	# the first stack is not offered its only zone.
	var s := await _release(1, {1: Cards.battle(1, 1000, "A"), 2: Cards.battle(1, 1000, "B")},
			{"search_cards": [{"id": "A"}, {"id": Real.instance(EARTH)["id"]}], "select_zone": [4, ZONE_8, 5]})
	var p0: PlayerState = s["state"].players[0]

	_assert_zone_prompts(s, [[1, 2, 3, 4, 5, 6], [ZONE_8], [1, 2, 3, 5, 6]])
	assert_array(p0.get_battle_card_zone_indices()).contains_exactly_in_any_order([4, 5, ZONE_8])
	assert_array(p0.discard_pile).is_empty()
	_teardown(s)


func test_two_released_stacks_that_only_fit_zone_8_overload_there() -> void:
	# Different zones are not possible for these two; B still gets its own.
	var second := Real.instance(EARTH, 1)
	var s := await _release(1, {1: second, 2: Cards.battle(1, 1000, "B")},
			{"search_cards": [{"id": Real.instance(EARTH)["id"]}, {"id": second["id"]}],
			"select_zone": [ZONE_8, ZONE_8, 5]})
	var p0: PlayerState = s["state"].players[0]

	_assert_zone_prompts(s, [[ZONE_8], [ZONE_8], [1, 2, 3, 4, 5, 6]])
	assert_str(str(p0.get_zone_top_card(ZONE_8).get("id"))).is_equal(second["id"])
	_teardown(s)


func test_a_release_with_no_other_zone_may_take_the_waiting_stacks_zone() -> void:
	# Only zone 8 is open to anyone, so the first stack is offered it.
	var state := States.make_state({"p0": {"strategy_zones": [Real.instance("EBP05-058")],
		"monster_zone": 1, "zone_cards": {1: Cards.battle(1, 1000, "A"), ZONE_8: Real.instance(EARTH)}}})
	var s := _session(state, {"search_cards": [{"id": "A"}]})
	var handler: EffectHandler = s["effect_handler"]
	var p0: PlayerState = state.players[0]
	handler.place_battle_cards_under_strategy(0, [1, ZONE_8] as Array[int], p0.strategy_zones[0])
	state.players[1].current_monster["effect_script"] = ONLY_ZONE_8
	handler.registry.register_for_test(ONLY_ZONE_8, OnlyZone8Open.new(), ["get_blocked_opponent_zones"])

	await handler.play_stacks_under_strategy(0, p0.strategy_zones[0])

	_assert_zone_prompts(s, [[ZONE_8], [ZONE_8]])
	assert_str(_top_base(p0, ZONE_8)).is_equal(EARTH)
	_teardown(s)


# --- The play primitives ---

func test_an_evolve_finds_it_only_for_zone_8() -> void:
	# No printed card evolves into it; the search asks the engine all the same.
	for case: Array in [[3, []], [ZONE_8, [EARTH]]]:
		var base := Cards.battle(1, 1000, "BASE")
		base["evolution_rank"] = 7
		base["evolution_trait"] = CardEnums.CardTrait.GODZILLA
		var state := States.make_state({"p0": {"zone_cards": {case[0]: base}, "main_deck": [Real.instance(EARTH)]}})
		var s := _session(state)

		await s["effect_handler"].perform_evolution(0, case[0])

		var searches: Array = s["input"].calls_of("search_cards")
		assert_array(searches.map(func(c: Dictionary) -> Array: return c["matching"].map(CardUtils.base_id))) \
				.is_equal([case[1]])
		_teardown(s)


func test_playing_several_cards_offers_only_those_with_an_open_zone() -> void:
	var earth := Real.instance(EARTH)
	var state := States.make_state({"p0": {"monster_zone": 8}})
	var s := _session(state)
	var handler: EffectHandler = s["effect_handler"]

	var unplayed: Array[Dictionary] = await handler.play_battle_cards_in_zones(state.players[0],
			[earth, Cards.battle(1, 1000, "A")] as Array[Dictionary], "pick")

	var picks: Array = s["input"].calls_of("search_cards")
	assert_array(picks.map(func(c: Dictionary) -> Array: return _ids(c["matching"]))).is_equal([["A"]])
	assert_array(unplayed).contains_exactly([earth])
	_teardown(s)


func test_playing_several_cards_leaves_zone_8_to_the_one_that_needs_it() -> void:
	# 5.11.1.3, as the release above. With a cap (max_count) the player may
	# leave Earth out, so nothing is held for it.
	for case: Array in [[-1, [[1, 2, 3, 4, 5, 6], [ZONE_8]], 0], [1, [[1, 2, 3, 4, 5, 6, 7]], 1]]:
		var state := States.make_state({"p0": {"monster_zone": 1}})
		var s := _session(state, {"search_cards": [{"id": "A"}]})
		var handler: EffectHandler = s["effect_handler"]

		var unplayed: Array[Dictionary] = await handler.play_battle_cards_in_zones(state.players[0],
				[Cards.battle(1, 1000, "A"), Real.instance(EARTH)] as Array[Dictionary], "pick", [], false, case[0])

		_assert_zone_prompts(s, case[1])
		assert_array(unplayed).has_size(case[2])
		_teardown(s)


func test_it_overloads_zone_8_when_an_effect_plays_it_there() -> void:
	var earth := Real.instance(EARTH)
	var old := Cards.battle(2, 1000, "OLD")
	var state := States.make_state({"p0": {"hand": [earth], "zone_cards": {ZONE_8: old}}})
	var s := _session(state)
	var p0: PlayerState = state.players[0]

	assert_bool(s["effect_handler"].play_battle_card_from_hand(0, earth, 4)).is_false()
	assert_array(p0.hand).contains_exactly([earth])
	assert_bool(s["effect_handler"].play_battle_card_from_hand(0, earth, ZONE_8)).is_true()
	assert_array(p0.discard_pile).contains_exactly([old])
	_teardown(s)


# --- A refused discard card goes back to the pile ---

func test_a_searched_discard_card_with_no_legal_zone_goes_back_to_the_pile() -> void:
	# search_discard took it out; a play that never happens puts it back,
	# once, whether the player or the effect picks the zone.
	for zone: int in [-1, 4]:
		var earth := Real.instance(EARTH)
		var state := States.make_state({"p0": {"monster_zone": 8}})
		var p0: PlayerState = state.players[0]
		p0.add_to_discard(earth)
		var s := _session(state)
		var handler: EffectHandler = s["effect_handler"]
		var found := await handler.search_discard(0, CardUtils.is_battle, "pick", false)
		assert_array(p0.discard_pile).is_empty()

		assert_int(await handler.play_from_discard(0, found, zone)).is_equal(-1)

		assert_array(p0.discard_pile).contains_exactly([earth])
		_teardown(s)


func test_a_searched_discard_card_the_player_skips_goes_back_to_the_pile() -> void:
	var card := Cards.battle(1, 1000, "A")
	var state := States.make_state({})
	var p0: PlayerState = state.players[0]
	p0.add_to_discard(card)
	var s := _session(state, {"select_zone": [-1]})
	var handler: EffectHandler = s["effect_handler"]
	var found := await handler.search_discard(0, CardUtils.is_battle, "pick", false)

	assert_int(await handler.play_from_discard_or_skip(0, found, "zone")).is_equal(-1)

	assert_array(p0.discard_pile).contains_exactly([card])
	_teardown(s)


func test_chibi_godzilla_played_into_a_blocked_zone_goes_back_to_the_pile() -> void:
	# EBP02-T04 at its end phase, SpaceGodzilla blocking zone 8 (Q269).
	var chibi := Real.instance("EBP02-077")
	var token := Real.instance("EBP02-T04")
	var state := States.make_state({"p0": {"zone_cards": {4: token}}, "p1": _space_godzilla()})
	state.current_phase = CardEnums.GamePhase.END
	var p0: PlayerState = state.players[0]
	p0.add_to_discard(chibi)
	var s := _session(state, {"select_zone": [ZONE_8]})
	var handler: EffectHandler = s["effect_handler"]

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.END)
	await handler.check_timing.resolve()

	assert_array(p0.get_battle_card_zone_indices()).is_empty()
	assert_array(p0.discard_pile).contains_exactly([chibi])
	_teardown(s)
