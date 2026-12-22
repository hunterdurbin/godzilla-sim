extends RefCounted
## Hotseat turn indicators (hunterdurbin/godzilla-sim-issue-tracker#284):
## with the default settings (outline and toast on "own turn"), seat 1's
## turn in a hotseat game shows its playmat outline and a "YOUR TURN" toast,
## as seat 0's does. Shoots `turn_1_toast` while the toast is up and
## `turn_1_outline` after it fades; a "[Scenario] FAIL" line fails the run.
## SCENARIO_BOT=1 turns seat 1 into the bot: its turn then gets no outline
## and no toast (the default mode is "own turn").
## Run: [SCENARIO_MOBILE=1] [SCENARIO_BOT=1] .claude/skills/verify/scenario.sh \
##   <godot> .claude/skills/verify/scenarios/hotseat_turn_indicator.gd <shots>


func run(v: Node) -> void:
	# The defaults, in memory only (settings.cfg is never saved here).
	GameSettings.turn_outline_mode = 0
	GameSettings.turn_alert_mode = 0
	var table: TableView = v.board._session.table
	var bot: bool = table.has_kind(TableView.SeatKind.BOT)
	await _until_turn(v, 0)
	await v.wait(2.0) # seat 0's own toast fades
	var toast: Control = v.board.get_node("TurnToast")
	v.board.btn_end_main.pressed.emit()
	var toast_text := ""
	for _i in range(400):
		if v.gs.current_player_id == 1 and toast.visible:
			toast_text = (toast.get("_label") as Label).text
			break
		if v.gs.current_player_id == 1 and bot and v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			break
		v.close_overlays()
		if v.board.btn_confirm.visible and not v.board.btn_confirm.disabled:
			v.board.btn_confirm.pressed.emit()
		await v.wait(0.05)
	await v.wait(0.3) # the toast's fade-in
	v.shot("turn_1_toast")
	var glow: Control = v.board.board_for(1).get("_active_glow")
	var glow_on := glow != null and glow.visible
	v.note("seat 1's turn: current=%d toast=%s outline=%s bot=%s" % [v.gs.current_player_id, "\"%s\"" % toast_text, glow_on, bot])
	if bot:
		if toast_text != "" or glow_on:
			v.note("FAIL the bot's turn showed an indicator in mode 0")
	else:
		if toast_text != v.board.tr("STR_GB_YOUR_TURN"):
			v.note("FAIL seat 1's toast is %s, not YOUR TURN" % "\"%s\"" % toast_text)
		if not glow_on:
			v.note("FAIL seat 1's playmat has no outline")
	await v.wait(2.0)
	v.shot("turn_1_outline")


## Waits until `seat` awaits its main-phase action, closing overlays and
## answering any confirmation on the way.
func _until_turn(v: Node, seat: int) -> void:
	for _i in range(160):
		if v.gs.current_player_id == seat and v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			return
		v.close_overlays()
		var pick: Node = v.board.find_child("FirstPlayerContainer", true, false)
		if pick and pick.get_child_count() > 0:
			(pick.get_child(0) as Button).pressed.emit()
		if v.board.btn_confirm.visible and not v.board.btn_confirm.disabled:
			v.board.btn_confirm.pressed.emit()
		await v.wait(0.25)
	v.note("FAIL seat %d never awaited an action (current=%d flow=%d)" % [seat, v.gs.current_player_id, v.tm.flow_state])
