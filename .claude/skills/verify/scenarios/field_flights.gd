extends RefCounted
## Field → discard card flights (hunterdurbin/godzilla-sim-issue-tracker#245):
##   A: an effect destroys seat 1's zone 4 stack (a card under it): both
##      fly from the zone to seat 1's discard pile, one group;
##   B: an effect destroys ESC01-004 ("place it on the bottom of your deck
##      instead") in seat 0's zone 3 with a card under it: the card flies to
##      the deck, the card under it to the discard pile, together;
##   C: seat 0's monster zone holds a battle card: Crush flies it;
##   D: seat 1 plays a deck card into its occupied zone 6: Overload;
##   E: seat 0's two strategy cards from an earlier turn: the start-phase
##      clear flies both, one group;
##   F: seat 0's Burst card leaves the monster for the discard pile;
##   G: the board and the engine agree once the queue is empty.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/field_flights.gd

const REPLACER := "ESC01-004"


func _state(v: Node, label: String, pid: int) -> void:
	var q: FlightQueue = v.board.flight_queue
	var pb: Control = v.board.player1_board if pid == 0 else v.board.player2_board
	v.note("%s busy=%s discard_badge=%s discard_state=%d deck_badge=%s deck_state=%d flying=%d" % [
			label, q.is_busy(), pb._discard_count_badge.text, v.gs.players[pid].discard_pile.size(),
			pb._deck_count_badge.text, v.gs.players[pid].main_deck.size(), q._flying.size()])


## A deck card of seat `pid` of `card_type` (any, -1), taken out of the deck.
func _take(v: Node, pid: int, card_type: int = CardEnums.CardType.BATTLE) -> Dictionary:
	var deck: Array = v.gs.players[pid].main_deck
	for i in range(deck.size()):
		if card_type < 0 or int(deck[i].get("card_type", -1)) == card_type:
			return v.ed.remove_from_deck(pid, i)
	return {}


func _strategy(v: Node, pid: int) -> Dictionary:
	var card := _take(v, pid, CardEnums.CardType.STRATEGY)
	return card if not card.is_empty() else v.ed.mint_card("ESD01-016")


func _watch(v: Node, label: String, pid: int, shots: Array[float]) -> void:
	_state(v, "%s queued" % label, pid)
	var t := 0.0
	for at in shots:
		await v.wait(at - t)
		t = at
		_state(v, "%s t=%.2f" % [label, at], pid)
		v.shot("%s_t%03d" % [label, int(at * 100)])
	await v.wait(2.5 if label == "redirect" else 1.2)
	v.close_overlays()
	_state(v, "%s drained" % label, pid)
	v.shot("%s_landed" % label)


## Each standing card's id and draw order (z_index), in the queue's order.
func _stand_ins(v: Node, label: String) -> void:
	var q: FlightQueue = v.board.flight_queue
	for group in q._groups:
		for entry in group.entries:
			for k in range(entry.stand_ins.size()):
				var fly: Control = entry.stand_ins[k]
				if is_instance_valid(fly):
					v.note("%s stand-in %s z=%d" % [label, entry.ids()[k], fly.z_index])


func _as_effect(v: Node, pid: int, body: Callable) -> void:
	await v.h.check_timing.run_effect(pid, {"id": "SCENARIO"}, body)


func run(v: Node) -> void:
	# The scenario shows flights whatever the user's Animation speed is.
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	await v.wait(1.0)
	var p0: PlayerState = v.gs.players[0]
	var p1: PlayerState = v.gs.players[1]

	# A: effect destroy of a stack, seat 1.
	v.ed.add_to_zone(1, 3, _take(v, 1), true)
	v.ed.add_to_zone(1, 3, _take(v, 1), true)
	await v.wait(0.5)
	v.shot("destroy_before")
	_as_effect(v, 0, func() -> void: await v.h.destroy_zones(p1, [3] as Array[int]))
	await _watch(v, "destroy", 1, [0.02, 0.1, 0.18])

	# B: a replacement redirect to the deck bottom, seat 0.
	v.ed.add_to_zone(0, 2, _take(v, 0), true)
	v.ed.add_to_zone(0, 2, v.ed.mint_card(REPLACER), true)
	await v.wait(0.5)
	v.shot("redirect_before")
	# Slowed down to a fifth, so the shots catch the stack mid-flight.
	v.board.flight_queue.speed_override = 0.2
	_as_effect(v, 1, func() -> void: await v.h.destroy_zones(p0, [2] as Array[int]))
	_stand_ins(v, "B")
	await _watch(v, "redirect", 0, [0.05, 0.5, 1.0, 1.4])
	v.board.flight_queue.speed_override = -1.0
	v.note("B deck bottom = %s" % str(p0.main_deck.back().get("id", "")))
	for line in v.log_tail(3):
		v.note("B log: %s" % line)

	# C: Crush in seat 0's monster zone.
	var mz: int = p0.monster_zone - 1
	v.ed.add_to_zone(0, mz, _take(v, 0), true)
	await v.wait(0.5)
	v.h.check_timing.crush_now(0)
	await _watch(v, "crush", 0, [0.02, 0.1, 0.18])

	# D: Overload, seat 1 zone 6.
	v.ed.add_to_zone(1, 5, _take(v, 1), true)
	await v.wait(0.5)
	v.h.mover.play_battle_card_from_deck(1, p1.main_deck.pop_front(), 5)
	await _watch(v, "overload", 1, [0.02, 0.1, 0.18])

	# E: the start-phase strategy clear, seat 0 (the current player).
	v.ed.set_strategy(0, 0, _strategy(v, 0))
	v.ed.set_strategy(0, 1, _strategy(v, 0))
	p0.strategy_zone_turn_placed[0] = v.gs.turn_number - 1
	p0.strategy_zone_turn_placed[1] = v.gs.turn_number - 1
	await v.wait(0.5)
	v.shot("strategy_clear_before")
	v.tm.action_handler.execute_start_phase_discard(v.gs)
	await _watch(v, "strategy_clear", 0, [0.02, 0.1, 0.18])

	# F: the Burst card goes from the monster to the discard pile, seat 0.
	var burst: Dictionary = v.ed.remove_from_monster_deck(0, p0.monster_deck.size() - 1)
	var pre: Dictionary = v.ed.set_current_monster(0, burst, "stack_top")
	p0.burst_monster = burst
	p0.pre_burst_monster = pre
	await v.wait(0.5)
	v.shot("burst_before")
	v.tm.action_handler.execute_end_phase_burst_discard(v.gs)
	await _watch(v, "burst", 0, [0.02, 0.1, 0.18])

	await v.check_sync(0, "G seat0_sync")
	await v.check_sync(1, "G seat1_sync")
