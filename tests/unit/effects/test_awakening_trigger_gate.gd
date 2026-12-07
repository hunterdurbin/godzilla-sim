extends GdUnitTestSuite

## <Awakening N> on an automatic ability is checked when the ability triggers,
## not when it resolves (12.4.2, 10.3.3, 10.6.2, 10.6.7; ADR 0004,
## hunterdurbin/godzilla-sim-issue-tracker#81). The cards declare it as
## TRIGGER_FILTERS "awakening": N, and EffectModule.has_trigger reads it. Each
## case moves the master's monster between the trigger and the check timing
## that resolves it. An ability that triggered while Awakening held resolves
## after the monster falls back. An ability that could not trigger stays
## untriggered when the monster gets there later.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")


func _session(state: GameState, input: PlayerInput = null) -> EffectHandler:
	return States.make_session(state, input)["effect_handler"]


func _hand(n: int, prefix: String = "H") -> Array:
	var cards: Array = []
	for i in range(n):
		cards.append(Cards.battle(1, 1000, "%s%d" % [prefix, i]))
	return cards


## Trigger `fire` with the monster in `trigger_zone`, move the monster to
## `resolve_zone`, then resolve the check timing.
func _trigger_then_move(handler: EffectHandler, state: GameState, pid: int, trigger_zone: int,
		resolve_zone: int, fire: Callable) -> void:
	state.players[pid].set_monster_zone(trigger_zone)
	fire.call()
	state.players[pid].set_monster_zone(resolve_zone)
	await handler.check_timing.resolve()


# --- <Enter> abilities on battle cards ---


# EBP01-019: <Awakening6> <Enter> If played from your hand, search for up to 2 <Kamacuras>.
func test_ebp01_019(trigger_zone: int, resolve_zone: int, searches: int,
		_test_parameters := [[6, 3, 1], [5, 7, 0]]) -> void:
	var card := Real.instance("EBP01-019")
	var state := States.make_state({"p0": {"monster_zone": trigger_zone, "zone_cards": {0: card},
		"main_deck": [Real.instance("EBP01-019", 1)]}})
	var input := ScriptedPlayerInput.new()
	var handler := _session(state, input)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_enter(0, card))

	assert_int(mini(input.count_calls("search_cards"), 1)).is_equal(searches)


# EBP01-069: <Awakening6> <Enter> Draw 2 cards, then discard 2 cards.
func test_ebp01_069(trigger_zone: int, resolve_zone: int, deck_left: int,
		_test_parameters := [[6, 3, 0], [5, 7, 2]]) -> void:
	var card := Real.instance("EBP01-069")
	var state := States.make_state({"p0": {"monster_zone": trigger_zone, "zone_cards": {0: card}, "main_deck": _hand(2, "D")}})
	var handler := _session(state)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_enter(0, card))

	assert_int(state.players[0].main_deck.size()).is_equal(deck_left)


# EBP03-037: <Awakening8> <Enter> Increase your monster card's <Rage> by 1.
func test_ebp03_037(trigger_zone: int, resolve_zone: int, rage: int,
		_test_parameters := [[8, 5, 1], [7, 8, 0]]) -> void:
	var card := Real.instance("EBP03-037")
	var state := States.make_state({"p0": {"monster_zone": trigger_zone, "zone_cards": {0: card}}})
	var handler := _session(state)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_enter(0, card))

	assert_int(state.players[0].rage).is_equal(rage)


# EBP03-046: <Awakening4> <Enter> If "Star Falcon" is in your zones, choose one:
# destroy 1 opponent strategy card, or reduce the opponent's <Rage> by 1.
func test_ebp03_046(trigger_zone: int, resolve_zone: int, opp_rage: int,
		_test_parameters := [[4, 2, 1], [3, 5, 2]]) -> void:
	var card := Real.instance("EBP03-046")
	var state := States.make_state({
		"p0": {"monster_zone": trigger_zone, "zone_cards": {6: card, 7: Real.instance("EBP03-043")}},
		"p1": {"rage": 2},
	})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [0]}
	var handler := _session(state, input)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_enter(0, card))

	assert_int(state.players[1].rage).is_equal(opp_rage)


# EBP03-052: <Awakening6> <Enter> If there are no cards under this card, search
# for "Land Moguera" and "Star Falcon" and place them under it.
func test_ebp03_052(trigger_zone: int, resolve_zone: int, stack: int,
		_test_parameters := [[6, 3, 2], [5, 7, 1]]) -> void:
	var card := Real.instance("EBP03-052")
	var land := Real.instance("EBP03-046")
	var state := States.make_state({"p0": {"monster_zone": trigger_zone, "zone_cards": {0: card}, "main_deck": [land]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{"id": land.get("id")}]}
	var handler := _session(state, input)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_enter(0, card))

	assert_int(state.players[0].get_zone_stack(0).size()).is_equal(stack)


# EBP04-040: <Awakening 6> <Enter> With a <Rodan> and a <King Caesar> battle card
# in your zones, increase your monster card's <Rage> by 3.
func test_ebp04_040(trigger_zone: int, resolve_zone: int, rage: int,
		_test_parameters := [[6, 4, 3], [5, 7, 0]]) -> void:
	var card := Real.instance("EBP04-040")
	var state := States.make_state({"p0": {"monster_zone": trigger_zone, "zone_cards": {
		0: card,
		1: Cards.battle(2, 1000, "RODAN", [CardEnums.CardTrait.RODAN]),
		2: Cards.battle(2, 1000, "CAESAR", [CardEnums.CardTrait.KING_CAESAR]),
	}}})
	var handler := _session(state)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_enter(0, card))

	assert_int(state.players[0].rage).is_equal(rage)


# ESD02-009: <Awakening4> <Enter> If this card is in zone 8, reduce your
# opponent's <Rage> by 1.
func test_esd02_009(trigger_zone: int, resolve_zone: int, opp_rage: int,
		_test_parameters := [[4, 2, 1], [3, 5, 2]]) -> void:
	var card := Real.instance("ESD02-009")
	var state := States.make_state({"p0": {"monster_zone": trigger_zone, "zone_cards": {7: card}}, "p1": {"rage": 2}})
	var handler := _session(state)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_enter(0, card))

	assert_int(state.players[1].rage).is_equal(opp_rage)


# --- Phase-start abilities ---


# EBP02-012: <Awakening4> At the beginning of your main phase, if there are 2 or
# more cards under this card, counter your opponent's monster card.
func test_ebp02_012(trigger_zone: int, resolve_zone: int, opp_zone: int,
		_test_parameters := [[4, 2, 4], [3, 5, 7]]) -> void:
	var state := States.make_state({
		"p0": {"monster_zone": trigger_zone, "zone_cards": {7: Real.instance("EBP02-012")}},
		"p1": {"monster_zone": 7, "monster_deck": Cards.monster_line()},
	})
	state.players[0].zones[7].append(Cards.strategy(2, "U1"))
	state.players[0].zones[7].append(Cards.strategy(2, "U2"))
	var handler := _session(state)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.MAIN))

	assert_int(state.players[1].monster_zone).is_equal(opp_zone)


# EBP03-001: <Awakening4> At the beginning of your end phase, you may discard 1
# rank 5 or higher battle card. If you do, this card advances 1 zone.
func test_ebp03_001(trigger_zone: int, resolve_zone: int, final_zone: int,
		_test_parameters := [[5, 2, 3], [3, 5, 5]]) -> void:
	var state := States.make_state({"p0": {"monster_zone": trigger_zone, "current_monster": Real.instance("EBP03-001"),
		"hand": [Cards.battle(5, 3000, "R5")]}})
	state.current_phase = CardEnums.GamePhase.END
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [0]}
	var handler := _session(state, input)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.END))

	assert_int(state.players[0].monster_zone).is_equal(final_zone)


# EBP03-002: <Opponent's Turn> <Awakening4> At the beginning of the counter
# phase, discard a rank 5+ battle card to gain 1 Rage. <Awakening8> At the
# beginning of your counter phase, the same for 2 Rage.
func test_ebp03_002(turn_player: int, trigger_zone: int, resolve_zone: int, rage: int,
		_test_parameters := [[1, 4, 2, 1], [1, 3, 5, 0], [0, 8, 5, 2], [0, 7, 8, 0]]) -> void:
	var state := States.make_state({
		"current_player_id": turn_player,
		"p0": {"monster_zone": trigger_zone, "current_monster": Real.instance("EBP03-002"), "hand": [Cards.battle(5, 3000, "R5")]},
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [0]}
	var handler := _session(state, input)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER))

	assert_int(state.players[0].rage).is_equal(rage)


# EBP03-003 / EBP03-005: <Awakening8> At the beginning of your counter phase,
# discard a rank 5+ battle card to gain Rage and destroy the opponent's
# low-rank battle cards.
func test_ebp03_003_and_005(card_id: String, trigger_zone: int, resolve_zone: int, rage: int,
		_test_parameters := [["EBP03-003", 8, 5, 2], ["EBP03-003", 7, 8, 0],
			["EBP03-005", 8, 5, 3], ["EBP03-005", 7, 8, 0]]) -> void:
	var state := States.make_state({"p0": {"monster_zone": trigger_zone, "current_monster": Real.instance(card_id),
		"hand": [Cards.battle(5, 3000, "R5")]}})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [0]}
	var handler := _session(state, input)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER))

	assert_int(state.players[0].rage).is_equal(rage)


# EBP03-043: <Awakening4> At the beginning of your counter phase, you may place
# this card under a "Land Moguera" in your zones to search for a <Moguera>.
func test_ebp03_043(trigger_zone: int, resolve_zone: int, prompts: int,
		_test_parameters := [[4, 2, 1], [3, 5, 0]]) -> void:
	var state := States.make_state({"p0": {"monster_zone": trigger_zone, 
		"zone_cards": {0: Real.instance("EBP03-043"), 5: Real.instance("EBP03-046")}}})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [-1]}
	var handler := _session(state, input)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER))

	assert_int(input.count_calls("select_zone")).is_equal(prompts)


# EBP04-008: <Awakening 8> At the beginning of your counter phase, your opponent
# discards down to 3 cards.
func test_ebp04_008(trigger_zone: int, resolve_zone: int, opp_hand: int,
		_test_parameters := [[8, 5, 3], [7, 8, 5]]) -> void:
	var state := States.make_state({
		"p0": {"monster_zone": trigger_zone, "current_monster": Real.instance("EBP04-008")},
		"p1": {"hand": _hand(5)},
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var handler := _session(state)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER))

	assert_int(state.players[1].hand.size()).is_equal(opp_hand)


# EBP04-014: <Opponent's Turn> <Awakening 6> At the beginning of the counter
# phase, with 2+ battle cards in your zones, you may discard 1 battle card.
func test_ebp04_014(trigger_zone: int, resolve_zone: int, prompts: int,
		_test_parameters := [[6, 4, 1], [5, 7, 0]]) -> void:
	var state := States.make_state({
		"current_player_id": 1,
		"p0": {"monster_zone": trigger_zone, "current_monster": Real.instance("EBP04-014"), "hand": _hand(1),
			"zone_cards": {0: Cards.battle(1, 1000, "Z0"), 1: Cards.battle(1, 1000, "Z1")}},
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [-1]}
	var handler := _session(state, input)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.COUNTER))

	assert_int(input.count_calls("select_hand_card")).is_equal(prompts)


# --- Other automatic abilities ---


# EBP01-043: <Awakening4> When you successfully counter your opponent's monster
# card, with 5+ monster cards in your discard pile, destroy all of the
# opponent's rank 6 or lower battle cards.
func test_ebp01_043(trigger_zone: int, resolve_zone: int, destroyed: bool,
		_test_parameters := [[4, 2, true], [3, 5, false]]) -> void:
	var state := States.make_state({
		"current_player_id": 1,
		"p0": {"monster_zone": trigger_zone, "current_monster": Real.instance("EBP01-043")},
		"p1": {"zone_cards": {1: Cards.battle(6, 5000, "R6")}},
	})
	for i in range(5):
		state.players[0].discard_pile.append(Cards.monster(1, 5000, [], "DM%d" % i))
	var handler := _session(state)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_counter_success(0, 1))

	assert_bool(state.players[1].zone_has_cards(1)).is_equal(not destroyed)


# EBP02-005: <Your Turn> <Awakening6> Whenever this card's <Rage> is increased,
# with a strategy card in play, your opponent discards down to 3 cards.
func test_ebp02_005(trigger_zone: int, resolve_zone: int, opp_hand: int,
		_test_parameters := [[6, 3, 3], [5, 7, 5]]) -> void:
	var state := States.make_state({
		"p0": {"monster_zone": trigger_zone, "current_monster": Real.instance("EBP02-005"),
			"strategy_zones": [Cards.strategy(2, "P0-STRAT")]},
		"p1": {"hand": _hand(5)},
	})
	var handler := _session(state)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_rage_changed(0, 0, 1))

	assert_int(state.players[1].hand.size()).is_equal(opp_hand)


# EBP03-063: <Your Turn> <Awakening4> When your monster card is played, you may
# play this card from your discard pile. Already decided when the monster is
# played (the discard-play collector); the declaration moves the gate to
# has_trigger without changing behaviour.
func test_ebp03_063(trigger_zone: int, resolve_zone: int, played: bool,
		_test_parameters := [[4, 2, true], [3, 5, false]]) -> void:
	var card := Real.instance("EBP03-063")
	var state := States.make_state()
	state.players[0].discard_pile.append(card)
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [2]}
	var handler := _session(state, input)

	await _trigger_then_move(handler, state, 0, trigger_zone, resolve_zone,
			func() -> void: handler.dispatcher.trigger_monster_played(0, {}, state.players[0].current_monster))

	assert_bool(state.players[0].discard_pile.is_empty()).is_equal(played)


# --- The gate is declared data the engine reads ---


func test_every_automatic_awakening_ability_declares_its_threshold() -> void:
	var handler := _session(States.make_state())
	var expected := {
		"EBP01-019": ["on_enter", 6], "EBP01-043": ["on_counter_success", 4],
		"EBP01-069": ["on_enter", 6], "EBP02-005": ["on_rage_changed", 6],
		"EBP02-012": ["on_phase_start", 4], "EBP03-001": ["on_phase_start", 4],
		"EBP03-003": ["on_phase_start", 8], "EBP03-005": ["on_phase_start", 8],
		"EBP03-037": ["on_enter", 8], "EBP03-043": ["on_phase_start", 4],
		"EBP03-046": ["on_enter", 4], "EBP03-052": ["on_enter", 6],
		"EBP03-063": ["can_play_from_discard_on_monster_played", 4],
		"EBP04-008": ["on_phase_start", 8], "EBP04-014": ["on_phase_start", 6],
		"EBP04-040": ["on_enter", 6], "ESD02-009": ["on_enter", 4],
	}
	for card_id: String in expected:
		var method: String = expected[card_id][0]
		var filter := handler.registry.get_trigger_filter(Real.instance(card_id), method)
		assert_int(int(filter.get("awakening", 0))) \
			.override_failure_message("%s %s: awakening %s" % [card_id, method, filter.get("awakening")]) \
			.is_equal(int(expected[card_id][1]))
	var two := handler.registry.get_trigger_filter(Real.instance("EBP03-002"), "on_phase_start")
	assert_dict(two.get("awakening", {})).is_equal({"own_turn": 8, "opponent_turn": 4})


func test_condition_keywords_are_declared_on_automatic_abilities_only() -> void:
	# EffectModule._condition_keywords_pass reads the live turn, not a counter
	# view: only EffectQueries applies one (in_counter_view), and it asks
	# has_trigger of continuous-ability virtuals only. A keyword declared on
	# one of those would be read under a view; EBP03-002's per-turn
	# "awakening" would then pick the live turn's ability
	# (hunterdurbin/godzilla-sim-issue-tracker#96).
	var offenders: Array[String] = []
	var declared := 0
	var root := "res://scripts/effects"
	for set_dir in DirAccess.get_directories_at(root):
		for file in DirAccess.get_files_at("%s/%s" % [root, set_dir]):
			if not file.ends_with(".gd"):
				continue
			var path := "%s/%s/%s" % [root, set_dir, file]
			var filters: Dictionary = (load(path) as Script).get_script_constant_map().get("TRIGGER_FILTERS", {})
			for method: String in filters:
				if not TriggerFilters.has_condition_keyword(filters[method]):
					continue
				declared += 1
				if not (method.begins_with("on_") or method == "can_play_from_discard_on_monster_played"):
					offenders.append("%s:%s" % [file, method])
	assert_int(declared).is_greater(0)
	assert_array(offenders).is_empty()


func test_a_card_in_no_area_is_checked_against_the_master_it_is_given() -> void:
	# An Evolve card is announced (EnterZone._announce_evolution) before it
	# lands, so no area holds it: the caller names its master.
	var card := Real.instance("EBP01-069")
	var handler := _session(States.make_state({"p0": {"monster_zone": 6}}))

	assert_bool(handler.dispatcher.has_trigger(card, "on_enter")).is_false()
	assert_bool(handler.dispatcher.has_trigger(card, "on_enter", 0)).is_true()
	assert_bool(handler.dispatcher.has_trigger(card, "on_enter", 1)).is_false()
