extends GdUnitTestSuite

## GameEvents.passive_applied (the bot sim's per-card [SimPassives] counts,
## hunterdurbin/godzilla-sim-issue-tracker#60): emitted where the engine
## acts on a card's passive effect and it changes the outcome — a counter's
## CP / threat terms, a play's rank cost, a protection, replacement or block
## that applies — never by a query alone.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")


## "p<owner> <card id> <kind>" per emission, in order.
func _watch(events: GameEvents) -> Array[String]:
	var seen: Array[String] = []
	events.passive_applied.connect(func(pid: int, card_id: String, kind: String) -> void:
		seen.append("p%d %s %s" % [pid, card_id, kind]))
	return seen


func _as_effect_of(handler: EffectHandler, pid: int, card: Dictionary, body: Callable) -> void:
	await handler.check_timing.run_effect(pid, card, body)
	await handler.check_timing.resolve()


func _colored(card: Dictionary, color: int) -> Dictionary:
	card["colors"] = [color]
	return card


# --- Counter phase: the CP and threat terms of the counter being resolved ---


func test_counter_notes_each_cp_and_threat_source() -> void:
	# P0 counters: EBP05-028 (Awakening 6, +3000) and EBP05-041 MOTHER
	# (Awakening 4, +3000 to the adjacent green card); P1's EBP05-012 gains
	# +5000 threat per strategy card in play.
	var green := _colored(Cards.battle(2, 2000, "GREEN"), CardEnums.CardColor.GREEN)
	var state := States.make_state({
		"p0": {"monster_zone": 6, "zone_cards": {
			0: Real.instance("EBP05-028"), 2: Real.instance("EBP05-041"), 3: green}},
		"p1": {"current_monster": Real.instance("EBP05-012"), "monster_zone": 2,
			"strategy_zones": [Cards.strategy(1, "S1")]},
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var session := States.make_session(state)
	var seen := _watch(session["events"])

	await session["action_handler"].resolve_counter(state)

	assert_array(seen).contains_exactly_in_any_order([
		"p0 EBP05-028 counter_power", "p0 EBP05-041 counter_power", "p1 EBP05-012 threat"])


func test_counter_notes_a_card_that_cannot_engage_not_its_modifiers() -> void:
	# EBP05-026 Rodan with no Mothra does not engage: the status is noted,
	# and nothing it would have added counts — MOTHER's +3000 on it (Rodan
	# recoloured green for the test) is left out of the total with it.
	var rodan := _colored(Real.instance("EBP05-026"), CardEnums.CardColor.GREEN)
	var state := States.make_state({
		"p0": {"monster_zone": 4, "zone_cards": {0: Real.instance("EBP05-041"), 1: rodan,
			4: Cards.battle(2, 3000, "OTHER")}},
		"p1": {"current_monster": Cards.monster(1, 1000), "monster_deck": Cards.monster_line()},
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var session := States.make_session(state)
	var seen := _watch(session["events"])

	await session["action_handler"].resolve_counter(state)

	assert_array(seen).contains_exactly(["p0 EBP05-026 cannot_engage"])


func test_counter_engagement_restriction_is_the_restricting_cards() -> void:
	# EBP01-028 (P1's strategy, <Opponent's Turn>): P0's rank 3 or lower
	# battle cards cannot engage — the passive is EBP01-028's.
	var state := States.make_state({
		"p0": {"zone_cards": {2: Cards.battle(2, 3000, "LOW")}},
		"p1": {"current_monster": Cards.monster(1, 1000), "strategy_zones": [Real.instance("EBP01-028")]},
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var session := States.make_session(state)
	var seen := _watch(session["events"])

	await session["action_handler"].resolve_counter(state)

	assert_array(seen).contains_exactly(["p1 EBP01-028 cannot_engage"])


func test_counter_without_passive_terms_notes_nothing() -> void:
	var state := States.make_state({
		"p0": {"zone_cards": {1: Cards.battle(1, 9000)}},
		"p1": {"current_monster": Cards.monster(1, 5000), "monster_zone": 3,
			"monster_deck": Cards.monster_line()},
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var session := States.make_session(state)
	var seen := _watch(session["events"])

	await session["action_handler"].resolve_counter(state)

	assert_array(seen).is_empty()


func test_queries_alone_note_nothing() -> void:
	# The board, the bots and RulesEngine ask the same queries all the time:
	# asking is not applying.
	var state := States.make_state({
		"p0": {"monster_zone": 6, "zone_cards": {0: Real.instance("EBP05-028"), 2: Real.instance("EBP05-044")},
			"hand": [Real.instance("EBP05-049")]},
		"p1": {"current_monster": Real.instance("EBP05-012"), "strategy_zones": [Cards.strategy(1, "S1")]},
	})
	var session := States.make_session(state)
	var seen := _watch(session["events"])
	var rules: RulesEngine = session["rules"]
	var handler: EffectHandler = session["effect_handler"]

	RulesEngine.counter_numbers(handler.queries, state.players[0], state.players[1])
	rules.get_valid_actions(state)
	rules.get_playable_battle_cards(state.players[0], state.players[1])
	handler.queries.can_zone_card_move(0, 2)
	handler.destruction.can_destroy_card(state.players[0], state.players[0].get_zone_top_card(2))

	assert_array(seen).is_empty()


# --- Plays: the rank cost of the Play / Activate action ---


func test_play_action_notes_the_rank_modifiers_it_used() -> void:
	# EBP05-023 Mothra(larva) lowers the red Godzilla's rank by 1.
	var red_gz := Cards.battle(5, 5000, "RED-GZ", [CardEnums.CardTrait.GODZILLA])
	var state := States.make_state({
		"p0": {"zone_cards": {1: Real.instance("EBP05-023")}, "hand": [red_gz]},
		"p1": {"monster_zone": 4},
	})
	var session := States.make_session(state)
	var seen := _watch(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 3}, state)

	assert_array(seen).contains_exactly(["p0 EBP05-023 play_rank"])


func test_play_action_notes_a_self_rank_modifier() -> void:
	# EBP05-049 Mecha-King Ghidorah: -2 per King Ghidorah card in the discard pile.
	var mkg := Real.instance("EBP05-049")
	var state := States.make_state({"p0": {"hand": [mkg], "monster_zone": 1}, "p1": {"monster_zone": 8}})
	for i in range(8):
		state.players[0].discard_pile.append(
				Cards.monster(2, 9000, [CardEnums.CardTrait.KING_GHIDORAH], "KG-%d" % i))
	var session := States.make_session(state)
	var seen := _watch(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 3}, state)

	assert_array(seen).contains_exactly(["p0 EBP05-049 play_rank"])


func test_play_action_notes_no_modifier_the_printed_rank_did_not_need() -> void:
	# The red Godzilla is rank 5 and the opponent's monster is in zone 6:
	# EBP05-023's -1 decided nothing.
	var red_gz := Cards.battle(5, 5000, "RED-GZ", [CardEnums.CardTrait.GODZILLA])
	var state := States.make_state({
		"p0": {"zone_cards": {1: Real.instance("EBP05-023")}, "hand": [red_gz]},
		"p1": {"monster_zone": 6},
	})
	var session := States.make_session(state)
	var seen := _watch(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 3}, state)

	assert_dict(state.players[0].get_zone_top_card(3)).is_same(red_gz)
	assert_array(seen).is_empty()


func test_play_with_a_declined_cost_notes_the_other_modifiers_not_its_own() -> void:
	# ESC01-001 Godzilla(1954) (rank 8, red <Godzilla>) declines its -4
	# discard: EBP05-023's -1 alone lets it into the opponent's zone 7
	# (hunterdurbin/godzilla-sim-issue-tracker#333).
	var state := States.make_state({
		"p0": {"zone_cards": {1: Real.instance("EBP05-023")},
				"hand": [Real.instance("ESC01-001"), Cards.battle(2, 2000, "GZ-COST", [CardEnums.CardTrait.GODZILLA])]},
		"p1": {"monster_zone": 7},
	})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [-1]}
	var session := States.make_session(state, input)
	var seen := _watch(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 3}, state)

	assert_str(CardUtils.base_id(state.players[0].get_zone_top_card(3))).is_equal("ESC01-001")
	assert_array(seen).contains_exactly(["p0 EBP05-023 play_rank"])


func test_play_action_without_modifiers_notes_nothing() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "PLAIN")]}, "p1": {"monster_zone": 4}})
	var session := States.make_session(state)
	var seen := _watch(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 3}, state)

	assert_array(seen).is_empty()


func test_hosted_play_notes_the_host_not_a_rank_modifier() -> void:
	# EBP05-031 Baby Godzilla hosts Little Godzilla, ignoring its rank.
	var little := Real.instance("EBP05-033")
	var state := States.make_state({"p0": {"zone_cards": {1: Real.instance("EBP05-031")}, "hand": [little]},
		"p1": {"monster_zone": 1}})
	var session := States.make_session(state)
	var seen := _watch(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": 0, "zone_index": 1}, state)

	assert_array(seen).contains_exactly(["p0 EBP05-031 hosts_play_on_top"])


# --- Destroy: protection and replacement ---


func test_destroy_protection_notes_the_protecting_card() -> void:
	# EBP05-040 at Awakening 8: no opponent effect destroys it.
	var state := States.make_state({"p0": {"zone_cards": {0: Real.instance("EBP05-040")}, "monster_zone": 8}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.destroy_zones(state.players[0], [0] as Array[int]))

	assert_bool(state.players[0].zone_has_cards(0)).is_true()
	assert_array(seen).contains_exactly(["p0 EBP05-040 destroy_protection"])


func test_unprotected_destroy_notes_nothing() -> void:
	var state := States.make_state({"p0": {"zone_cards": {0: Real.instance("EBP05-040")}, "monster_zone": 3}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.destroy_zones(state.players[0], [0] as Array[int]))

	assert_bool(state.players[0].zone_has_cards(0)).is_false()
	assert_array(seen).is_empty()


func test_destroy_replacement_notes_the_replaced_card() -> void:
	# EBP05-030: placed on the bottom of the deck instead.
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-030")}}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: await handler.destroy_zones(state.players[0], [2] as Array[int]))

	assert_array(seen).contains_exactly(["p0 EBP05-030 destroy_replacement"])


# --- Rage floor, advance block, cannot be moved, strategy lock, discard return ---


func test_rage_floor_is_noted_only_when_it_stops_the_reduction() -> void:
	# EBP05-005 (<Opponent's Turn> <Dominate>): Rage cannot go below 3.
	var state := States.make_state({"current_player_id": 1,
		"p0": {"current_monster": Real.instance("EBP05-005"), "monster_zone": 5, "rage": 5},
		"p1": {"monster_zone": 4}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	handler.reduce_rage(0, 1)  # 5 -> 4: the floor changes nothing
	assert_array(seen).is_empty()
	handler.reduce_rage(0, 4)  # 4 -> 3, not 0
	assert_int(state.players[0].rage).is_equal(3)
	assert_array(seen).contains_exactly(["p0 EBP05-005 rage_floor"])


func test_blocked_opponent_advance_notes_the_monster() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-012"), "monster_zone": 3}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	await _as_effect_of(handler, 1, Real.instance("EBP05-067"),
			func() -> void: handler.advance_monster_to_zone(0, 8))
	await _as_effect_of(handler, 0, Cards.battle(1, 1000, "MINE"),
			func() -> void: handler.advance_monster_to_zone(0, 5))

	assert_int(state.players[0].monster_zone).is_equal(5)
	assert_array(seen).contains_exactly(["p0 EBP05-012 advance_block"])


func test_move_prompt_leaving_out_an_unmovable_card_notes_it() -> void:
	# EBP02-069 swaps 2 of the opponent's battle cards: the Tower is no choice.
	var state := States.make_state({
		"p0": {"strategy_zones": [Real.instance("EBP02-069")]},
		"p1": {"zone_cards": {2: Real.instance("EBP05-044"), 3: Cards.battle(1, 1000, "A"),
			4: Cards.battle(1, 1000, "B")}}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	handler.dispatcher.trigger_enter(0, state.players[0].strategy_zones[0])
	await handler.check_timing.resolve()

	assert_array(seen).contains_exactly(["p1 EBP05-044 cannot_move"])


func test_refused_moves_note_the_unmovable_card() -> void:
	var tower := Real.instance("EBP05-044")
	var state := States.make_state({"p0": {"zone_cards": {2: tower, 4: Cards.battle(1, 1000, "OTHER")}}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	handler.move_zone_stack(state.players[0], 2, 3)
	handler.swap_zones(state.players[0], 2, 4)
	handler.move_zone_card_under_zone(state.players[0], 2, 4)
	handler.move_zone_stack(state.players[0], 4, 5)  # a movable card: nothing

	assert_array(seen).is_equal(["p0 EBP05-044 cannot_move", "p0 EBP05-044 cannot_move",
		"p0 EBP05-044 cannot_move"] as Array[String])


func test_strategy_lock_on_an_effect_play_notes_the_locking_card() -> void:
	var r3 := Cards.strategy(3, "R3")
	var state := States.make_state({"current_player_id": 1,
		"p0": {"zone_cards": {2: Real.instance("EBP05-045")}}, "p1": {"hand": [r3]}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	assert_int(handler.play_strategy_from_effect(1, r3)).is_equal(-1)
	assert_array(seen).contains_exactly(["p0 EBP05-045 strategy_lock"])


func test_strategy_lock_at_the_action_prompt_notes_each_locked_card() -> void:
	# P1's main phase: R3 is locked by Gigan in zone 3 (it would otherwise be
	# playable), R2 is not locked, R7 is out of rank anyway. Once per phase:
	# the prompt after another action does not note it again.
	var state := States.make_state({"current_player_id": 1,
		"p0": {"zone_cards": {2: Real.instance("EBP05-045")}},
		"p1": {"monster_zone": 5, "hand": [Cards.strategy(3, "R3"), Cards.strategy(2, "R2"),
			Cards.strategy(7, "R7"), Cards.battle(1, 1000, "B")]}})
	state.current_sub_phase = 1  # Player Actions: resuming prompts the action
	var tm := States.make_turn_manager(state)
	var seen := _watch(tm.events)

	await tm.resume_game()
	await tm.submit_action(CardEnums.ActionType.PLAY_BATTLE, {"hand_index": 3, "zone_index": 2})

	assert_str(str(state.players[1].get_zone_top_card(2).get("id"))).is_equal("B")
	assert_array(seen).contains_exactly(["p0 EBP05-045 strategy_lock"])
	tm.teardown()


func test_hand_rank_raise_at_the_action_prompt_notes_each_card_it_keeps_out() -> void:
	# P1's main phase: EBP05-065 (P0's) raises P1's hand battle cards by 1.
	# THREE no longer fits P0's monster zone 3; TWO still does; NINE never
	# did. Once per phase, as the strategy lock.
	var state := States.make_state({"current_player_id": 1,
		"p0": {"monster_zone": 3, "strategy_zones": [Real.instance("EBP05-065")]},
		"p1": {"hand": [Cards.battle(3, 3000, "THREE"), Cards.battle(2, 2000, "TWO"),
			Cards.battle(9, 9000, "NINE")]}})
	state.current_sub_phase = 1
	var tm := States.make_turn_manager(state)
	var seen := _watch(tm.events)

	await tm.resume_game()
	await tm.submit_action(CardEnums.ActionType.PLAY_BATTLE, {"hand_index": 1, "zone_index": 4})

	assert_array(seen).contains_exactly(["p0 EBP05-065 play_rank"])
	tm.teardown()


func test_a_card_activated_ignoring_its_rank_notes_itself() -> void:
	# EBP05-060 (rank 7) with a rank IV Godzilla monster in zone 2.
	var bond := Real.instance("EBP05-060")
	var state := States.make_state({"p0": {"hand": [bond], "monster_zone": 2,
		"current_monster": Cards.monster(4, 12000, [CardEnums.CardTrait.GODZILLA], "G4")}})
	var session := States.make_session(state)
	var seen := _watch(session["events"])

	await session["action_handler"].execute(CardEnums.ActionType.PLAY_STRATEGY, {"hand_index": 0}, state)

	assert_array(seen).contains_exactly(["p0 EBP05-060 play_rank"])
	session["action_handler"].teardown()


func test_blocked_discard_return_notes_the_preventing_card() -> void:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-020"),
		"main_deck": [Cards.battle(1, 1000, "DECK")]}})
	state.players[0].discard_pile.append(Cards.battle(1, 1000, "D1"))
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP-BATTLE"),
			func() -> void: handler.shuffle_discard_into_deck(0))
	await _as_effect_of(handler, 1, Cards.strategy(1, "OPP-STR"),
			func() -> void: handler.shuffle_discard_into_deck(0))

	assert_array(seen).contains_exactly(["p0 EBP05-020 discard_return_block"])


func test_an_advance_block_notes_the_blocking_card() -> void:
	# EBP02-024 Biollante Rose Form: "This card cannot advance nor invade."
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP02-024"), "monster_zone": 5}})
	var session := States.make_session(state)
	var seen := _watch(session["events"])

	(session["action_handler"] as ActionHandler).execute_end_phase_advance(state)

	assert_int(state.players[0].monster_zone).is_equal(5)
	assert_array(seen).contains_exactly(["p0 EBP02-024 advance_block"])


func test_a_monster_move_block_notes_the_blocking_card() -> void:
	# EBP04-076 Godzilla's Dormancy: the opponent's effects cannot move p0's
	# monster; p0's own effect still does, and a no-op move notes nothing.
	var state := States.make_state({"p0": {"monster_zone": 3, "strategy_zones": [Real.instance("EBP04-076")]}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: handler.teleport_monster(0, 6))
	await _as_effect_of(handler, 1, Cards.battle(1, 1000, "OPP"),
			func() -> void: handler.teleport_monster(0, 3))
	await _as_effect_of(handler, 0, Cards.battle(1, 1000, "MINE"),
			func() -> void: handler.teleport_monster(0, 5))

	assert_int(state.players[0].monster_zone).is_equal(5)
	assert_array(seen).contains_exactly(["p0 EBP04-076 monster_move_block"])


func test_a_rage_reduction_prevention_notes_the_preventing_card() -> void:
	# EBP03-004 (<Opponent's Turn> <Awakening4>): the opponent's effects
	# cannot reduce its Rage; its owner's own effects still do.
	var state := States.make_state({"current_player_id": 1,
		"p0": {"current_monster": Real.instance("EBP03-004"), "monster_zone": 4, "rage": 3},
		"p1": {"monster_zone": 2}})
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	# The reducing effect is the effect controller's (docs/adr/0008).
	for case: Array in [[1, 0], [0, 1]]:
		var saved := handler.check_timing.open_controller(case[0], {"id": "FX-%d" % case[0]})
		assert_int(handler.reduce_rage(0, 1)).is_equal(case[1])
		handler.check_timing.close_controller(saved)
	assert_array(seen).contains_exactly(["p0 EBP03-004 rage_reduction_block"])


func test_every_passive_kind_constant_is_declared() -> void:
	# The sim seeds [SimEvents] passive_kind:<kind> from PASSIVE_KINDS, and
	# every emit site names a GameEvents.PASSIVE_* constant.
	var constants: Dictionary = GameEvents.new().get_script().get_script_constant_map()
	var kinds: Array[String] = []
	for const_name: String in constants:
		if const_name.begins_with("PASSIVE_") and const_name != "PASSIVE_KINDS":
			kinds.append(str(constants[const_name]))
	kinds.sort()
	var declared: Array[String] = GameEvents.PASSIVE_KINDS.duplicate()
	declared.sort()
	assert_array(declared).is_equal(kinds)
