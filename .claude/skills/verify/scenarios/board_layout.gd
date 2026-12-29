extends RefCounted
## The board's layout on your turn and on the opponents' turns, as stills
## (hunterdurbin/godzilla-sim-issue-tracker#231): `turn_<seat>` on the
## first player's turn, then on each following seat's turn, once round the
## table (All Together draws the first player, AT-4.2.1:
## hunterdurbin/godzilla-sim-issue-tracker#269; Head-to-head starts seat
## 0). Head-to-head before/after comparisons run it with a fixed seed
## (identical deals) at a fixed size; All Together runs add SCENARIO_SEATS.
## Flights off and a solid turn outline, so two runs draw the same pixels.
## Run: SCENARIO_SEED=7 SCENARIO_RES=1920x1080 [SCENARIO_SEATS=4] \
##   .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/board_layout.gd <shots>


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GameSettings.turn_outline_effect = 6 # solid: no pulse between runs (in memory only)
	var seats: int = v.gs.seat_count()
	var table: TableView = v.board.session.table
	var first: int = 0 if table.is_head_to_head() else v.tm.first_player_id
	await _until_turn(v, first)
	_refresh_outline(v)
	await v.wait(1.5)
	v.note("viewport=%s seats=%d first=%d" % [v.get_viewport().get_visible_rect().size, seats, first])
	v.shot("turn_%d" % first)
	_note_boards(v)
	for step in range(1, seats):
		var seat := (first + step) % seats
		v.board.btn_end_main.pressed.emit()
		await _until_turn(v, seat)
		_refresh_outline(v)
		await v.wait(1.5)
		v.shot("turn_%d" % seat)
		_note_boards(v)


## Waits until `seat` awaits its main-phase action, closing overlays and
## answering any confirmation on the way.
func _until_turn(v: Node, seat: int) -> void:
	for _i in range(160):
		if v.gs.current_player_id == seat and v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			return
		v.close_overlays()
		# Solo v Bot (SCENARIO_BOT=1): seat 0 goes first.
		var pick: Node = v.board.find_child("FirstPlayerContainer", true, false)
		if pick and pick.get_child_count() > 0:
			(pick.get_child(0) as Button).pressed.emit()
		if v.board.btn_confirm.visible and not v.board.btn_confirm.disabled:
			v.board.btn_confirm.pressed.emit()
		# All Together counter tie ("Choose your counter opponent"): the first
		# one offered.
		var asks: BoardAsks = v.board.asks
		if asks.is_open(&"opponent_choice") and not asks.view.offered.is_empty():
			v.board.input_router.ask_gesture(BoardGesture.board(asks.view.offered[0], &"verify"))
		await v.wait(0.25)
	v.note("WARN seat %d never awaited an action (current=%d flow=%d)" % [seat, v.gs.current_player_id, v.tm.flow_state])


## Re-applies the turn outline under the solid effect.
func _refresh_outline(v: Node) -> void:
	for seat in range(v.gs.seat_count()):
		var pb: Node = v.board.board_for(seat)
		if pb != null:
			pb.set_active_glow(seat == v.gs.current_player_id)


## One line per seat: its board's rect and drawn width (canvas units) and
## its text scale (PlayerBoard.text_scale: drawn height over BoardTextScale.REFERENCE_HEIGHT).
func _note_boards(v: Node) -> void:
	var parts: PackedStringArray = []
	for seat in range(v.gs.seat_count()):
		var pb: Control = v.board.board_for(seat)
		var aspect: float = (pb.get_script() as Script).get_script_constant_map()["VISIBLE_ASPECT"]
		var drawn := minf(pb.size.x, pb.size.y * aspect)
		parts.append("seat %d %dx%d drawn %d text=%.2f" % [seat, pb.size.x, pb.size.y, drawn, pb.text_scale()])
	v.note("turn of seat %d: %s" % [v.gs.current_player_id, " | ".join(parts)])
