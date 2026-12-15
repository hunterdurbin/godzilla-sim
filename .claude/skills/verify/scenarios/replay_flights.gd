extends RefCounted
## Replay playback of card flights (hunterdurbin/godzilla-sim-issue-tracker#249):
##   A: record two draws on the real board, then open the recording in the
##      replay viewer: stepping to each draw's snapshot flies the cards into
##      the hand panel (shots mid-flight) with the deck count held;
##   B: a seek (turn slider) cancels the flight and lands on the end state;
##   C: the same replay with its flights stripped (a replay recorded before
##      flights existed) steps with nothing flying.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/replay_flights.gd


func _state(v: Node, viewer: Control, label: String) -> void:
	var hidden := 0
	for child in viewer.p1_hand_grid.get_children():
		if not child.is_queued_for_deletion() and (child as Control).modulate.a < 0.5:
			hidden += 1
	v.note("%s snapshot=%d busy=%s flying=%d hidden_hand=%d deck_badge=%s hand=%d" % [
			label, viewer._snapshot_index, viewer._flights.is_busy(), viewer._flights._flying.size(),
			hidden, viewer.player1_board._deck_count_badge.text, viewer.p1_hand_grid.get_child_count()])


func _open(v: Node, replay: ReplayData) -> Control:
	ReplayData.pending_replay = replay
	var viewer: Control = load("res://scenes/replay/ReplayViewer.tscn").instantiate()
	v.get_tree().root.add_child(viewer)
	await v.wait(0.5)
	return viewer


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	await v.wait(1.0)
	var rec: ReplayRecorder = v.board.get_node("GameSession").replay_recorder
	v.h.draw_cards(0, 3)
	await v.wait(1.5)
	v.h.draw_cards(0, 2)
	await v.wait(1.5)
	var replay := rec.finish(-1, "scenario", 0)
	var with_flights := 0
	var flight_snaps: Array[int] = []
	for i in range(replay.snapshots.size()):
		if not ReplayData.flights_of(replay.snapshots[i]).is_empty():
			with_flights += 1
			flight_snaps.append(i)
	v.note("recorded %d snapshots, %d with flights %s" % [replay.snapshots.size(), with_flights, str(flight_snaps)])
	if flight_snaps.is_empty():
		v.note("FAIL no flights recorded")
		return

	# A: step onto a flight's snapshot.
	var viewer := await _open(v, replay)
	var target := flight_snaps[0]
	viewer._render_snapshot(target - 1)
	await v.wait(0.2)
	_state(v, viewer, "A before")
	viewer._on_next_pressed()
	await v.wait(0.2)
	_state(v, viewer, "A t=0.2")
	v.shot("replay_draw_mid_a")
	await v.wait(0.2)
	v.shot("replay_draw_mid_b")
	await v.wait(1.2)
	_state(v, viewer, "A landed")
	v.shot("replay_draw_landed")

	# B: seek while the next flight plays.
	viewer._render_snapshot(flight_snaps[-1] - 1)
	viewer._on_next_pressed()
	await v.wait(0.2)
	_state(v, viewer, "B flying")
	viewer.turn_slider.value = 0.0
	_state(v, viewer, "B after seek to 0")
	viewer.turn_slider.value = flight_snaps[-1]
	_state(v, viewer, "B after seek to last flight")
	await v.wait(0.3)
	_state(v, viewer, "B settled")
	v.shot("replay_seek_end_state")
	viewer.queue_free()

	# C: a replay recorded before flights existed.
	for snap in replay.snapshots:
		snap.erase("flights")
	viewer = await _open(v, replay)
	viewer._render_snapshot(target - 1)
	viewer._on_next_pressed()
	await v.wait(0.2)
	_state(v, viewer, "C old replay step")
	v.shot("replay_old_no_flights")
