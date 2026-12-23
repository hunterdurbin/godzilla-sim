extends RefCounted
## The All Together turn tracker, counter-point standings and counter-phase
## greying (hunterdurbin/godzilla-sim-issue-tracker#233), as stills:
##   a_standings     seat 0's main phase with counter points staged (9/3/7/0)
##   a2_hands_down   the opponent-hand toggle pressed: every opponent's fan
##                   dropped over its board (and back up after)
##   b_counter_tie   seat 0's counter phase asking which of the tied
##                   opponents (seats 1 and 2, zone 4) to counter (AT-5.4.1)
##   c_isolated      the Counter Check stop after seat 2 was chosen: seat 2
##                   marked VS, every other opponent greyed out with "no
##                   abilities" (AT-5.4.2; hunterdurbin/godzilla-sim-issue-tracker#211 row 16)
##   e_victory       the counter itself: seat 0's battle cards (staged to
##                   reach seat 2's threat) counter seat 2's rank I monster,
##                   1 point makes 10, a counter-point victory (AT-3.2.1):
##                   the standings read 10, nobody greyed out, the end panel
##                   lists every player's points
## Run: SCENARIO_SEED=7 SCENARIO_RES=1920x1080 SCENARIO_SEATS=4 \
##   .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/at_counter_hud.gd <shots>

const POINTS := [9, 3, 7, 0]
const BATTLE := "EBP01-016"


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
	var toggle: Button = v.board.opponent_hand_toggle_button
	v.note("A toggle visible=%s rect=%s" % [toggle.visible, toggle.get_global_rect()])
	toggle.pressed.emit()
	await v.wait(0.6)
	v.shot("a2_hands_down")
	toggle.pressed.emit()
	await v.wait(0.4)

	# A counter tie: seats 1 and 2 at zone 4 (seat 3 behind at zone 2), and
	# seat 0 with enough counter power for seat 2's threat.
	v.ed.set_monster_zone(1, 4)
	v.ed.set_monster_zone(2, 4)
	if seats > 3:
		v.ed.set_monster_zone(3, 2)
	var me: PlayerState = v.gs.players[0]
	for zone in range(8):
		if me.get_total_counter_power() >= v.gs.players[2].get_threat_level():
			break
		if zone != me.monster_zone - 1 and me.get_zone_top_card(zone).is_empty():
			v.ed.add_to_zone(0, zone, v.ed.mint_card(BATTLE), true)
	v.note("B CP %d vs seat 2 threat %d" % [me.get_total_counter_power(), v.gs.players[2].get_threat_level()])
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

	# The counter: seat 0 scores seat 2's rank and wins on 10.
	v.board.btn_confirm.pressed.emit()
	for _i in range(60):
		if v.tm.is_game_over:
			break
		v.close_overlays()
		await v.wait(0.25)
	await v.wait(1.0)
	var win_label: Label = v.board.end_game_panel.get_node_or_null("VBox/WinLabel")
	v.note("E game_over=%s end text=%s" % [v.tm.is_game_over,
			win_label.text.replace("\n", " / ") if win_label else "<none>"])
	if not v.tm.is_game_over:
		v.note("FAIL no counter-point victory")
	_note_standings(v)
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
