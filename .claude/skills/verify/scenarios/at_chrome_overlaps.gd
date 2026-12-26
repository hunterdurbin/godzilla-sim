extends RefCounted
## The board chrome that must stay clear of the All Together layout
## (hunterdurbin/godzilla-sim-issue-tracker#327, #332), as stills; at
## Head-to-head (no SCENARIO_SEATS) the same shots show the placement the
## two-seat board keeps:
##   a_prompt_preview  seat 0's main phase with counter points staged and a
##                     "discard 2" prompt up with an effect-source preview
##                     over the prompt: the preview clear of the standings
##                     under the log (#332)
##   b_end_screen      seat 0 concedes: the end panel with Rematch and its
##                     deck pick, the pick clear of the opponents' boards
##                     (#327); `over_log` says whether it covers the log
##                     (it does at Head-to-head, as it always has)
## Each shot's `[Scenario]` line gives the rects and an OVERLAP verdict;
## the run FAILs on either overlap. `RenderingServer.force_draw()` before
## each shot: a window macOS treats as hidden stops drawing, and the shot
## would be the last frame drawn.
## Run: SCENARIO_SEED=7 SCENARIO_RES=1920x1080 SCENARIO_SEATS=4 \
##   .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/at_chrome_overlaps.gd <shots>


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	if not await _until_main(v, 0):
		v.note("FAIL seat 0 never reached its main phase")
		return
	for seat in range(v.gs.seat_count()):
		v.gs.players[seat].counter_points = [9, 3, 7, 0][seat]
	v.board.turn_tracker.refresh_table()
	await v.wait(0.4)

	# --- a: a prompt with its source card ---
	var ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		await v.tm.player_input.choose_hand_discards(0, 2, v.gs.players[0].hand.size())
	ask.call()
	await v.wait(0.4)
	var source_id: String = CardUtils.base_id(v.gs.players[0].hand[0])
	v.board.selection.show_prompt_previews(source_id, "")
	await v.wait(0.5)
	var preview: Control = v.board.selection._prompt_preview_root
	var standings: Control = v.board.turn_tracker.standings
	var a_bad := false
	if preview == null or not preview.visible:
		v.note("FAIL a: no prompt preview")
		a_bad = true
	else:
		var p_rect := preview.get_global_rect()
		var s_rect := standings.get_global_rect() if standings else Rect2()
		var hit := standings != null and standings.visible and p_rect.intersects(s_rect)
		a_bad = hit
		v.note("a preview=%s standings=%s prompt=%s OVERLAP=%s" % [p_rect, s_rect,
				v.board.action_prompt_panel.get_global_rect(), hit])
	RenderingServer.force_draw()
	v.shot("a_prompt_preview")
	v.tm.player_input.resolve_hand_discard(0, [0, 1] as Array[int])
	await v.wait(0.6)
	v.close_overlays()
	# The prompt gone: the log reaches down to the standings again.
	var log_end: float = (v.board.get_node("LogPanel") as Control).get_global_rect().end.y
	v.note("a2 preview gone log_end=%s standings_top=%s" % [log_end,
			standings.global_position.y if standings else -1.0])
	if standings and standings.visible \
			and absf(standings.global_position.y - AllTogetherLayout.GAP - log_end) > 0.5:
		v.note("WARN a2: the log did not take its room back")
		a_bad = true

	# --- b: the end screen ---
	v.board.end_game.concede(0)
	for _i in range(40):
		if v.board.end_game_panel.visible:
			break
		v.close_overlays()
		await v.wait(0.25)
	await v.wait(0.8)
	var pick: Control = v.board.end_game.rematch_deck_select
	var b_bad := false
	if pick == null or not pick.visible:
		v.note("FAIL b: no rematch deck pick (end panel visible=%s)" % v.board.end_game_panel.visible)
		b_bad = true
	else:
		var r := pick.get_global_rect()
		var hits: PackedStringArray = []
		for seat in range(v.gs.seat_count()):
			if seat != 0 and r.intersects(v.board.board_for(seat).get_global_rect()):
				hits.append(str(seat))
		b_bad = not hits.is_empty()
		var log_panel: Control = v.board.get_node("LogPanel")
		v.note("b pick=%s save=%s log=%s OVERLAP=%s over_log=%s" % [r,
				v.board.system_menu.save_game_button.get_global_rect(),
				log_panel.get_global_rect(), ",".join(hits) if b_bad else "none",
				r.intersects(log_panel.get_global_rect())])
	RenderingServer.force_draw()
	v.shot("b_end_screen")
	v.note("RESULT preview_clear=%s pick_clear=%s" % [not a_bad, not b_bad])
	if a_bad or b_bad:
		v.note("FAIL the preview or the rematch deck pick overlaps")


## Passes the turns before `seat`'s main phase, a counter tie on the way
## answered with the first opponent offered (at_counter_hud.gd's).
func _until_main(v: Node, seat: int) -> bool:
	var asks: BoardAsks = v.board.asks
	for _i in range(160):
		if v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			if v.gs.current_player_id == seat:
				return true
			v.board.btn_end_main.pressed.emit()
		v.answer_turn_prompts()
		if asks.is_open(&"opponent_choice") and not asks.view.offered.is_empty():
			v.board.input_router.ask_gesture(BoardGesture.board(asks.view.offered[0], &"verify"))
		await v.wait(0.25)
	return false
