extends RefCounted
## Field move card flights (hunterdurbin/godzilla-sim-issue-tracker#246):
##   A: seat 0 Moves a two-card stack zone 1 → zone 5: one card flies, the
##      zone-5 card hidden until it lands;
##   B: seat 1 (the mirrored side) Moves a card zone 2 → zone 4;
##   C: seat 0's monster advances zone 2 → 6: one step per zone;
##   D: seat 0 places two stacks under a strategy card (one group), its
##      stack badge counting up as they land;
##   D2: the mirrored seat 1 advances zone 1 → 4 and places a card under
##      its strategy card;
##   E: the boards and the engine agree once the queue is empty;
##   F: seat 1's monster advances from an invasion out of zone 8 into seat
##      0's empty zone 8 (victory through invasion, a cross-board flight).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/field_move_flights.gd


func _state(v: Node, label: String) -> void:
	var q: FlightQueue = v.board.flight_queue
	v.note("%s busy=%s flying=%d monster0=%d monster1=%d" % [label, q.is_busy(), q._flying.size(),
			v.gs.players[0].monster_zone, v.gs.players[1].monster_zone])


func _drain(v: Node, label: String) -> void:
	for _i in range(60):
		if not v.board.flight_queue.is_busy():
			break
		await v.wait(0.1)
	_state(v, label)


func run(v: Node) -> void:
	# The scenario shows flights whatever the user's Animation speed is.
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	await v.wait(1.0)
	var p0: PlayerState = v.gs.players[0]
	var p1: PlayerState = v.gs.players[1]
	v.ed.set_monster_zone(0, 2)
	v.ed.set_monster_zone(1, 1)
	v.ed.add_to_zone(0, 0, v.ed.mint_card("EBP01-016"), true)
	v.ed.add_to_zone(0, 0, v.ed.mint_card("EBP01-017"), false)
	v.ed.add_to_zone(1, 1, v.ed.mint_card("EBP01-018"), true)
	await v.wait(0.5)

	_state(v, "A before")
	v.h.move_zone_stack(p0, 0, 4)
	_state(v, "A queued")
	await v.wait(0.17)
	v.shot("a_move_mid")
	await _drain(v, "A drained")
	v.shot("a_move_landed")

	v.h.move_zone_stack(p1, 1, 3)
	await v.wait(0.17)
	v.shot("b_mirrored_move_mid")
	await _drain(v, "B drained")

	v.h.advance_monster_to_zone(0, 6)
	_state(v, "C queued")
	await v.wait(0.15)
	v.shot("c_advance_step1_mid")
	await v.wait(0.37)
	v.shot("c_advance_step2_mid")
	await v.wait(0.37)
	v.shot("c_advance_step3_mid")
	await _drain(v, "C drained")
	v.shot("c_advance_landed")

	var crystal: Dictionary = v.ed.mint_card("EBP05-058")
	v.ed.set_strategy(0, 0, crystal)
	v.ed.add_to_zone(0, 2, v.ed.mint_card("EBP01-019"), true)
	v.ed.add_to_zone(0, 3, v.ed.mint_card("EBP01-020"), true)
	await v.wait(0.5)
	v.h.place_battle_cards_under_strategy(0, [2, 3] as Array[int], p0.strategy_zones[0])
	await v.wait(0.2)
	v.shot("d_under_strategy_mid")
	await _drain(v, "D drained")
	v.shot("d_under_strategy_landed")

	v.h.advance_monster_to_zone(1, 4)
	await v.wait(0.5)
	v.shot("d2_mirrored_advance_step2_mid")
	await _drain(v, "D2 advance drained")
	var bars: Dictionary = v.ed.mint_card("EBP05-058")
	v.ed.set_strategy(1, 0, bars)
	v.ed.add_to_zone(1, 5, v.ed.mint_card("EBP01-016"), true)
	await v.wait(0.5)
	v.h.place_battle_cards_under_strategy(1, [5] as Array[int], p1.strategy_zones[0])
	await v.wait(0.2)
	v.shot("d2_mirrored_under_strategy_mid")
	await _drain(v, "D2 drained")
	v.shot("d2_mirrored_landed")

	await v.check_sync(0, "E seat0_sync")
	await v.check_sync(1, "E seat1_sync")

	# Seat 0's zone 8 must hold no battle card for the victory.
	if p0.zone_has_battle_card(7):
		v.ed.remove_from_zone(0, 7, 0)
	v.ed.set_monster_zone(1, 8)
	await v.wait(0.5)
	v.h.monster_mover.advance(1, 1, true)
	await v.wait(0.2)
	v.shot("f_victory_cross_board_mid")
	await _drain(v, "F drained")
	v.shot("f_victory_landed")
