extends RefCounted
## Draw card flights (hunterdurbin/godzilla-sim-issue-tracker#241):
##   A: seat 0 draws 5 by an effect: one staggered group deck → hand, cards
##      face down until they land, the deck count held, End Main held while
##      the queue plays and offered again once it drains;
##   B: the opponent (seat 1) draws 2: face down all the way;
##   C: the board and the engine agree once the queue is empty;
##   D: the controller cursor never stops on a card still in flight.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/draw_flights.gd


func _state(v: Node, label: String) -> void:
	var q: FlightQueue = v.board.flight_queue
	var pb: Control = v.board.player1_board
	var hidden := 0
	for card: Control in pb.hand_manager.get_cards():
		if card.modulate.a < 0.5:
			hidden += 1
	var nav: Node = v.board.get_node("GamepadBoardNav")
	var pad_stops := 0
	for i in range(pb.hand_manager.get_cards().size()):
		if nav._element_usable("hand_%d" % i):
			pad_stops += 1
	v.note("%s busy=%s end_main_disabled=%s deck_badge=%s deck_state=%d hidden_hand=%d flying=%d pad_stops=%d" % [
			label, q.is_busy(), v.board.btn_end_main.disabled, pb._deck_count_badge.text,
			v.gs.players[0].main_deck.size(), hidden, q._flying.size(), pad_stops])


func run(v: Node) -> void:
	# The scenario shows flights whatever the user's Animation speed is.
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	await v.wait(1.0)
	_state(v, "A before")
	v.h.draw_cards(0, 5)
	_state(v, "A queued")
	await v.wait(0.2)
	_state(v, "A t=0.2")
	v.shot("draw5_mid_a")
	await v.wait(0.2)
	_state(v, "A t=0.4")
	v.shot("draw5_mid_b")
	await v.wait(1.2)
	_state(v, "A drained")
	v.shot("draw5_landed")

	v.h.draw_cards(1, 2)
	await v.wait(0.25)
	_state(v, "B t=0.25")
	v.shot("opp_draw_mid")
	await v.wait(1.0)
	_state(v, "B drained")

	await v.check_sync(0, "C seat0_sync")
	await v.check_sync(1, "C seat1_sync")
