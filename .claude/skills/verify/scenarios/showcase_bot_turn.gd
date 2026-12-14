extends RefCounted
## A bot turn's plays showcase one after another, in the order the engine
## played them (hunterdurbin/godzilla-sim-issue-tracker#244 acceptance). Seat
## 0 ends its main phase; the bot (seat 1) gets playable battle and strategy
## cards and plays its turn. Shots `bot_NN` every 0.35 s while the queue is
## busy; the `[Scenario] flight` lines give the engine's order.
## Run: SCENARIO_BOT=1 .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/showcase_bot_turn.gd <shots>


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	if v.board.bot_player == null:
		v.note("FAIL no bot: run with SCENARIO_BOT=1")
		return
	v.tm.events.card_flight.connect(func(f: Dictionary) -> void:
		if f[CardFlight.KEY_CAUSE] != CardFlight.CAUSE_DRAW:
			v.note("flight %s %s → %s" % [f[CardFlight.KEY_CAUSE], f[CardFlight.KEY_CARD_IDS],
					f[CardFlight.KEY_TO]]))
	v.ed.set_monster_zone(0, 6) # the bot may play up to rank 6
	for id: String in ["EBP02-031", "EBP02-031", "EBP04-089"]:
		v.ed.add_to_hand(1, v.ed.mint_card(id))
	await v.wait(0.5)
	v.board.btn_end_main.pressed.emit()
	var n := 0
	var seen_busy := false
	for _i in range(120):
		await v.wait(0.35)
		v.close_overlays()
		var busy: bool = v.board.flight_queue.is_busy()
		if busy and v.gs.current_player_id == 1:
			seen_busy = true
			n += 1
			v.shot("bot_%02d" % n)
		elif seen_busy and v.gs.current_player_id != 1:
			break
	v.shot("bot_end")
	await v.check_sync(1, "bot_sync_seat1")
