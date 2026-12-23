extends RefCounted
## The All Together turn tracker, counter-point standings and counter-phase
## greying (hunterdurbin/godzilla-sim-issue-tracker#233), as stills:
##   a_standings   seat 0's main phase with counter points staged (4/3/7/0)
##   b_counter_tie seat 0's counter phase asking which of the tied opponents
##                 (seats 1 and 2, zone 4) to counter (AT-5.4.1)
##   c_isolated    the Counter Check stop after seat 2 was chosen: seat 2
##                 marked VS, every other opponent greyed out with "no
##                 abilities" (AT-5.4.2; hunterdurbin/godzilla-sim-issue-tracker#211 row 16)
##   d_after       the end phase: nobody greyed out
##   e_victory     a counter-point victory's end panel with every player's
##                 points (AT-3.2.1)
## At three seats seat 2 is still an opponent; seat 3's numbers are skipped.
## Run: SCENARIO_SEED=7 SCENARIO_RES=1920x1080 SCENARIO_SEATS=4 \
##   .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/at_counter_hud.gd <shots>

const POINTS := [4, 3, 7, 0]


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	var seats: int = v.gs.seat_count()
	var tracker: TurnTrackerModule = v.board.turn_tracker
	var asks: BoardAsks = v.board.asks
	await _until_main(v, 0)
	for seat in range(seats):
		v.gs.players[seat].counter_points = POINTS[seat]
	tracker.refresh_table()
	await v.wait(0.5)
	v.shot("a_standings")
	_note_standings(v)

	# A counter tie: seats 1 and 2 at zone 4 (seat 3 behind at zone 2).
	v.ed.set_monster_zone(1, 4)
	v.ed.set_monster_zone(2, 4)
	if seats > 3:
		v.ed.set_monster_zone(3, 2)
	tracker.player_settings[0]["auto_counter_check"] = false
	await v.wait(0.5)
	v.board.btn_end_main.pressed.emit()
	for _i in range(80):
		if asks.is_open(&"opponent_choice"):
			break
		if v.board.btn_confirm.visible and not v.board.btn_confirm.disabled:
			v.board.btn_confirm.pressed.emit()
		v.close_overlays()
		await v.wait(0.25)
	if not asks.is_open(&"opponent_choice"):
		v.note("FAIL no counter tie prompt (phase=%s)" % v.gs.current_phase)
		return
	await v.wait(0.4)
	v.shot("b_counter_tie")
	v.board.input_router.ask_gesture(BoardGesture.board(2, &"verify"))
	for _i in range(40):
		if v.gs.current_sub_phase == 1 and v.board.btn_confirm.visible:
			break
		v.close_overlays()
		await v.wait(0.25)
	await v.wait(0.5)
	v.note("C phase=%s sub=%d counter_opponent=%d" % [v.gs.current_phase, v.gs.current_sub_phase, v.gs.counter_opponent_id])
	v.shot("c_isolated")
	_note_standings(v)

	v.board.btn_confirm.pressed.emit()
	for _i in range(40):
		if v.gs.current_phase == CardEnums.GamePhase.END:
			break
		v.close_overlays()
		await v.wait(0.25)
	await v.wait(0.5)
	v.shot("d_after")
	_note_standings(v)

	# A counter-point victory for seat 2 (CounterResolver's game over).
	v.gs.players[2].counter_points = CounterResolver.COUNTER_POINTS_TO_WIN
	v.gs.game_over.emit(2, CounterResolver.REASON_COUNTER_POINT_VICTORY)
	await v.wait(1.0)
	var win_label: Label = v.board.end_game_panel.get_node_or_null("VBox/WinLabel")
	v.note("E end text=%s" % (win_label.text.replace("\n", " / ") if win_label else "<none>"))
	v.shot("e_victory")


## One line: each seat's standings row and whether its board is greyed out.
func _note_standings(v: Node) -> void:
	var parts: PackedStringArray = []
	for seat in range(v.gs.seat_count()):
		var pb: Node = v.board.board_for(seat)
		parts.append("seat %d pts=%d isolated=%s" % [seat, v.gs.players[seat].counter_points, pb.is_isolated()])
	v.note("phase=%s: %s" % [v.gs.current_phase, " | ".join(parts)])


## Passes the turns before `seat`'s main phase, a counter tie on the way
## answered with the first opponent offered (at_choose_opponent.gd's).
func _until_main(v: Node, seat: int) -> void:
	var asks: BoardAsks = v.board.asks
	for _i in range(160):
		if v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			if v.gs.current_player_id == seat:
				return
			v.board.btn_end_main.pressed.emit()
		v.close_overlays()
		if v.board.btn_confirm.visible and not v.board.btn_confirm.disabled:
			v.board.btn_confirm.pressed.emit()
		if asks.is_open(&"opponent_choice") and not asks.view.offered.is_empty():
			v.board.input_router.ask_gesture(BoardGesture.board(asks.view.offered[0], &"verify"))
		await v.wait(0.25)
	v.note("WARN seat %d never awaited an action (current=%d flow=%d)" % [seat, v.gs.current_player_id, v.tm.flow_state])
