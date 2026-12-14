extends RefCounted
## Discard card flights (hunterdurbin/godzilla-sim-issue-tracker#243):
##   A: seat 0 gains rage: its card flies hand → discard face up, the
##      discard count and top card held until it lands;
##   B: seat 0 invades: the cost card flies the same way;
##   C: an effect makes seat 1 discard its whole hand: one staggered group
##      from the face-down hand, each card turning face up as it leaves, the
##      count rising as each lands;
##   D: the board and the engine agree once the queue is empty.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/discard_flights.gd


func _state(v: Node, label: String, pid: int = 0) -> void:
	var q: FlightQueue = v.board.flight_queue
	var pb: Control = v.board.player1_board if pid == 0 else v.board.player2_board
	v.note("%s busy=%s discard_badge=%s discard_state=%d top_shown=%s flying=%d hand=%d" % [
			label, q.is_busy(), pb._discard_count_badge.text, v.gs.players[pid].discard_pile.size(),
			pb._discard_last_id, q._flying.size(), pb.hand_manager.get_card_count()])


func _submit(v: Node, action: int, hand_index: int) -> void:
	await v._until_awaiting_action()
	v.tm.submit_action(action, {"hand_index": hand_index})


func _invader(v: Node) -> int:
	var hand: Array = v.gs.players[0].hand
	for i in range(hand.size()):
		if int(hand[i].get("invasion_icon", 0)) > 0:
			return i
	return -1


func run(v: Node) -> void:
	# The scenario shows flights whatever the user's Animation speed is.
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	await v.wait(1.0)
	_state(v, "A before")
	await _submit(v, CardEnums.ActionType.GAIN_RAGE, 0)
	_state(v, "A queued")
	await v.wait(0.15)
	_state(v, "A t=0.15")
	v.shot("rage_discard_mid_a")
	await v.wait(0.12)
	v.shot("rage_discard_mid_b")
	await v.wait(1.0)
	_state(v, "A drained")
	v.shot("rage_discard_landed")

	var idx := _invader(v)
	v.note("B invader hand index %d" % idx)
	if idx >= 0:
		await _submit(v, CardEnums.ActionType.INVADE, idx)
		_state(v, "B queued")
		await v.wait(0.15)
		_state(v, "B t=0.15")
		v.shot("invade_discard_mid_a")
		await v.wait(0.12)
		v.shot("invade_discard_mid_b")
		await v.wait(1.2)
		v.close_overlays()
		_state(v, "B drained")
		v.shot("invade_discard_landed")
		for line in v.log_tail(4):
			v.note("B log: %s" % line)

	_state(v, "C before", 1)
	v.h.discard_hand_to(1, 0)
	await v.wait(0.2)
	_state(v, "C t=0.2", 1)
	v.shot("effect_discard_mid")
	await v.wait(1.5)
	_state(v, "C drained", 1)
	v.shot("effect_discard_landed")

	await v.check_sync(0, "D seat0_sync")
	await v.check_sync(1, "D seat1_sync")
