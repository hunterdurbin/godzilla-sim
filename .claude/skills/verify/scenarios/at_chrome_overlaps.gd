extends RefCounted
## The board chrome that must stay clear of the All Together layout
## (hunterdurbin/godzilla-sim-issue-tracker#327, #332), as stills; at
## Head-to-head (no SCENARIO_SEATS) the same shots show the placement the
## two-seat board keeps:
##   a_prompt_preview    seat 0's main phase with counter points staged and a
##                       "discard 2" prompt up with an effect-source preview
##                       over the prompt: the preview clear of the standings
##                       under the log, the log ending above it (#332); once
##                       the prompt goes, the log reaches the standings again
##   c_end_with_preview  a "discard 1" prompt up with its source preview and
##                       the sticky pending-effect slot, and seat 0 concedes:
##                       the end screen keeps none of them and the log a
##                       usable height (#332 review)
##   b_end_screen        the same end screen: the rematch deck pick clear of
##                       the opponents' boards (#327); `over_log` says
##                       whether it covers the log (it does at Head-to-head,
##                       as it always has)
## Each step's `[Scenario]` line gives the rects; the run FAILs if any check
## does (`RESULT` names which). `RenderingServer.force_draw()` before each
## shot: a window macOS treats as hidden stops drawing, and the shot would
## be the last frame drawn.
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
	var sel: SelectionController = v.board.selection
	var log_panel: Control = v.board.get_node("LogPanel")
	var standings: Control = v.board.turn_tracker.standings
	_open_prompt(v, 2)
	await v.wait(0.4)
	sel.show_prompt_previews(CardUtils.base_id(v.gs.players[0].hand[0]), "")
	await v.wait(0.5)
	var preview := _preview_row(sel)
	var a_bad := false
	if preview == null or not preview.visible:
		v.note("WARN a: no prompt preview")
		a_bad = true
	else:
		var p_rect := preview.get_global_rect()
		var s_rect := standings.get_global_rect() if standings else Rect2()
		var hit := standings != null and standings.visible and p_rect.intersects(s_rect)
		# The log ends above the preview (at Head-to-head it ends far above).
		var log_over := log_panel.get_global_rect().end.y > p_rect.position.y + 0.5
		a_bad = hit or log_over
		v.note("a preview=%s standings=%s prompt=%s log=%s OVERLAP=%s log_over_preview=%s" % [p_rect,
				s_rect, v.board.action_prompt_panel.get_global_rect(), log_panel.get_global_rect(),
				hit, log_over])
	RenderingServer.force_draw()
	v.shot("a_prompt_preview")
	v.tm.player_input.resolve_hand_discard(0, [0, 1] as Array[int])
	await v.wait(0.6)
	v.close_overlays()
	# The prompt gone: the log reaches down to the standings again.
	var log_end: float = log_panel.get_global_rect().end.y
	v.note("a2 preview gone log_end=%s standings_top=%s" % [log_end,
			standings.global_position.y if standings else -1.0])
	if standings and standings.visible \
			and absf(standings.global_position.y - AllTogetherLayout.GAP - log_end) > 0.5:
		v.note("WARN a2: the log did not take its room back")
		a_bad = true

	# --- c, then b: the game ends with a prompt's previews up ---
	_open_prompt(v, 1)
	await v.wait(0.4)
	var hand: Array = v.gs.players[0].hand
	sel.show_prompt_previews(CardUtils.base_id(hand[0]), "")
	sel.show_stack_hover_preview(CardUtils.base_id(hand[1]))
	await v.wait(0.5)
	v.note("c before end: previews=%d" % sel.prompt_preview_count())
	v.board.end_game.concede(0)
	for _i in range(40):
		if v.board.end_game_panel.visible:
			break
		v.close_overlays()
		await v.wait(0.25)
	await v.wait(0.8)
	# c: nothing of the prompt stays, and the log keeps a usable height.
	var left := sel.prompt_preview_count()
	var log_rect := log_panel.get_global_rect()
	var c_bad := left > 0 or log_rect.size.y < 40.0
	v.note("c end screen: previews_left=%d log=%s" % [left, log_rect])
	RenderingServer.force_draw()
	v.shot("c_end_with_preview")
	# b: the rematch deck pick, clear of the boards.
	var pick: Control = v.board.end_game.rematch_deck_select
	var b_bad := false
	if pick == null or not pick.visible:
		v.note("WARN b: no rematch deck pick (end panel visible=%s)" % v.board.end_game_panel.visible)
		b_bad = true
	else:
		var r := pick.get_global_rect()
		var hits: PackedStringArray = []
		for seat in range(v.gs.seat_count()):
			if seat != 0 and r.intersects(v.board.board_for(seat).get_global_rect()):
				hits.append(str(seat))
		b_bad = not hits.is_empty()
		v.note("b pick=%s save=%s log=%s OVERLAP=%s over_log=%s" % [r,
				v.board.system_menu.save_game_button.get_global_rect(),
				log_rect, ",".join(hits) if b_bad else "none", r.intersects(log_rect)])
	v.shot("b_end_screen")
	v.note("RESULT preview_clear=%s pick_clear=%s end_clears_previews=%s" % [not a_bad, not b_bad, not c_bad])
	if a_bad or b_bad or c_bad:
		v.note("FAIL a preview, the log or the rematch deck pick is out of place")


## A hand discard prompt for seat 0 (`count` cards), left open.
func _open_prompt(v: Node, count: int) -> void:
	var ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		await v.tm.player_input.choose_hand_discards(0, count, v.gs.players[0].hand.size())
	ask.call()


## The prompt-preview row (the first preview card's parent), or null.
func _preview_row(sel: SelectionController) -> Control:
	if sel.prompt_preview_count() == 0:
		return null
	return sel.prompt_preview_control(0).get_parent() as Control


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
