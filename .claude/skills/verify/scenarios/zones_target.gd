extends RefCounted
## The multi-zone target prompt (ZonesTargetAsk, a BoardAsks ask;
## hunterdurbin/godzilla-sim-issue-tracker#259) on the real board, seat 0's
## main phase, seat 1 holding battle cards in Zones 2, 4 and 6 (1, 3, 5):
##   A  pick two of three by mouse: each click toggles a pick (selected look,
##      "Selected (n/2)"), the ask stays open; a second click unpicks; Esc
##      does nothing (mandatory); Confirm is enabled only at 2 picks and
##      answers them in pick order, and the lights go;
##   B  an "up to" prompt: Confirm is enabled with no picks, Esc still does
##      nothing, and Confirm declines it with [];
##   C  lowest-first (ESD05-005 style): only the lowest zone glows; a click
##      on a higher one is ignored; picking in order lights the next;
##   D  the controller: the cursor lands on a lit zone, A toggles and the
##      cursor stays put, X (End Main / Confirm) answers at the count.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/zones_target.gd <shots>

const BATTLE := "EBP01-016"


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	await _until_main(v, 0)
	for zone in [1, 3, 5]:
		v.ed.add_to_zone(1, zone, v.ed.mint_card(BATTLE), true)
	await v.wait(0.5)
	var asks: BoardAsks = v.board.asks
	var confirm: Button = v.board.btn_confirm
	var answers: Array = []

	# --- A: mouse ---
	_ask(v, answers, "Destroy 2 battle cards", 2, false, {})
	await v.wait(0.5)
	v.note("A open=%s view=%s confirm_disabled=%s" % [asks.is_open(&"zones_target"), asks.view, confirm.disabled])
	v.shot("a1_zones_prompt")
	var a_closed_disabled: bool = confirm.disabled
	_click(v, _zone_center(v, 1, 1))
	await v.wait(0.3)
	_click(v, _zone_center(v, 1, 3))
	await v.wait(0.3)
	v.note("A picked=%s prompt=%s confirm_disabled=%s" % [asks.view.picked,
			v.board.card_select_prompt.text.replace("\n", " | "), confirm.disabled])
	v.shot("a2_two_picked")
	var a_two: bool = asks.view.picked == [1, 3] and not confirm.disabled
	_click(v, _zone_center(v, 1, 1)) # unpick
	await v.wait(0.3)
	var a_unpicked: bool = asks.view.picked == [3] and confirm.disabled
	_click(v, _zone_center(v, 1, 5))
	await v.wait(0.3)
	_key(v, KEY_ESCAPE)
	await v.wait(0.3)
	v.note("A after unpick+repick+Esc picked=%s open=%s" % [asks.view.picked, asks.is_open(&"zones_target")])
	v.shot("a3_after_esc")
	var a_esc_kept: bool = asks.is_open(&"zones_target") and asks.view.picked == [3, 5]
	_click(v, confirm.get_global_rect().get_center())
	await v.wait(0.5)
	v.note("A answered %s open=%s" % [answers, asks.is_open()])
	v.shot("a4_answered")
	if not (a_closed_disabled and a_two and a_unpicked and a_esc_kept) or answers.size() != 1 \
			or str(answers[0]) != str([3, 5]) or asks.is_open():
		v.note("FAIL A: closed_disabled=%s two=%s unpicked=%s esc_kept=%s" % [
				a_closed_disabled, a_two, a_unpicked, a_esc_kept])
		return

	# --- B: up to, declined ---
	_ask(v, answers, "Destroy up to 2 battle cards", 2, true, {})
	await v.wait(0.5)
	var b_enabled: bool = not confirm.disabled
	_key(v, KEY_ESCAPE)
	await v.wait(0.3)
	var b_esc_kept: bool = asks.is_open(&"zones_target")
	v.shot("b1_up_to")
	confirm.pressed.emit()
	await v.wait(0.5)
	v.note("B enabled_at_0=%s esc_kept=%s answered %s" % [b_enabled, b_esc_kept, answers])
	if not (b_enabled and b_esc_kept) or answers.size() != 2 or str(answers[1]) != "[]" or asks.is_open():
		v.note("FAIL B: the up-to prompt was not declined through Confirm")
		return

	# --- C: lowest first ---
	var weights := {1: 1, 3: 2, 5: 3}
	_ask(v, answers, "Destroy 3 in order from lowest rank", 3, false, ZoneSelectConstraints.lowest_first(weights))
	await v.wait(0.5)
	var pboard: Control = v.board.board_for(1)
	var c_lit := _lit(pboard)
	v.shot("c1_lowest_first")
	_click(v, _zone_center(v, 1, 5)) # not the lowest yet: ignored
	await v.wait(0.3)
	var c_ignored: bool = asks.view.picked.is_empty()
	_click(v, _zone_center(v, 1, 1))
	await v.wait(0.3)
	_click(v, _zone_center(v, 1, 3))
	await v.wait(0.3)
	var c_lit2 := _lit(pboard)
	v.shot("c2_two_in_order")
	_click(v, _zone_center(v, 1, 5))
	await v.wait(0.3)
	confirm.pressed.emit()
	await v.wait(0.5)
	v.note("C lit=%s ignored=%s lit_after_two=%s answered %s" % [c_lit, c_ignored, c_lit2, answers])
	if c_lit != [1] or not c_ignored or c_lit2 != [5] or answers.size() != 3 \
			or str(answers[2]) != str([1, 3, 5]):
		v.note("FAIL C: lowest-first order not honoured")
		return

	# --- D: controller ---
	_ask(v, answers, "Destroy 2 battle cards", 2, false, {})
	await v.wait(0.2)
	await _pad(v, JOY_BUTTON_DPAD_LEFT) # wakes the pad: the cursor lands on a lit zone
	await v.wait(0.4)
	var nav: Node = v.board.get_node("GamepadBoardNav")
	var landed: String = nav._element
	await _pad(v, JOY_BUTTON_A)
	await v.wait(0.3)
	var d_stayed: bool = nav._element == landed and asks.view.picked.size() == 1
	v.note("D landed=%s after A cursor=%s picked=%s" % [landed, nav._element, asks.view.picked])
	v.shot("d1_pad_one_pick")
	for _i in range(6):
		await _pad(v, JOY_BUTTON_DPAD_LEFT) # the top board is mirrored: left walks Zone 2 -> 3 -> 4
		await v.wait(0.15)
		var entry: Dictionary = nav._resolve(nav._element)
		if entry.get("kind", "") == "zone" and int(entry.get("pid", -1)) == 1 \
				and int(entry["idx"]) in [1, 3, 5] and int(entry["idx"]) not in asks.view.picked:
			break
	await _pad(v, JOY_BUTTON_A)
	await v.wait(0.3)
	v.note("D cursor=%s picked=%s confirm_disabled=%s" % [nav._element, asks.view.picked, confirm.disabled])
	v.shot("d2_pad_two_picks")
	await _pad(v, JOY_BUTTON_X)
	await v.wait(0.5)
	v.note("D answered %s open=%s" % [answers, asks.is_open()])
	if not d_stayed or answers.size() != 4 or (answers[3] as Array).size() != 2 or asks.is_open():
		v.note("FAIL D: the controller did not pick two zones and confirm")


## Asks seat 0 to pick `count` of seat 1's Zones 2, 4 and 6 (not awaited).
func _ask(v: Node, answers: Array, prompt: String, count: int, up_to: bool, constraints: Dictionary) -> void:
	var valid: Array[int] = [1, 3, 5]
	var ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		var chosen: Array[int] = await v.tm.player_input.select_zones(0, 1, valid, count, up_to, prompt, constraints)
		answers.append(chosen)
	ask.call()


## The zones (0-based) glowing on `pboard`.
func _lit(pboard: Control) -> Array[int]:
	var lit: Array[int] = []
	for i in range(pboard.zone_slots.size()):
		var slot: Slot = pboard.zone_slots[i]
		if slot and slot.is_highlighted:
			lit.append(i)
	return lit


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
