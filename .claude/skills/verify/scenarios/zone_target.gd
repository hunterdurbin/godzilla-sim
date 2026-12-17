extends RefCounted
## The zone target prompt (ZoneTargetAsk, a BoardAsks ask;
## hunterdurbin/godzilla-sim-issue-tracker#259) on the real board, seat 0's
## main phase, seat 1 holding battle cards in Zones 2 and 4 (1, 3):
##   A  the prompt lights the two zones on the opponent's board and shows its
##      source preview; a mouse click on Zone 4's card answers 3 and the
##      lights go;
##   B  a skippable prompt shows Confirm as Skip; Esc skips it (-1) and the
##      button is Confirm again;
##   C  the same prompt answered with the controller: the cursor lands on a
##      lit zone and A answers it.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/zone_target.gd <shots>

const BATTLE := "EBP01-016"


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	await _until_main(v, 0)
	v.ed.add_to_zone(1, 1, v.ed.mint_card(BATTLE), true)
	v.ed.add_to_zone(1, 3, v.ed.mint_card(BATTLE), true)
	await v.wait(0.5)
	var asks: BoardAsks = v.board.asks
	var confirm: Button = v.board.btn_confirm

	# --- A: mouse ---
	var answers: Array[int] = []
	_ask(v, answers, "Destroy a battle card", false)
	await v.wait(0.5)
	v.note("A open=%s view=%s" % [asks.is_open(&"zone_target"), asks.view])
	v.shot("a1_zone_prompt")
	_click(v, _zone_center(v, 1, 3))
	await v.wait(0.5)
	v.note("A answered %s open=%s" % [answers, asks.is_open()])
	v.shot("a2_answered")
	if answers != [3] or asks.is_open():
		v.note("FAIL the click on Zone 4 did not answer 3")
		return

	# --- B: skip with Esc ---
	_ask(v, answers, "Destroy a battle card (optional)", true)
	await v.wait(0.5)
	v.note("B can_skip=%s button=%s disabled=%s" % [asks.view.can_skip, confirm.text, confirm.disabled])
	v.shot("b1_skip_shown")
	var skip_shown: bool = confirm.text == v.board.tr("STR_GB_SKIP") and not confirm.disabled
	_key(v, KEY_ESCAPE)
	await v.wait(0.5)
	v.note("B answered %s open=%s button=%s" % [answers, asks.is_open(), confirm.text])
	v.shot("b2_skipped")
	if not skip_shown or answers.size() != 2 or answers[1] != -1 or asks.is_open() \
			or confirm.text == v.board.tr("STR_GB_SKIP"):
		v.note("FAIL Esc did not skip the zone prompt, or Skip stayed on the button")
		return

	# --- C: controller ---
	_ask(v, answers, "Destroy a battle card", false)
	await v.wait(0.2)
	await _pad(v, JOY_BUTTON_DPAD_LEFT) # wakes the pad: the cursor lands on a lit zone
	await v.wait(0.4)
	var nav: Node = v.board.get_node("GamepadBoardNav")
	v.note("C cursor=%s mode=%s" % [nav._element, nav._mode])
	v.shot("c1_pad_landing")
	await _pad(v, JOY_BUTTON_A)
	await v.wait(0.5)
	v.note("C answered %s open=%s" % [answers, asks.is_open()])
	v.shot("c2_pad_answered")
	if answers.size() != 3 or answers[2] not in [1, 3] or asks.is_open():
		v.note("FAIL A on the landing zone did not answer")


## Asks seat 0 to pick one of seat 1's Zones 2 and 4 (not awaited).
func _ask(v: Node, answers: Array[int], prompt: String, allow_skip: bool) -> void:
	var valid: Array[int] = [1, 3]
	var ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		var chosen: int = await v.tm.player_input.select_zone(0, 1, valid, prompt, allow_skip)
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


func _zone_center(v: Node, seat: int, zone: int) -> Vector2:
	return v.board.board_for(seat).zone_drawn_rect(zone).get_center()


func _click(v: Node, point: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = point
		ev.global_position = point
		v.get_viewport().push_input(ev, true)


func _key(v: Node, key: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = key
		ev.physical_keycode = key
		ev.pressed = pressed
		v.get_viewport().push_input(ev, true)


func _pad(v: Node, button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await v.wait(0.12)
