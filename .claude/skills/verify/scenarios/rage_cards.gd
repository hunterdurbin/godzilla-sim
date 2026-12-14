extends RefCounted
## Rage cards on the board (hunterdurbin/godzilla-sim-issue-tracker#247):
##   A: seat 0 gains rage: the discard flies, then one rage card flies onto
##      its stack, the badge held until it lands;
##   B: an effect raises seat 1's (mirrored board) rage by 3: one staggered
##      group, each card on its own place up the stack;
##   C: an effect reduces seat 1's rage by 2: two cards fly off and fade;
##   D: the stack at several heights, staged with no flight (built from
##      state, as after a reconnect);
##   E: seat 0 ends its turn with rage and seat 1 with rage; seat 1's start
##      phase reset (7.2.4) clears its stack in one group.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/rage_cards.gd


func _state(v: Node, label: String) -> void:
	var q: FlightQueue = v.board.flight_queue
	var p1: Control = v.board.player1_board
	var p2: Control = v.board.player2_board
	v.note("%s busy=%s flying=%d seat0 rage=%d badge=%s stack=%d | seat1 rage=%d badge=%s stack=%d" % [
			label, q.is_busy(), q._flying.size(),
			v.gs.players[0].rage, p1.rage_label.text, p1.rage_stack_count(),
			v.gs.players[1].rage, p2.rage_label.text, p2.rage_stack_count()])


func _drain(v: Node) -> void:
	for _i in range(60):
		if not v.board.flight_queue.is_busy():
			return
		await v.wait(0.05)


func run(v: Node) -> void:
	# The scenario shows flights whatever the user's Animation speed is.
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	await v.wait(1.0)
	_state(v, "A before")
	await v._until_awaiting_action()
	v.tm.submit_action(CardEnums.ActionType.GAIN_RAGE, {"hand_index": 0})
	for i in range(4):
		await v.wait(0.15)
		_state(v, "A t=%.2f" % (0.15 * (i + 1)))
		v.shot("a_gain_rage_mid_%d" % i)
	await _drain(v)
	_state(v, "A landed")
	v.shot("a_gain_rage_landed")

	v.ed.set_rage(1, 1)
	await v.wait(0.2)
	v.h.gain_rage(1, 3)
	await v.wait(0.3)
	_state(v, "B increase mid")
	v.shot("b_increase_3_mid")
	await _drain(v)
	_state(v, "B landed")
	v.shot("b_increase_3_landed")

	v.h.reduce_rage(1, 2)
	await v.wait(0.25)
	_state(v, "C decrease mid")
	v.shot("c_decrease_2_mid")
	await _drain(v)
	_state(v, "C landed")
	v.shot("c_decrease_2_landed")

	for heights: Array in [[1, 0], [5, 3], [12, 8]]:
		v.ed.set_rage(0, heights[0])
		v.ed.set_rage(1, heights[1])
		await v.wait(0.3)
		_state(v, "D heights %s" % str(heights))
		v.shot("d_stack_%d_%d" % [heights[0], heights[1]])

	v.ed.set_rage(1, 4)
	await v.wait(0.2)
	_state(v, "E before end of turn")
	await v._until_awaiting_action()
	v.board.btn_end_main.pressed.emit()
	var shot_mid := false
	for _i in range(200):
		await v.wait(0.05)
		v.close_overlays()
		var p2: Control = v.board.player2_board
		if not shot_mid and v.gs.players[1].rage == 0 and v.board.flight_queue.is_busy() \
				and p2.rage_stack_count() < 4:
			_state(v, "E reset mid")
			v.shot("e_reset_mid")
			shot_mid = true
		if shot_mid and not v.board.flight_queue.is_busy():
			break
	_state(v, "E after reset")
	v.shot("e_reset_done")
	await v.check_sync(0, "F seat0_sync")
	await v.check_sync(1, "F seat1_sync")
