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
