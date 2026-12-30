extends GdUnitTestSuite

## A card's own play condition binds every play of it, by an effect too:
## EBP01-073 Godzilla Against Mechagodzilla, "This card cannot be played if you
## have 7 or fewer monster cards in your discard pile."
## (JA 「あなたの捨て札の怪獣カードが７枚以下ではこれは出現できない。」)
## (hunterdurbin/godzilla-sim-issue-tracker#393,
## hunterdurbin/godzilla-sim-issue-tracker#390). Q215 (EBP01-073): "Q: Even
## when played by another effect or swapped with a card in hand, must this card
## still meet its appearance conditions? A: Yes, it does." The same for a zone
## limit (EBP04-067): test_own_zone_limit.gd.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const KIRYU := "EBP01-073"
const NOT_MET := 7
const MET := 8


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


## `count` monster cards for the discard pile.
func _monsters(count: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(count):
		out.append(Cards.monster(1, 5000, [], "M%d" % i))
	return out


func _battles(cards: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for card in cards:
		if CardUtils.is_battle(card):
			out.append(CardUtils.base_id(card))
	return out


## The base ids each search_cards prompt let the player pick.
func _offered(s: Dictionary) -> Array:
	return s["input"].calls_of("search_cards").map(
			func(c: Dictionary) -> Array: return c["matching"].map(CardUtils.base_id))


# --- ESD05-005 Engineered Future: from the discard pile, highest rank (EC-2) ---

## p0 destroys its 3 battle cards (ranks 1-3, zones 1-3), the first with
## `under` below it, `monsters` monster cards and `discard` in the pile.
func _engineered(monsters: int, discard: Array, answers: Dictionary = {}, under: Array = []) -> Dictionary:
	var state := States.make_state({"p0": {"monster_zone": 5, "zone_cards": {
		0: Cards.battle(1, 1000, "R1"), 1: Cards.battle(2, 1000, "R2"), 2: Cards.battle(3, 1000, "R3")}}})
	var p0: PlayerState = state.players[0]
	for card: Dictionary in under:
		p0.add_card_under_zone(0, card)
	p0.add_cards_to_discard(_monsters(monsters))
	p0.add_cards_to_discard(discard)
	var s := _session(state, answers)
	var handler: EffectHandler = s["effect_handler"]
	handler.dispatcher.trigger_enter(0, Real.instance("ESD05-005"))
	await handler.check_timing.resolve()
	return s


func test_engineered_future_plays_nothing_while_the_highest_rank_card_misses_its_condition() -> void:
	# It is still the highest rank there, so the rank-6 card does not qualify.
	var s := await _engineered(NOT_MET, [Real.instance(KIRYU), Cards.battle(6, 5000, "SIX")])
	var p0: PlayerState = s["state"].players[0]

	assert_int(s["input"].count_calls("select_zone")).is_equal(0)
	assert_array(p0.get_battle_card_zone_indices()).is_empty()
	assert_array(_battles(p0.discard_pile)).contains_exactly_in_any_order([KIRYU, "SIX", "R1", "R2", "R3"])
	_teardown(s)


func test_engineered_future_plays_it_with_8_monster_cards() -> void:
	var s := await _engineered(MET, [Real.instance(KIRYU), Cards.battle(6, 5000, "SIX")], {"select_zone": [5]})
	var p0: PlayerState = s["state"].players[0]

	assert_str(CardUtils.base_id(p0.get_zone_top_card(5))).is_equal(KIRYU)
	assert_array(_battles(p0.discard_pile)).contains_exactly_in_any_order(["SIX", "R1", "R2", "R3"])
	_teardown(s)


func test_engineered_future_offers_only_the_playable_card_of_the_highest_rank() -> void:
	for case: Array in [[NOT_MET, ["SEVEN"]], [MET, [KIRYU, "SEVEN"]]]:
		var s := await _engineered(case[0], [Real.instance(KIRYU), Cards.battle(7, 5000, "SEVEN")],
				{"search_cards": [{"id": "SEVEN"}], "select_zone": [5]})
		assert_array(_offered(s)).is_equal([case[1]])
		assert_str(str(s["state"].players[0].get_zone_top_card(5).get("id"))).is_equal("SEVEN")
		_teardown(s)


func test_engineered_future_counts_a_monster_card_it_sent_to_the_discard_pile() -> void:
	# The 8th monster card lies under a card this effect destroys.
	var s := await _engineered(NOT_MET, [Real.instance(KIRYU)], {"select_zone": [5]},
			[Cards.monster(1, 5000, [], "UNDER")])

	assert_str(CardUtils.base_id(s["state"].players[0].get_zone_top_card(5))).is_equal(KIRYU)
	_teardown(s)


func test_the_bot_casts_engineered_future_only_for_a_card_it_could_play() -> void:
	# [monster cards, other battle cards in the pile, casts]
	for case: Array in [[NOT_MET, [], false], [MET, [], true],
			[NOT_MET, [Cards.battle(6, 5000, "SIX")], false],
			[NOT_MET, [Cards.battle(7, 5000, "SEVEN")], true]]:
		var state := States.make_state({"p0": {"monster_zone": 5, "zone_cards": {
			0: Cards.battle(1, 1000, "A"), 1: Cards.battle(1, 1000, "B"), 2: Cards.battle(1, 1000, "C")}}})
		var p0: PlayerState = state.players[0]
		p0.add_cards_to_discard(_monsters(case[0]))
		p0.add_cards_to_discard([Real.instance(KIRYU)] + case[1])
		var s := _session(state)
		var handler: EffectHandler = s["effect_handler"]
		var hint := handler.registry.get_effect(Real.instance("ESD05-005"))

		assert_bool(hint.bot_can_fulfill_on_enter(p0, state.players[1], handler)).is_equal(case[2])
		_teardown(s)


# --- EBP05-051 Investigate the Anomaly!: the milled card, mandatory ---

func test_find_the_anomaly_plays_it_only_with_8_monster_cards() -> void:
	for count: int in [NOT_MET, MET]:
		var state := States.make_state({"p0": {"monster_zone": 7,
			"main_deck": [Real.instance(KIRYU), Cards.battle(1, 1000, "NEXT")]}})
		var p0: PlayerState = state.players[0]
		p0.add_cards_to_discard(_monsters(count))
		var s := _session(state, {"select_zone": [3]})
		var handler: EffectHandler = s["effect_handler"]

		handler.dispatcher.trigger_enter(0, Real.instance("EBP05-051"))
		await handler.check_timing.resolve()

		var played: bool = count == MET
		assert_int(s["input"].count_calls("select_zone")).is_equal(1 if played else 0)
		assert_bool(p0.zone_has_cards(3)).is_equal(played)
		assert_array(_battles(p0.discard_pile)).is_equal([] if played else [KIRYU])
		_teardown(s)


# --- EBP05-058 Crystal Prison: the release (EC-3) ---

func test_crystal_prison_releases_it_only_with_8_monster_cards() -> void:
	for count: int in [NOT_MET, MET]:
		var state := States.make_state({"p0": {"strategy_zones": [Real.instance("EBP05-058")],
			"zone_cards": {4: Cards.battle(2, 1000, "UNDER")}}})
		var p0: PlayerState = state.players[0]
		p0.push_zone_card(4, Real.instance(KIRYU))
		p0.add_cards_to_discard(_monsters(count))
		var s := _session(state, {"select_zone": [3]})
		var handler: EffectHandler = s["effect_handler"]
		handler.place_battle_cards_under_strategy(0, [4] as Array[int], p0.strategy_zones[0])

		await handler.play_stacks_under_strategy(0, p0.strategy_zones[0])

		var stack: Array[String] = [KIRYU, "UNDER"]
		if count == MET:
			assert_array(p0.get_zone_stack(3).map(CardUtils.base_id)).is_equal(stack)
			assert_array(_battles(p0.discard_pile)).is_empty()
		else:
			assert_int(s["input"].count_calls("select_zone")).is_equal(0)
			assert_array(p0.get_battle_card_zone_indices()).is_empty()
			assert_array(_battles(p0.discard_pile)).contains_exactly_in_any_order(stack)
		_teardown(s)


# --- Effects that already asked: EBP04-077, EBP03-080 ---

func test_akane_offers_zone_8_only_with_8_monster_cards() -> void:
	for count: int in [NOT_MET, MET]:
		var state := States.make_state({"p0": {"main_deck": [Real.instance(KIRYU),
			Cards.battle(1, 1000, "A"), Cards.battle(1, 1000, "B")]}})
		var p0: PlayerState = state.players[0]
		p0.add_cards_to_discard(_monsters(count))
		var s := _session(state, {"search_cards": [{"id": Real.instance(KIRYU)["id"]}], "choose_option": [0]})
		var handler: EffectHandler = s["effect_handler"]

		handler.dispatcher.trigger_enter(0, Real.instance("EBP04-077"))
		await handler.check_timing.resolve()

		assert_int(s["input"].count_calls("choose_option")).is_equal(1 if count == MET else 0)
		assert_bool(p0.zone_has_cards(7)).is_equal(count == MET)
		assert_int(p0.hand.size()).is_equal(0 if count == MET else 1)
		_teardown(s)


func test_odo_island_offers_it_only_with_8_monster_cards() -> void:
	for case: Array in [[NOT_MET, [1]], [MET, [0, 1]]]:
		var other := Cards.battle(7, 5000, "GOJI", [CardEnums.CardTrait.GODZILLA])
		var state := States.make_state({"p0": {"strategy_zones": [Real.instance("EBP03-080")],
			"hand": [Real.instance(KIRYU), other]}})
		state.current_phase = CardEnums.GamePhase.COUNTER
		state.players[0].add_cards_to_discard(_monsters(case[0]))
		var s := _session(state, {"select_hand_card": [-1]})
		var handler: EffectHandler = s["effect_handler"]

		handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER)
		await handler.check_timing.resolve()

		var picks: Array = s["input"].calls_of("select_hand_card")
		assert_array(picks.map(func(c: Dictionary) -> Array: return c["valid"])).is_equal([case[1]])
		_teardown(s)


# --- The play primitives and the Play action ---

func test_no_zone_is_legal_while_the_condition_is_not_met() -> void:
	for count: int in [NOT_MET, MET]:
		var state := States.make_state({})
		state.players[0].add_cards_to_discard(_monsters(count))
		var s := _session(state)
		var handler: EffectHandler = s["effect_handler"]
		assert_array(handler.legal_play_zones(0, Real.instance(KIRYU))).has_size(7 if count == MET else 0)
		# "Any card" is not limited by it.
		assert_array(handler.legal_play_zones(0, {})).has_size(7)
		_teardown(s)


func test_an_effect_play_leaves_the_card_in_its_area_while_the_condition_is_not_met() -> void:
	var card := Real.instance(KIRYU)
	for area: String in ["hand", "deck", "discard"]:
		var state := States.make_state({})
		var p0: PlayerState = state.players[0]
		p0.add_cards_to_discard(_monsters(NOT_MET))
		var s := _session(state)
		var handler: EffectHandler = s["effect_handler"]
		match area:
			"hand":
				p0.add_to_hand(card)
				assert_bool(handler.play_battle_card_from_hand(0, card, 4)).is_false()
				assert_array(p0.hand).contains_exactly([card])
			"deck":
				assert_bool(handler.play_battle_card_from_deck(0, card, 4)).is_false()
				assert_array(p0.main_deck).contains_exactly([card])
			"discard":
				p0.add_to_discard(card)
				var found := await handler.search_discard(0, CardUtils.is_battle, "pick", false)
				assert_int(await handler.play_from_discard(0, found, 4)).is_equal(-1)
				assert_array(_battles(p0.discard_pile)).is_equal([KIRYU])
		assert_array(p0.get_battle_card_zone_indices()).is_empty()
		_teardown(s)


func test_playing_several_cards_offers_only_those_that_may_be_played() -> void:
	var card := Real.instance(KIRYU)
	var state := States.make_state({})
	state.players[0].add_cards_to_discard(_monsters(NOT_MET))
	var s := _session(state)

	var unplayed: Array[Dictionary] = await s["effect_handler"].play_battle_cards_in_zones(state.players[0],
			[card, Cards.battle(1, 1000, "A")] as Array[Dictionary], "pick")

	assert_array(_offered(s)).is_equal([["A"]])
	assert_array(unplayed).contains_exactly([card])
	_teardown(s)


func test_an_evolve_finds_it_only_with_8_monster_cards() -> void:
	# No printed card evolves into it; the search asks the engine all the same.
	for case: Array in [[NOT_MET, []], [MET, [KIRYU]]]:
		var base := Cards.battle(1, 1000, "BASE")
		base["evolution_rank"] = 7
		base["evolution_trait"] = CardEnums.CardTrait.MECHAGODZILLA
		var state := States.make_state({"p0": {"zone_cards": {3: base}, "main_deck": [Real.instance(KIRYU)]}})
		state.players[0].add_cards_to_discard(_monsters(case[0]))
		var s := _session(state)

		await s["effect_handler"].perform_evolution(0, 3)

		assert_array(_offered(s)).is_equal([case[1]])
		_teardown(s)


func test_the_play_action_refuses_it_while_the_condition_is_not_met() -> void:
	for count: int in [NOT_MET, MET]:
		var state := States.make_state({"p0": {"hand": [Real.instance(KIRYU)]}, "p1": {"monster_zone": 8}})
		var p0: PlayerState = state.players[0]
		p0.add_cards_to_discard(_monsters(count))
		var s := _session(state)
		var rules: RulesEngine = s["rules"]
		assert_array(rules.get_playable_battle_cards(p0, state.players[1])).has_size(1 if count == MET else 0)

		await s["action_handler"].plays.play_battle_card(0, 4, state)

		assert_bool(p0.zone_has_cards(4)).is_equal(count == MET)
		assert_int(p0.hand.size()).is_equal(0 if count == MET else 1)
		_teardown(s)
