extends GdUnitTestSuite

## Cards with several printed automatic abilities on one method
## (hunterdurbin/godzilla-sim-issue-tracker#115, part of #112): the gate
## returns one match per printed ability and the dispatcher queues one
## StandbyEntry per match, in printed order.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const START := CardEnums.GamePhase.START
const MAIN := CardEnums.GamePhase.MAIN
const COUNTER := CardEnums.GamePhase.COUNTER
const END := CardEnums.GamePhase.END


func _handler(state: GameState, input: PlayerInput = null) -> EffectHandler:
	var s := States.make_session(state, input if input != null else ScriptedPlayerInput.new())
	return s["effect_handler"]


## Standby entries queued so far, as "player:card id" strings.
func _queued(handler: EffectHandler) -> Array[String]:
	var out: Array[String] = []
	for e: StandbyEntry in handler.check_timing.get("_pending"):
		out.append("%d:%s" % [e.player_id, CardUtils.base_id(e.card)])
	return out


func _gate_indices(handler: EffectHandler, card: Dictionary, event: TriggerEvent) -> Array[int]:
	var out: Array[int] = []
	for m: TriggerMatch in handler.dispatcher.gate.matches(card, event):
		out.append(m.ability)
	return out


func _event(method: String, master: int, turn_player: int, phase: CardEnums.GamePhase) -> TriggerEvent:
	return TriggerEvent.new(method).for_master(master).in_turn(turn_player, phase).in_phase(phase)


# --- EPR-016: [counter-phase tuck, end-phase destroy] ---


func test_epr_016_phase_starts_queue_only_where_it_has_something_to_do() -> void:
	# Before #115 the declaration had no phase, so START and MAIN queued
	# do-nothing entries on its own turn ({START: 1, MAIN: 1, COUNTER: 1,
	# END: 0}). Now only the printed abilities queue: counter always, end
	# only when armed.
	var observed: Dictionary = {}
	for phase: CardEnums.GamePhase in [START, MAIN, COUNTER, END]:
		var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EPR-016")}}})
		var handler := _handler(state)
		handler.dispatcher.trigger_phase_start(phase)
		observed[phase] = _queued(handler).size()
	assert_dict(observed).is_equal({START: 0, MAIN: 0, COUNTER: 1, END: 0})


func test_epr_016_gate_returns_the_ability_of_the_phase() -> void:
	var card := Real.instance("EPR-016")
	var state := States.make_state({"p0": {"zone_cards": {2: card}}})
	var handler := _handler(state)

	assert_array(_gate_indices(handler, card, _event("on_phase_start", 0, 0, COUNTER))).is_equal([0])
	assert_array(_gate_indices(handler, card, _event("on_phase_start", 0, 0, MAIN))).is_empty()
	# Unarmed: the end-phase ability does not exist.
	assert_array(_gate_indices(handler, card, _event("on_phase_start", 0, 0, END))).is_empty()
	# Armed by its own counter-phase tuck this turn.
	card["pending_end_phase_destroy_turn"] = state.turn_number
	assert_array(_gate_indices(handler, card, _event("on_phase_start", 0, 0, END))).is_equal([1])
	assert_array(_gate_indices(handler, card, _event("on_phase_start", 0, 0, COUNTER))).is_equal([0])
	# Not on the opponent's turn.
	assert_array(_gate_indices(handler, card, _event("on_phase_start", 0, 1, END))).is_empty()
	assert_array(_gate_indices(handler, card, _event("on_phase_start", 0, 1, COUNTER))).is_empty()


func test_epr_016_armed_copy_queues_one_entry_at_end_start_unarmed_none() -> void:
	var armed := Real.instance("EPR-016")
	var unarmed := Real.instance("EPR-016", 1)
	var state := States.make_state({"p0": {"zone_cards": {2: armed, 5: unarmed}}})
	armed["pending_end_phase_destroy_turn"] = state.turn_number
	var handler := _handler(state)

	handler.dispatcher.trigger_phase_start(END)

	assert_array(_queued(handler)).is_equal(["0:EPR-016"])


# --- EBP03-002: [opponent's turn <Awakening 4>, your turn <Awakening 8>] ---


func test_ebp03_002_gate_picks_the_ability_by_turn_and_awakening() -> void:
	var monster := Real.instance("EBP03-002")
	var state := States.make_state({"p0": {"current_monster": monster}})
	var handler := _handler(state)
	# [awakening, turn player, expected abilities]
	for c: Array in [[4, 1, [0]], [3, 1, []], [8, 1, [0]], [8, 0, [1]], [7, 0, []], [4, 0, []]]:
		state.players[0].set_monster_zone(c[0])
		assert_array(_gate_indices(handler, monster, _event("on_phase_start", 0, c[1], COUNTER))) \
			.override_failure_message(str(c)).is_equal(c[2])
	state.players[0].set_monster_zone(8)
	assert_array(_gate_indices(handler, monster, _event("on_phase_start", 0, 0, MAIN))).is_empty()


func test_ebp03_002_one_entry_per_counter_phase_whichever_turn() -> void:
	for c: Array in [[4, 1], [8, 0]]:
		var state := States.make_state({"current_player_id": c[1],
			"p0": {"monster_zone": c[0], "current_monster": Real.instance("EBP03-002")}})
		var handler := _handler(state)
		handler.dispatcher.trigger_phase_start(COUNTER)
		assert_array(_queued(handler)).override_failure_message(str(c)).is_equal(["0:EBP03-002"])


# --- EBP04-027: [your turn main start, opponent's turn main start] ---


func test_ebp04_027_gate_picks_the_ability_by_turn() -> void:
	var monster := Real.instance("EBP04-027")
	var state := States.make_state({"p0": {"current_monster": monster}})
	var handler := _handler(state)

	assert_array(_gate_indices(handler, monster, _event("on_phase_start", 0, 0, MAIN))).is_equal([0])
	assert_array(_gate_indices(handler, monster, _event("on_phase_start", 0, 1, MAIN))).is_equal([1])
	assert_array(_gate_indices(handler, monster, _event("on_phase_start", 0, 0, COUNTER))).is_empty()


func test_ebp04_027_one_entry_per_main_start_on_either_turn() -> void:
	for turn_player: int in [0, 1]:
		var state := States.make_state({"current_player_id": turn_player,
			"p0": {"current_monster": Real.instance("EBP04-027")}})
		var handler := _handler(state)
		handler.dispatcher.trigger_phase_start(MAIN)
		assert_array(_queued(handler)).override_failure_message("turn %d" % turn_player) \
			.is_equal(["0:EBP04-027"])


# --- EBP02-035: two <Enter> abilities, [recycle discard, play Tentacles] ---


func test_ebp02_035_gate_returns_both_abilities_in_printed_order() -> void:
	var card := Real.instance("EBP02-035")
	var state := States.make_state({"p0": {"zone_cards": {2: card}}})
	var handler := _handler(state)
	var event := _event("on_enter", 0, 0, MAIN).from_effect(false)

	assert_array(_gate_indices(handler, card, event)).is_equal([0, 1])


func test_ebp02_035_enter_queues_two_entries_in_order() -> void:
	var card := Real.instance("EBP02-035")
	var state := States.make_state({"p0": {"zone_cards": {2: card}}})
	var handler := _handler(state)

	handler.dispatcher.trigger_enter(0, card)

	assert_array(_queued(handler)).is_equal(["0:EBP02-035", "0:EBP02-035"])
	var seqs: Array[int] = []
	var abilities: Array[int] = []
	for e: StandbyEntry in handler.check_timing.get("_pending"):
		seqs.append(e.seq)
		abilities.append(e.ability)
	assert_array(abilities).is_equal([0, 1])
	assert_int(seqs.size()).is_equal(2)
	if seqs.size() == 2:
		assert_bool(seqs[0] < seqs[1]).is_true()


func test_ebp02_035_each_ability_does_only_its_own_half() -> void:
	# Tokens first, then the recycle: the player picks the second entry
	# (index 1) at the order prompt. The two halves touch disjoint state, so
	# which ran first is not observable; the prompt's two labels, though,
	# must differ (the ability marker).
	var card := Real.instance("EBP02-035")
	var state := States.make_state({
		"p0": {"zone_cards": {2: card}},
		"p1": {"main_deck": [Cards.battle(1, 1000, "OD")]},
	})
	state.players[0].discard_pile.append(Cards.battle(2, 2000, "BIO1", [CardEnums.CardTrait.BIOLLANTE]))
	state.players[0].discard_pile.append(Cards.battle(3, 3000, "BIO2", [CardEnums.CardTrait.BIOLLANTE]))
	state.players[1].discard_pile.append(Cards.battle(1, 1000, "X1"))
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [1, 0], "select_zone": [1, 3]}
	var handler := _handler(state, input)

	handler.dispatcher.trigger_enter(0, card)
	await handler.check_timing.resolve()

	assert_int(input.count_calls("choose_option")).is_equal(1)
	var options: Array = input.calls_of("choose_option")[0]["options"] if input.count_calls("choose_option") == 1 else []
	assert_int(options.size()).is_equal(2)
	if options.size() == 2:
		assert_str(options[0]).is_not_equal(options[1])
	assert_int(state.players[1].discard_pile.size()).is_equal(0)
	assert_int(state.players[1].main_deck.size()).is_equal(2)
	assert_str(CardUtils.base_id(state.players[0].get_zone_top_card(1))).is_equal("EBP02-T02")
	assert_str(CardUtils.base_id(state.players[0].get_zone_top_card(3))).is_equal("EBP02-T02")


# --- #118: the "(ability N)" marker tells different abilities apart ---


func test_copies_of_one_ability_get_no_ability_marker() -> void:
	# EBP02-008 has one Rage-increase ability; Rage 0 -> 2 queues two copies
	# (Q381). A marker would not tell them apart, so there is none.
	var card := Real.instance("EBP02-008")
	var state := States.make_state({"p0": {"zone_cards": {2: card}}})
	var handler := _handler(state)

	handler.dispatcher.trigger_rage_changed(0, 0, 2)

	var pool: Array = handler.check_timing.get("_pending")
	assert_int(pool.size()).is_equal(2)
	for e: StandbyEntry in pool:
		var label: String = handler.check_timing.call("_entry_label", e, "Zone 3", pool)
		assert_str(label).is_equal("Zone 3")


func test_ebp02_035_entries_keep_the_ability_marker() -> void:
	var card := Real.instance("EBP02-035")
	var state := States.make_state({"p0": {"zone_cards": {2: card}}})
	var handler := _handler(state)

	handler.dispatcher.trigger_enter(0, card)

	var pool: Array = handler.check_timing.get("_pending")
	assert_int(pool.size()).is_equal(2)
	var labels: Array[String] = []
	for e: StandbyEntry in pool:
		var label: String = handler.check_timing.call("_entry_label", e, "Zone 3", pool)
		assert_str(label).is_not_equal("Zone 3")
		labels.append(label)
	# The two labels differ: the marker carries a different N per ability.
	if labels.size() == 2:
		assert_str(labels[0]).is_not_equal(labels[1])


# --- #176: copies of one <When Invading> ability from one invasion ---
# An invade 2 triggers the ability once per zone (12.3.2), each copy
# resolved on its own (Q382, quoted at TriggerDispatcher.trigger_when_invading).
# Copies that would play the same share a copy_key, so no order prompt;
# copies that differ (when_invading_copy_variant) still prompt.


## Advance P0's `monster_id` from `from_zone` by `steps` zones through an
## invasion and resolve; returns the order prompts put to P0.
func _invade_steps(monster_id: String, from_zone: int, steps: int, p0: Dictionary = {},
		p1: Dictionary = {}) -> Dictionary:
	var p0_opts := p0.duplicate()
	p0_opts["current_monster"] = Real.instance(monster_id)
	p0_opts["monster_zone"] = from_zone
	var state := States.make_state({"p0": p0_opts, "p1": p1, "allow_illegal": true})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)
	handler.monster_mover.advance(0, steps, true)
	await handler.check_timing.resolve()
	var prompts: Array = input.calls.filter(func(c: Dictionary) -> bool:
		return c["kind"] == "choose_option" and c["prompt"] == tr("STR_EFF_CHOOSE_ABILITY"))
	return {"state": state, "prompts": prompts}


## The order prompt lists the two copies with labels that tell them apart:
## one names its variant, the other is marked as the other step.
func _assert_variant_labels(options: Array, variant: String) -> void:
	assert_int(options.size()).is_equal(2)
	if options.size() != 2:
		return
	assert_str(options[0]).is_not_equal(options[1])
	var marked: Array = options.filter(func(o: String) -> bool: return o.contains(variant))
	assert_int(marked.size()).is_equal(1)
	var other: Array = options.filter(func(o: String) -> bool:
		return o.contains(tr("STR_EFF_COPY_VARIANT_OTHER")))
	assert_int(other.size()).is_equal(1)


func test_identical_when_invading_copies_resolve_with_no_order_prompt() -> void:
	# ESD02-005: opponent's Rage -1 per zone invaded; both copies play alike.
	var out: Dictionary = await _invade_steps("ESD02-005", 3, 2, {}, {"rage": 2})
	assert_array(out["prompts"]).is_empty()
	assert_int(out["state"].players[1].rage).is_equal(0)


func test_when_invading_copies_differing_by_zone_still_prompt() -> void:
	# EBP05-002 does something only on its step into zone 6: 5 → 7 differs.
	var deck: Array = []
	for i in range(5):
		deck.append(Cards.battle(1, 1000, "DECK-%d" % i))
	var out: Dictionary = await _invade_steps("EBP05-002", 5, 2, {"main_deck": deck})
	assert_int(out["prompts"].size()).is_equal(1)
	_assert_variant_labels(out["prompts"][0]["options"], tr("STR_EFF_EBP05_002_COPY_VARIANT"))


func test_when_invading_copies_alike_on_their_zones_do_not_prompt() -> void:
	# EBP05-002 from zone 2 to 4: neither step is into zone 6.
	var out: Dictionary = await _invade_steps("EBP05-002", 2, 2)
	assert_array(out["prompts"]).is_empty()


func test_when_invading_copies_differing_by_crush_still_prompt() -> void:
	# EBP01-007 reduces Rage 2 only on a step whose crush destroyed your
	# battle card: the step into zone 6 crushes one, the step into 7 not.
	var out: Dictionary = await _invade_steps("EBP01-007", 5, 2,
			{"zone_cards": {5: Cards.battle(2, 3000, "OWN-CRUSHED")}}, {"rage": 3})
	assert_int(out["prompts"].size()).is_equal(1)
	_assert_variant_labels(out["prompts"][0]["options"], tr("STR_EFF_EBP01_007_COPY_VARIANT"))
	assert_int(out["state"].players[1].rage).is_equal(1)


func test_when_invading_copies_alike_on_their_crush_do_not_prompt() -> void:
	var out: Dictionary = await _invade_steps("EBP01-007", 5, 2, {}, {"rage": 3})
	assert_array(out["prompts"]).is_empty()
	assert_int(out["state"].players[1].rage).is_equal(3)
