extends RefCounted
## The replay viewer's CP and threat totals
## (hunterdurbin/godzilla-sim-issue-tracker#359): stages a board whose real
## totals are not the printed ones (EBP05-022's "+4,000 to your total",
## EBP02-017's +5,000, cards EBP01-014 keeps from engaging, EBP02-002's threat
## level), notes both labels of every live board after each step (the staging
## and, Head-to-head, a real counter phase that EBP02-029 doubles a card in,
## and the turn change), then
## opens the match's own replay, through a file, and compares the viewer's
## labels at the snapshot each step ended on. `live` / `viewer` / `older` (the
## same replay without its totals, as one recorded before them: the printed
## numbers) are the shots. The counter phase's steps must show the total the
## board projected before it (`counter_phase` lines). Read the `RESULT` line.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/replay_totals.gd <shots>
##      (also SCENARIO_SEATS=4, SCENARIO_MOBILE=1)

var _fails := 0
## Per step: {label, index (its snapshot), totals (per seat, as shown)}.
var _steps: Array[Dictionary] = []
## The step before the counter phase ({}: none played).
var _doubled: Dictionary = {}


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	await _step(v, "start")
	v.ed.set_current_monster(0, v.ed.mint_card("EBP02-002"), "discard")
	v.ed.set_monster_zone(0, 4)
	v.ed.add_to_zone(0, 0, v.ed.mint_card("EBP01-055"), true)
	v.ed.add_to_zone(0, 1, v.ed.mint_card("EBP01-017"), true)
	v.ed.add_to_zone(0, 5, v.ed.mint_card("EBP02-016"), true)
	await _step(v, "battle_cards")
	v.ed.add_to_zone(0, 6, v.ed.mint_card("EBP05-022"), true)
	v.ed.set_strategy(0, 0, v.ed.mint_card("EBP05-066"))
	await _step(v, "add_to_total")
	v.ed.set_strategy(0, 1, v.ed.mint_card("EBP02-017"))
	await _step(v, "strategy_bonus")
	v.ed.set_current_monster(1, v.ed.mint_card("EBP01-014"), "discard")
	v.ed.set_monster_zone(1, 4)
	v.ed.add_to_zone(1, 0, v.ed.mint_card("EBP01-017"), true)
	v.ed.add_to_zone(1, 1, v.ed.mint_card("EBP02-033"), true)
	v.ed.set_rage(1, 2)
	await _step(v, "non_engaging")
	_shot(v, "live")
	var staged := _steps.size() - 1
	if v.gs.players.size() == 2: # All Together asks for a counter opponent first
		v.ed.set_current_monster(1, v.ed.mint_card("EBP02-029"), "discard")
		await _step(v, "doubled") # seat 0's zone 2, in its column
		_doubled = _steps[-1]
		var next: int = v.gs.next_player(v.gs.current_player_id)
		v.tm.submit_action(CardEnums.ActionType.PASS, {})
		if not await v.until_turn(next):
			_fails += 1
		await _step(v, "next_turn")

	var recorder: ReplayRecorder = v.board.session.replay_recorder
	var path := "user://replay_totals_scenario.json"
	ReplayData.save_to_file(recorder._replay, path)
	v.note("snapshots=%d" % recorder._replay.snapshots.size())
	# The board under the viewer would draw its HUD over it.
	v.board.visible = false
	for layer: CanvasLayer in v.board.find_children("*", "CanvasLayer", true, false):
		layer.visible = false
	v.board.process_mode = Node.PROCESS_MODE_DISABLED
	await _view(v, ReplayData.load_from_file(path), staged, "viewer", true)
	var older := ReplayData.load_from_file(path)
	for snap: Dictionary in older.snapshots:
		snap.erase("totals")
	await _view(v, older, staged, "older", false)
	DirAccess.remove_absolute(path)
	v.note("RESULT %s (%d steps)" % ["ok" if _fails == 0 else "FAIL", _steps.size()])


func _step(v: Node, label: String) -> void:
	await v.wait(0.5)
	var recorder: ReplayRecorder = v.board.session.replay_recorder
	_steps.append({"label": label, "index": recorder._replay.snapshots.size() - 1,
			"totals": _totals(v.board.player_boards)})


func _view(v: Node, replay: ReplayData, staged: int, shot: String, compare: bool) -> void:
	ReplayData.pending_replay = replay
	var viewer: Control = load("res://scenes/replay/ReplayViewer.tscn").instantiate()
	v.get_tree().root.add_child(viewer)
	await v.wait(0.5)
	for i in range(_steps.size()):
		var step := _steps[i]
		viewer._render_snapshot(step["index"])
		await v.wait(0.2)
		var shown := _totals(viewer.player_boards)
		var same: bool = shown == step["totals"]
		v.note("%s %s live=%s viewer=%s%s" % [shot, step["label"], step["totals"], shown,
				"" if same or not compare else " MISMATCH"])
		if compare and not same:
			_fails += 1
		if i == staged:
			_shot(v, shot)
	if compare and not _doubled.is_empty():
		_view_counter_phase(v, viewer, replay)
	viewer.queue_free()
	await v.wait(0.3)


## The first steps of the counter phase (Resolve Effects, Counter Check).
func _view_counter_phase(v: Node, viewer: Control, replay: ReplayData) -> void:
	var seen: Array[int] = []
	for i in range(int(_doubled["index"]) + 1, replay.snapshots.size()):
		var snap := replay.snapshots[i]
		if int(snap["phase"]) != CardEnums.GamePhase.COUNTER or not snap["is_boundary"]:
			continue
		seen.append(int(snap["sub_phase"]))
		viewer._render_snapshot(i)
		var cp: String = _totals(viewer.player_boards)[0][0]
		var same: bool = cp == _doubled["totals"][0][0]
		v.note("counter_phase sub=%d live=%s viewer=%s%s" % [int(snap["sub_phase"]),
				_doubled["totals"][0][0], cp, "" if same else " MISMATCH"])
		if not same:
			_fails += 1
	if seen != ([0, 1] as Array[int]):
		v.note("counter_phase steps seen: %s, expected [0, 1]" % [seen])
		_fails += 1


## A shot of the state now, drawn even while the window is covered (macOS).
func _shot(v: Node, label: String) -> void:
	RenderingServer.force_draw()
	v.shot(label)


## Every seat's [CP, threat] label text, by seat.
func _totals(boards: Array[Control]) -> Array:
	var by_seat: Array = []
	by_seat.resize(boards.size())
	for board: Control in boards:
		by_seat[board.player_id] = [board.cp_label.text, board.threat_label.text]
	return by_seat
