extends RefCounted
## The strategy target prompt (StrategyTargetAsk, a BoardAsks ask;
## hunterdurbin/godzilla-sim-issue-tracker#259) on the real board, seat 0's
## main phase, seat 1 holding strategy cards in both strategy zones (0, 1):
##   A  the prompt lights the two slots on the opponent's board and shows its
##      source preview; a mouse click on the second answers 1 and the lights go;
##   B  the same prompt answered with the controller: the cursor lands on
##      a lit slot and A answers it.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/strategy_target.gd <shots>

const STRATEGY := "EBP01-030"


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	await _until_main(v, 0)
	v.ed.set_strategy(1, 0, v.ed.mint_card(STRATEGY))
	v.ed.set_strategy(1, 1, v.ed.mint_card(STRATEGY))
	await v.wait(0.5)
	var asks: BoardAsks = v.board.asks

	# --- A: mouse ---
	var answers: Array[int] = []
	_ask(v, answers, "Choose a strategy card")
	await v.wait(0.5)
	v.note("A open=%s view=%s" % [asks.is_open(&"strategy_target"), asks.view])
	v.shot("a1_strategy_prompt")
	_click(v, _slot_center(v, 1, 1))
	await v.wait(0.5)
	v.note("A answered %s open=%s" % [answers, asks.is_open()])
	v.shot("a2_answered")
	if answers != [1] or asks.is_open():
		v.note("FAIL the click on the second slot did not answer 1")
		return

	# --- B: controller ---
	_ask(v, answers, "Choose a strategy card")
	await v.wait(0.2)
	await _pad(v, JOY_BUTTON_DPAD_LEFT) # wakes the pad: the cursor lands on a lit slot
	await v.wait(0.4)
	var nav: Node = v.board.get_node("GamepadBoardNav")
	v.note("B cursor=%s mode=%s" % [nav._element, nav._mode])
	v.shot("b1_pad_landing")
	await _pad(v, JOY_BUTTON_A)
	await v.wait(0.5)
	v.note("B answered %s open=%s" % [answers, asks.is_open()])
	v.shot("b2_pad_answered")
	if answers.size() != 2 or answers[1] not in [0, 1] or asks.is_open():
		v.note("FAIL A on the landing slot did not answer")


## Asks seat 0 to pick one of seat 1's strategy slots 0 and 1 (not awaited).
func _ask(v: Node, answers: Array[int], prompt: String) -> void:
	var valid: Array[int] = [0, 1]
	var ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		var chosen: int = await v.tm.player_input.select_strategy(0, 1, valid, prompt)
		answers.append(chosen)
	ask.call()


func _until_main(v: Node, seat: int) -> void:
	for _i in range(160):
		if v.gs.current_player_id == seat and v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			return
		v.close_overlays()
		if v.board.btn_confirm.visible and not v.board.btn_confirm.disabled:
			v.board.btn_confirm.pressed.emit()
		await v.wait(0.25)


func _slot_center(v: Node, seat: int, slot: int) -> Vector2:
	return v.board.board_for(seat).drawn_rect(v.board.board_for(seat).strategy_slots[slot]).abs().get_center()


func _click(v: Node, point: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = point
		ev.global_position = point
		v.get_viewport().push_input(ev, true)


func _pad(v: Node, button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await v.wait(0.12)
