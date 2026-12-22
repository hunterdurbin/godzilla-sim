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
	GameSettings.turn_outline_mode = GameSettings.IndicatorMode.OWN_TURN
	GameSettings.turn_alert_mode = GameSettings.IndicatorMode.OWN_TURN
	var table: TableView = v.board._session.table
	var bot: bool = table.has_kind(TableView.SeatKind.BOT)
	if not await v.until_turn(0):
		v.note("FAIL seat 0 never got its main phase")
		return
	await v.wait(2.0) # seat 0's own toast fades
	var toast: TurnToast = v.board.get_node("TurnToast")
	v.board.btn_end_main.pressed.emit()
	var toast_text := ""
	for _i in range(400):
		if v.gs.current_player_id == 1:
			toast_text = toast.shown_text()
			var bot_acting: bool = bot and v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION
			if toast_text != "" or bot_acting:
				break
		v.answer_turn_prompts()
		await v.wait(0.05)
	await v.wait(0.3) # the toast's fade-in
	v.shot("turn_1_toast")
	var glow_on: bool = v.board.board_for(1).has_active_glow()
	v.note("seat 1's turn: current=%d toast=\"%s\" outline=%s bot=%s" % [
			v.gs.current_player_id, toast_text, glow_on, bot])
	if bot:
		if toast_text != "" or glow_on:
			v.note("FAIL the bot's turn showed an indicator in OWN_TURN mode")
	else:
		if toast_text != v.board.tr("STR_GB_YOUR_TURN"):
			v.note("FAIL seat 1's toast is \"%s\", not YOUR TURN" % toast_text)
		if not glow_on:
			v.note("FAIL seat 1's playmat has no outline")
	await v.wait(2.0)
	v.shot("turn_1_outline")
