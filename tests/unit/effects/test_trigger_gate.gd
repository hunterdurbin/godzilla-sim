extends GdUnitTestSuite

## TriggerGate (ADR 0006; hunterdurbin/godzilla-sim-issue-tracker#113): the one
## answer to "does this printed ability trigger now?" for every filtered
## CardEffect method. Callers describe what happened in a TriggerEvent; the
## gate evaluates each declared key generically, from TriggerEvent's
## SUPPORTED_KEYS table, in the order of hunterdurbin/godzilla-sim-issue-tracker#112:
## static keys, condition keywords, once per turn, lose abilities, then the
## card's ability_applies hook.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const PATH := "test://gate_probe"
## The probe card sits in zone 8 (index 7), clear of both monsters.
const PROBE_ZONE_IDX := 7


## A card effect that records every ability_applies call and can refuse one
## ability by index.
class Probe:
	extends CardEffect
	var refused: Array[int] = []
	var asked: Array[String] = []
	var resolved: Array[int] = []
	func ability_applies(_ctx: EffectContext, event: TriggerEvent, ability: int) -> bool:
		asked.append("%s:%d" % [event.method, ability])
		return ability not in refused
	func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
		resolved.append(ctx.ability)
	func can_monster_invade(_ctx: EffectContext) -> bool:
		return false


## Counts its Rage-reset resolutions and leaves the reset alone (0).
class RageResetProbe:
	extends CardEffect
	var calls: int = 0
	func on_rage_reset(_ctx: EffectContext) -> int:
		calls += 1
		return 0


## {state, gate, card, probe, notes, registry} for one method's abilities,
## on a fresh state: player 0's turn, MAIN, both monsters in zone 1, the
## probe card in player 0's zone 8. `notes` collects note_loss calls.
func _fixture(method: String, abilities: Array, queries: EffectQueries = null,
		state: GameState = null) -> Dictionary:
	var card := Cards.battle(1, 1000, "PROBE")
	card["effect_script"] = PATH
	if state == null:
		state = States.make_state({"p0": {"zone_cards": {PROBE_ZONE_IDX: card}}})
	var registry := EffectRegistry.new() if queries == null else queries.registry
	var probe := Probe.new()
	var filters: Dictionary = {}
	if not abilities.is_empty():
		filters[method] = abilities
	registry.register_for_test(PATH, probe, [method], filters)
	var notes: Array[String] = []
	var note_loss := func(owner_id: int, source: Dictionary) -> void:
		notes.append("p%d %s" % [owner_id, source.get("id", "")])
	var make_ctx := func(owner_id: int, card_data: Dictionary) -> EffectContext:
		return EffectContext.create(state, owner_id, card_data, null)
	var gate := TriggerGate.new(state, registry, queries, note_loss, make_ctx)
	return {"state": state, "gate": gate, "card": card, "probe": probe, "notes": notes,
			"registry": registry}


## Player 0's event for `method` on its own MAIN phase, every field set to a
## value no case below treats as passing or failing on its own.
func _event(method: String) -> TriggerEvent:
	return TriggerEvent.new(method).for_master(0).in_turn(0, CardEnums.GamePhase.MAIN) \
			.rage(0, 0).caused_by(-1).by_player(0).about(Cards.battle(1, 1000, "OTHER")) \
			.from_effect(false).from_deck(false).at_zone(-1).targeting(0)


func _triggers(f: Dictionary, event: TriggerEvent) -> bool:
	var gate: TriggerGate = f["gate"]
	if TriggerEvent.is_query(event.method):
		return gate.applies(f["card"], event)
	return not gate.matches(f["card"], event).is_empty()


# --- One case per declarable key: a value, and how to make it pass / fail ---


## key -> {"value": declared value, "pass": Callable(f, event), "fail": Callable(f, event)}.
## A Callable may change the event or the fixture's board.
func _cases() -> Dictionary:
	var godzilla := Cards.battle(1, 1000, "GODZILLA", [CardEnums.CardTrait.GODZILLA])
	return {
		"phase": {"value": CardEnums.GamePhase.MAIN,
			"pass": func(_f: Dictionary, _e: TriggerEvent) -> void: pass,
			"fail": func(_f: Dictionary, e: TriggerEvent) -> void: e.in_turn(0, CardEnums.GamePhase.END)},
		"own_turn": {"value": true,
			"pass": func(_f: Dictionary, _e: TriggerEvent) -> void: pass,
			"fail": func(_f: Dictionary, e: TriggerEvent) -> void: e.in_turn(1, CardEnums.GamePhase.MAIN)},
		"direction": {"value": "increase",
			"pass": func(_f: Dictionary, e: TriggerEvent) -> void: e.rage(0, 2),
			"fail": func(_f: Dictionary, e: TriggerEvent) -> void: e.rage(2, 1)},
		"played_from_hand": {"value": true,
			"pass": func(_f: Dictionary, _e: TriggerEvent) -> void: pass,
			"fail": func(_f: Dictionary, e: TriggerEvent) -> void: e.from_effect(true)},
		"caused_by_opponent": {"value": true,
			"pass": func(_f: Dictionary, e: TriggerEvent) -> void: e.caused_by(1),
			"fail": func(_f: Dictionary, e: TriggerEvent) -> void: e.caused_by(0)},
		"played_by_opponent": {"value": true,
			"pass": func(_f: Dictionary, e: TriggerEvent) -> void: e.by_player(1),
			"fail": func(_f: Dictionary, _e: TriggerEvent) -> void: pass},
		"returned_by_opponent": {"value": true,
			"pass": func(_f: Dictionary, e: TriggerEvent) -> void: e.by_player(1),
			"fail": func(_f: Dictionary, _e: TriggerEvent) -> void: pass},
		"played_from_deck": {"value": true,
			"pass": func(_f: Dictionary, e: TriggerEvent) -> void: e.from_deck(true),
			"fail": func(_f: Dictionary, _e: TriggerEvent) -> void: pass},
		"invaded_by_opponent": {"value": true,
			"pass": func(_f: Dictionary, e: TriggerEvent) -> void: e.by_player(1),
			"fail": func(_f: Dictionary, _e: TriggerEvent) -> void: pass},
		"subject_trait": {"value": CardEnums.CardTrait.GODZILLA,
			"pass": func(_f: Dictionary, e: TriggerEvent) -> void: e.about(godzilla),
			"fail": func(_f: Dictionary, _e: TriggerEvent) -> void: pass},
		"card_type": {"value": "strategy",
			"pass": func(_f: Dictionary, e: TriggerEvent) -> void: e.about(Cards.strategy()),
			"fail": func(_f: Dictionary, _e: TriggerEvent) -> void: pass},
		"source_card_type": {"value": "monster",
			"pass": func(_f: Dictionary, e: TriggerEvent) -> void: e.about(Cards.monster()),
			"fail": func(_f: Dictionary, _e: TriggerEvent) -> void: pass},
		# The probe card is in zone 8: moving it to zone 7 fails "zone": 8.
		"zone": {"value": PROBE_ZONE_IDX + 1,
			"pass": func(_f: Dictionary, _e: TriggerEvent) -> void: pass,
			"fail": func(f: Dictionary, _e: TriggerEvent) -> void:
				var p0: PlayerState = f["state"].players[0]
				p0.push_zone_card(PROBE_ZONE_IDX - 1, p0.clear_zone(PROBE_ZONE_IDX)[0])},
		# The number of the zone the monster arrived in, 1-8.
		"reached_zone": {"value": 8,
			"pass": func(_f: Dictionary, e: TriggerEvent) -> void: e.at_zone(7),
			"fail": func(_f: Dictionary, e: TriggerEvent) -> void: e.at_zone(6)},
		# Player 0's monster is in zone 1 (index 0): its column is index 0 on
		# its own board and indices 4 and 5 across.
		"column": {"value": "monster",
			"pass": func(_f: Dictionary, e: TriggerEvent) -> void:
				e.at_zone(4 if e.method == "on_opponent_zone_card_destroyed" else 0),
			"fail": func(_f: Dictionary, e: TriggerEvent) -> void: e.at_zone(1)},
		"target_is_owner": {"value": true,
			"pass": func(_f: Dictionary, _e: TriggerEvent) -> void: pass,
			"fail": func(_f: Dictionary, e: TriggerEvent) -> void: e.targeting(1)},
		"dominate": {"value": true,
			"pass": func(_f: Dictionary, _e: TriggerEvent) -> void: pass,
			"fail": func(f: Dictionary, _e: TriggerEvent) -> void: f["state"].players[1].set_monster_zone(2)},
		"awakening": {"value": 2,
			"pass": func(f: Dictionary, _e: TriggerEvent) -> void: f["state"].players[0].set_monster_zone(2),
			"fail": func(_f: Dictionary, _e: TriggerEvent) -> void: pass},
		"once_per_turn": {"value": true,
			"pass": func(_f: Dictionary, _e: TriggerEvent) -> void: pass,
			"fail": func(f: Dictionary, e: TriggerEvent) -> void:
				var state: GameState = f["state"]
				state.players[0].note_ability_activated(
						TriggerGate.ability_key(f["card"], e.method, 0), state.turn_number)},
	}


func test_every_supported_key_of_every_method_passes_and_fails() -> void:
	var cases := _cases()
	var tried := 0
	for method: String in TriggerEvent.SUPPORTED_KEYS:
		var keys := TriggerEvent.supported_keys(method)
		assert_bool(keys.is_empty()).override_failure_message("%s declares no key" % method).is_false()
		for key: String in keys:
			assert_bool(cases.has(key)).override_failure_message("no case for key %s" % key).is_true()
			if not cases.has(key):
				continue
			var case: Dictionary = cases[key]
			for outcome: String in ["pass", "fail"]:
				var f := _fixture(method, [{key: case["value"]}])
				var event := _event(method)
				(case[outcome] as Callable).call(f, event)
				assert_bool(_triggers(f, event)) \
					.override_failure_message("%s {%s: %s} should %s" % [method, key, case["value"], outcome]) \
					.is_equal(outcome == "pass")
				tried += 1
	assert_int(tried).is_greater(60)


func test_the_table_names_the_eight_query_virtuals() -> void:
	var queries: Array[String] = []
	for method: String in TriggerEvent.SUPPORTED_KEYS:
		if TriggerEvent.is_query(method):
			queries.append(method)
	queries.sort()
	assert_array(queries).is_equal(["can_be_destroyed", "can_monster_advance", "can_monster_invade",
		"get_strategy_hand_rank_modifier", "on_would_be_destroyed",
		"prevents_opponent_monster_move", "prevents_rage_reduction", "protects_card_from_destruction"])
	for method: String in queries:
		for key: String in ["dominate", "awakening", "once_per_turn"]:
			assert_bool(TriggerEvent.supported_keys(method).has(key)) \
				.override_failure_message("%s: %s" % [method, key]).is_false()


func test_every_supported_method_is_in_the_trigger_map_generator() -> void:
	## A virtual missing from generate_trigger_map.sh's METHODS never reaches
	## trigger_map.gd, so its declared abilities would silently never trigger.
	var script_text := FileAccess.get_file_as_string("res://scripts/effects/generate_trigger_map.sh")
	var start := script_text.find("METHODS=(")
	var end := script_text.find("\n)", start)
	assert_int(start).is_greater_equal(0)
	var listed := script_text.substr(start, end - start).split(" ", false)
	var names: Dictionary = {}
	for token in listed:
		for part in token.split("\n", false):
			names[part.strip_edges()] = true
	for method: String in TriggerEvent.SUPPORTED_KEYS:
		if TriggerEvent.is_automatic(method):
			assert_bool(names.has(method)).override_failure_message(method).is_true()


# --- Matches ---


func test_an_undeclared_method_is_one_unfiltered_ability() -> void:
	var f := _fixture("on_phase_start", [])

	var found: Array[TriggerMatch] = f["gate"].matches(f["card"], _event("on_phase_start"))

	assert_int(found.size()).is_equal(1)
	assert_int(found[0].ability).is_equal(0)
	assert_int(found[0].ctx.ability).is_equal(0)
	assert_str(found[0].ctx.card_data.get("id")).is_equal("PROBE")
	assert_int(found[0].ctx.owner.player_id).is_equal(0)
	assert_str(found[0].once_per_turn_key).is_empty()
	assert_bool(found[0].per_step).is_false()


func test_a_method_the_script_does_not_override_never_matches() -> void:
	var f := _fixture("on_phase_start", [])

	assert_array(f["gate"].matches(f["card"], _event("on_phase_end"))).is_empty()


func test_each_printed_ability_matches_on_its_own() -> void:
	var f := _fixture("on_phase_start", [{"own_turn": false}, {"own_turn": true}, {}])

	var found: Array[TriggerMatch] = f["gate"].matches(f["card"], _event("on_phase_start"))

	assert_int(found.size()).is_equal(2)
	if found.size() != 2:
		return
	assert_int(found[0].ability).is_equal(1)
	assert_int(found[0].ctx.ability).is_equal(1)
	assert_int(found[1].ability).is_equal(2)
	assert_int(found[1].ctx.ability).is_equal(2)
	assert_bool(found[0].ctx == found[1].ctx).is_false()


func test_a_declared_key_whose_event_field_is_unset_does_not_match() -> void:
	var f := _fixture("on_rage_changed", [{"direction": "increase"}])
	var event := TriggerEvent.new("on_rage_changed").for_master(0).in_turn(0, CardEnums.GamePhase.MAIN)

	assert_bool(event.has("old_value")).is_false()
	assert_array(f["gate"].matches(f["card"], event)).is_empty()
	assert_array(f["probe"].asked).is_empty()


func test_an_event_without_its_master_matches_nothing() -> void:
	var f := _fixture("on_phase_start", [])
	var event := TriggerEvent.new("on_phase_start").in_turn(0, CardEnums.GamePhase.MAIN)

	assert_array(f["gate"].matches(f["card"], event)).is_empty()


func test_a_key_the_method_cannot_read_does_not_match() -> void:
	var f := _fixture("on_phase_start", [{"direction": "increase"}])

	assert_array(f["gate"].matches(f["card"], _event("on_phase_start").rage(0, 1))).is_empty()


func test_caused_by_opponent_matches_neither_value_for_a_rule() -> void:
	for value: bool in [true, false]:
		var f := _fixture("on_destroy", [{"caused_by_opponent": value}])
		assert_bool(_triggers(f, _event("on_destroy").caused_by(-1))).is_false()
		assert_bool(_triggers(f, _event("on_destroy").caused_by(0 if not value else 1))).is_true()


func test_condition_keywords_read_the_master_named_by_the_event() -> void:
	# A card in no area (an Evolve card announced before it lands): the
	# event names its master.
	var f := _fixture("on_enter", [{"awakening": 3}])
	var state: GameState = f["state"]
	state.players[0].set_monster_zone(3)
	var card := Cards.battle(1, 1000, "NOWHERE")
	card["effect_script"] = PATH

	assert_int(f["gate"].matches(card, _event("on_enter").for_master(0)).size()).is_equal(1)
	assert_array(f["gate"].matches(card, _event("on_enter").for_master(1))).is_empty()


func test_both_condition_keywords_must_hold() -> void:
	# <Awakening 4> and <Dominate> on one ability: [own zone, opponent zone, triggers].
	for c: Array in [[4, 4, true], [4, 5, false], [3, 2, false]]:
		var f := _fixture("on_enter", [{"awakening": 4, "dominate": true}])
		f["state"].players[0].set_monster_zone(c[0])
		f["state"].players[1].set_monster_zone(c[1])
		assert_bool(_triggers(f, _event("on_enter"))).override_failure_message(str(c)).is_equal(c[2])


# --- Once per turn and the Rage split ---


func test_once_per_turn_keys_name_the_card_method_and_ability() -> void:
	var f := _fixture("on_phase_start", [{"once_per_turn": true}, {"once_per_turn": true}])

	var found: Array[TriggerMatch] = f["gate"].matches(f["card"], _event("on_phase_start"))

	assert_int(found.size()).is_equal(2)
	if found.size() != 2:
		return
	assert_str(found[0].once_per_turn_key).is_equal("PROBE:on_phase_start")
	assert_str(found[1].once_per_turn_key).is_equal("PROBE:on_phase_start:1")


func test_once_per_turn_drops_only_the_ability_that_activated() -> void:
	var f := _fixture("on_phase_start", [{"once_per_turn": true}, {"once_per_turn": true}])
	var state: GameState = f["state"]
	state.players[0].note_ability_activated("PROBE:on_phase_start:1", state.turn_number)

	var found: Array[TriggerMatch] = f["gate"].matches(f["card"], _event("on_phase_start"))

	assert_int(found.size()).is_equal(1)
	if found.size() == 1:
		assert_int(found[0].ability).is_equal(0)


func test_an_increase_watcher_splits_per_point_unless_once_per_turn() -> void:
	var cases := [
		["on_rage_changed", {"direction": "increase"}, true],
		["on_rage_changed", {"direction": "decrease"}, false],
		["on_rage_changed", {}, false],
		["on_rage_changed", {"direction": "increase", "once_per_turn": true}, false],
		["on_opponent_rage_changed", {"direction": "increase"}, false],
	]
	for c: Array in cases:
		var f := _fixture(c[0], [c[1]])
		var event := _event(c[0]).rage(0, 2) if c[1].get("direction", "") != "decrease" \
				else _event(c[0]).rage(2, 0)
		var found: Array[TriggerMatch] = f["gate"].matches(f["card"], event)
		assert_int(found.size()).override_failure_message("%s %s" % [c[0], c[1]]).is_equal(1)
		if found.size() == 1:
			assert_bool(found[0].per_step).override_failure_message("%s %s" % [c[0], c[1]]).is_equal(c[2])


# --- Lose abilities ---


## A strategy card that makes its master's topmost monster lose its abilities.
class Silencer:
	extends CardEffect
	func makes_lose_abilities(ctx: EffectContext, card: Dictionary) -> bool:
		return card.get("id", "") == ctx.owner.current_monster.get("id", "")


## A fixture whose probe is player 0's silenced monster card, read through a
## real EffectQueries.
func _silenced(method: String, abilities: Array) -> Dictionary:
	var monster := Cards.monster(2, 7000, [CardEnums.CardTrait.GODZILLA], "PROBE")
	monster["effect_script"] = PATH
	var silencer := Cards.strategy(1, "SILENCER")
	silencer["effect_script"] = "test://silencer"
	var state := States.make_state({"p0": {"current_monster": monster, "strategy_zones": [silencer]}})
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	handler.registry.register_for_test("test://silencer", Silencer.new(), ["makes_lose_abilities"])
	var f := _fixture(method, abilities, handler.queries, state)
	f["card"] = monster
	return f


func test_a_lost_ability_that_would_trigger_is_noted_once() -> void:
	var f := _silenced("on_phase_start", [{"own_turn": true}, {}])

	assert_array(f["gate"].matches(f["card"], _event("on_phase_start"))).is_empty()
	assert_array(f["notes"]).is_equal(["p0 SILENCER"])
	assert_array(f["probe"].asked).is_empty()


func test_a_lost_ability_its_keys_would_drop_notes_nothing() -> void:
	for ability: Dictionary in [{"own_turn": false}, {"dominate": true, "phase": CardEnums.GamePhase.END}]:
		var f := _silenced("on_phase_start", [ability])
		f["state"].players[1].set_monster_zone(2)
		assert_array(f["gate"].matches(f["card"], _event("on_phase_start"))).is_empty()
		assert_array(f["notes"]).override_failure_message(str(ability)).is_empty()


func test_a_query_of_a_lost_ability_never_notes() -> void:
	var f := _silenced("can_monster_invade", [{"own_turn": true}])

	assert_bool(f["gate"].applies(f["card"], _event("can_monster_invade"))).is_false()
	assert_array(f["notes"]).is_empty()


func test_once_per_turn_is_checked_before_lose_abilities() -> void:
	var f := _silenced("on_phase_start", [{"once_per_turn": true}])
	var state: GameState = f["state"]
	state.players[0].note_ability_activated("PROBE:on_phase_start", state.turn_number)

	assert_array(f["gate"].matches(f["card"], _event("on_phase_start"))).is_empty()
	assert_array(f["notes"]).is_empty()


# --- The card's ability_applies hook ---


func test_ability_applies_runs_last_and_drops_only_its_ability() -> void:
	var f := _fixture("on_phase_start", [{"own_turn": false}, {}, {}])
	f["probe"].refused = [2] as Array[int]

	var found: Array[TriggerMatch] = f["gate"].matches(f["card"], _event("on_phase_start"))

	assert_array(f["probe"].asked).is_equal(["on_phase_start:1", "on_phase_start:2"])
	assert_int(found.size()).is_equal(1)
	if found.size() == 1:
		assert_int(found[0].ability).is_equal(1)


func test_ability_applies_gates_a_query_too() -> void:
	var f := _fixture("can_monster_invade", [])
	assert_bool(f["gate"].applies(f["card"], _event("can_monster_invade"))).is_true()
	f["probe"].refused = [0] as Array[int]
	assert_bool(f["gate"].applies(f["card"], _event("can_monster_invade"))).is_false()


func test_matches_and_applies_refuse_each_others_methods() -> void:
	var auto := _fixture("on_phase_start", [])
	assert_bool(auto["gate"].applies(auto["card"], _event("on_phase_start"))).is_false()
	var query := _fixture("can_monster_invade", [])
	assert_array(query["gate"].matches(query["card"], _event("can_monster_invade"))).is_empty()


# --- Event factories: the turn the caller's view sees ---


func test_a_query_reads_the_counter_views_turn() -> void:
	# A <Your Turn> "cannot invade" on player 1's strategy: live it is player
	# 0's turn; player 1's counter view sees player 1's turn.
	var strategy := Cards.strategy(1, "PROBE")
	strategy["effect_script"] = PATH
	var state := States.make_state({"p1": {"strategy_zones": [strategy]}})
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	handler.registry.register_for_test(PATH, Probe.new(), ["can_monster_invade"],
			{"can_monster_invade": [{"own_turn": true}]})
	var queries := handler.queries

	assert_bool(queries.is_own_invasion_blocked(1)).is_false()
	assert_bool(queries.in_counter_view(1, func() -> bool: return queries.is_own_invasion_blocked(1))).is_true()


func test_the_dispatcher_submits_one_entry_per_matched_ability() -> void:
	var card := Cards.battle(1, 1000, "PROBE")
	card["effect_script"] = PATH
	var state := States.make_state({"p0": {"zone_cards": {PROBE_ZONE_IDX: card}}})
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	var probe := Probe.new()
	handler.registry.register_for_test(PATH, probe, ["on_phase_start"],
			{"on_phase_start": [{"phase": CardEnums.GamePhase.MAIN}, {}, {"own_turn": false}]})

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.MAIN)
	await handler.check_timing.resolve()

	probe.resolved.sort()
	assert_array(probe.resolved).is_equal([0, 1])


func test_once_per_turn_works_on_any_automatic_method() -> void:
	var card := Cards.battle(1, 1000, "PROBE")
	card["effect_script"] = PATH
	var state := States.make_state({"p0": {"zone_cards": {PROBE_ZONE_IDX: card}}})
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	var probe := Probe.new()
	handler.registry.register_for_test(PATH, probe, ["on_phase_start"],
			{"on_phase_start": [{"once_per_turn": true}]})

	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.MAIN)
	await handler.check_timing.resolve()
	handler.dispatcher.trigger_phase_start(CardEnums.GamePhase.MAIN)
	await handler.check_timing.resolve()

	assert_array(probe.resolved).is_equal([0])


func test_once_per_turn_is_recorded_on_a_rage_reset() -> void:
	# apply_rage_reset resolves on the spot, without standby: the gate's
	# once-per-turn record must still be written there.
	var card := Cards.battle(1, 1000, "PROBE")
	card["effect_script"] = PATH
	var state := States.make_state({"p0": {"zone_cards": {PROBE_ZONE_IDX: card}}})
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	var probe := RageResetProbe.new()
	handler.registry.register_for_test(PATH, probe, ["on_rage_reset"],
			{"on_rage_reset": [{"once_per_turn": true}]})

	await handler.dispatcher.apply_rage_reset(0)
	await handler.dispatcher.apply_rage_reset(0)

	assert_int(probe.calls).is_equal(1)


func test_once_per_turn_is_recorded_on_an_on_the_spot_destroy() -> void:
	# A card destroyed by an effect resolves its own on_destroy on the spot.
	var card := Cards.battle(1, 1000, "PROBE")
	card["effect_script"] = PATH
	var state := States.make_state({"p0": {"zone_cards": {PROBE_ZONE_IDX: card}}})
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	handler.registry.register_for_test(PATH, Probe.new(), ["on_destroy"],
			{"on_destroy": [{"once_per_turn": true}]})

	await handler.destruction.destroy_zones(state.players[0], [PROBE_ZONE_IDX] as Array[int])

	assert_bool(state.players[0].ability_activated_in_turn(
			TriggerGate.ability_key(card, "on_destroy", 0), state.turn_number)).is_true()


func test_a_master_outside_the_players_matches_nothing() -> void:
	var f := _fixture("on_phase_start", [{"dominate": true}])
	var gate: TriggerGate = f["gate"]
	assert_array(gate.matches(f["card"], _event("on_phase_start").for_master(2))).is_empty()


func test_a_dict_shaped_declaration_fails_closed() -> void:
	# `const ON_PHASE_START_ABILITIES := {"own_turn": false}` (a dict, not a
	# list) must not run as one unfiltered ability.
	var f := _fixture("on_phase_start", [])
	var registry: EffectRegistry = f["registry"]
	registry.register_for_test(PATH, f["probe"], ["on_phase_start"], {"on_phase_start": {"own_turn": false}})
	assert_array(registry.get_abilities(f["card"], "on_phase_start")).is_empty()
	assert_bool(_triggers(f, _event("on_phase_start"))).is_false()


func test_a_non_dict_entry_never_reaches_the_gate() -> void:
	var f := _fixture("on_phase_start", [])
	var registry: EffectRegistry = f["registry"]
	registry.register_for_test(PATH, f["probe"], ["on_phase_start"], {"on_phase_start": [{}, "own_turn"]})
	assert_array(registry.get_abilities(f["card"], "on_phase_start")).is_empty()
	assert_bool(_triggers(f, _event("on_phase_start"))).is_false()


# --- validate: the registry runs it when it caches a script ---


## One declaration per error kind (hunterdurbin/godzilla-sim-issue-tracker#112
## rows 10 and 11, and the closed value sets): {declarations, overrides, a
## word the one error must name}.
func _bad_declarations() -> Array:
	var main := CardEnums.GamePhase.MAIN
	return [
		[{"on_burst_discard": [{}]}, ["on_burst_discard"], "not a filtered method"],
		[{"on_enter": [{}]}, ["on_crush"], "does not override"],
		[{"on_enter": {"played_from_hand": true}}, ["on_enter"], "list"],
		[{"on_enter": []}, ["on_enter"], "no ability"],
		[{"on_enter": [{"played_from_hand": true}, "awakening"]}, ["on_enter"], "ability 1"],
		[{"on_phase_start": [{"column": "monster"}]}, ["on_phase_start"], "unknown key"],
		[{"can_be_destroyed": [{"dominate": true}]}, ["can_be_destroyed"], "automatic"],
		[{"can_monster_invade": [{"awakening": 4}]}, ["can_monster_invade"], "automatic"],
		[{"protects_card_from_destruction": [{"once_per_turn": true}]},
				["protects_card_from_destruction"], "automatic"],
		[{"can_be_destroyed": [{}, {"own_turn": true}]}, ["can_be_destroyed"], "one ability"],
		[{"on_phase_start": [{"phase": main, "awakening": {"own_turn": 8, "opponent_turn": 4}}]},
				["on_phase_start"], "awakening"],
		[{"on_hand_card_discarded": [{"card_type": "battel"}]}, ["on_hand_card_discarded"], "card_type"],
		[{"on_opponent_draw": [{"source_card_type": "spell"}]}, ["on_opponent_draw"], "source_card_type"],
		[{"on_ally_zone_card_destroyed": [{"column": "row"}]}, ["on_ally_zone_card_destroyed"], "column"],
		[{"on_rage_changed": [{"direction": "up"}]}, ["on_rage_changed"], "direction"],
		[{"on_battle_card_played": [{"subject_trait": "Godzilla"}]}, ["on_battle_card_played"], "subject_trait"],
		[{"on_enter": [{"played_from_hand": 1}]}, ["on_enter"], "played_from_hand"],
		[{"on_destroy": [{"caused_by_opponent": "yes"}]}, ["on_destroy"], "caused_by_opponent"],
		[{"on_phase_start": [{"own_turn": 0}]}, ["on_phase_start"], "own_turn"],
		[{"on_rage_changed": [{"dominate": "true"}]}, ["on_rage_changed"], "dominate"],
		[{"on_rage_changed": [{"once_per_turn": 1}]}, ["on_rage_changed"], "once_per_turn"],
		[{"on_opponent_draw": [{"zone": "8"}]}, ["on_opponent_draw"], "zone"],
		[{"on_monster_reached_zone": [{"reached_zone": "8"}]}, ["on_monster_reached_zone"], "reached_zone"],
		[{"on_monster_advance": [{"reached_zone": 8}]}, ["on_monster_advance"], "unknown key"],
		[{"on_phase_start": [{"phase": "main"}]}, ["on_phase_start"], "phase"],
		[{"on_phase_start": [{"awakening": true}]}, ["on_phase_start"], "awakening"],
	]


func test_validate_names_each_bad_declaration() -> void:
	for bad: Array in _bad_declarations():
		var errors := TriggerGate.validate(bad[0], bad[1])
		assert_int(errors.size()) \
			.override_failure_message("%s: expected one error, got %s" % [bad[0], errors]) \
			.is_equal(1)
		if errors.size() == 1:
			assert_str(errors[0]).contains(bad[2])


func test_validate_passes_good_declarations() -> void:
	var main := CardEnums.GamePhase.MAIN
	assert_array(TriggerGate.validate({}, [])).is_empty()
	assert_array(TriggerGate.validate({
		"on_phase_start": [{"phase": main, "own_turn": false, "awakening": 4}, {"phase": main, "awakening": 8}],
		"on_rage_changed": [{"direction": "both", "once_per_turn": true, "dominate": true}],
		"on_hand_card_discarded": [{"card_type": "strategy"}],
		"on_opponent_zone_card_destroyed": [{"column": "monster"}],
		"can_be_destroyed": [{"own_turn": true, "caused_by_opponent": true}],
		"on_battle_card_played": [{"played_by_opponent": false, "played_from_deck": true,
				"subject_trait": CardEnums.CardTrait.GODZILLA}],
		"on_opponent_draw": [{"zone": 8}],
	}, ["on_phase_start", "on_rage_changed", "on_hand_card_discarded",
			"on_opponent_zone_card_destroyed", "can_be_destroyed", "on_battle_card_played",
			"on_opponent_draw"])).is_empty()


func test_every_declarable_key_has_exactly_one_value_check() -> void:
	# A key in AUTOMATIC_KEYS or any method's SUPPORTED_KEYS is type-checked
	# (KEY_TYPES) or closed-set-checked (KEY_VALUES), never both and never
	# neither: a key in neither would let a wrong value through validate.
	var keys := {}
	for key: String in TriggerEvent.AUTOMATIC_KEYS:
		keys[key] = true
	for method: String in TriggerEvent.SUPPORTED_KEYS:
		for key: String in (TriggerEvent.SUPPORTED_KEYS[method]["keys"] as Dictionary):
			keys[key] = true
	var unchecked: Array[String] = []
	var doubled: Array[String] = []
	for key: String in keys:
		var in_types := TriggerEvent.KEY_TYPES.has(key)
		var in_values := TriggerEvent.KEY_VALUES.has(key)
		if not in_types and not in_values:
			unchecked.append(key)
		elif in_types and in_values:
			doubled.append(key)
	assert_array(unchecked).is_empty()
	assert_array(doubled).is_empty()
