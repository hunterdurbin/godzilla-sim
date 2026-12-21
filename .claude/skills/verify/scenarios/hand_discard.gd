extends RefCounted
## The hand discard prompt (HandDiscardAsk, a BoardAsks ask;
## hunterdurbin/godzilla-sim-issue-tracker#259) on the real board, seat 0's
## main phase:
## (B runs first: the leave dialog A's Esc opens holds the pad's input.)
##   A  discard 2 by mouse: every hand card selectable; a click picks (red
##      tint), Confirm stays disabled below the count, a second click on a
##      pick unpicks it, Esc leaves the prompt open (it falls through to the
##      leave dialog, as before the ask), two picks + Confirm answers their
##      hand indices in pick order and the hand leaves selection mode;
##   B  discard 1 with the controller: the cursor lands on a hand card, A
##      picks it and the cursor stays put, B leaves the prompt open, X (End
##      Main / Confirm) answers it.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/hand_discard.gd <shots>


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	await _until_main(v, 0)
	await v.wait(0.5)
	var asks: BoardAsks = v.board.asks
	var confirm: Button = v.board.btn_confirm
	var hand: CardManager = v.board.hand_for(0)
	v.note("hand of %d" % v.gs.players[0].hand.size())

	# --- B: controller ---
	var answers: Array = []
	_ask(v, answers, 1)
	await v.wait(0.3)
	await _pad(v, JOY_BUTTON_DPAD_LEFT) # wakes the pad: the cursor lands on a hand card
	await v.wait(0.4)
	var nav: Node = v.board.get_node("GamepadBoardNav")
	var landed: String = nav._element
	v.note("B landed=%s mode=%s" % [landed, nav._mode])
	v.shot("b1_pad_landing")
	await _pad(v, JOY_BUTTON_A)
	await v.wait(0.3)
	var b_stayed: bool = nav._element == landed and asks.view.picked.size() == 1 and not confirm.disabled
	v.note("B after A cursor=%s picked=%s confirm_disabled=%s" % [nav._element, asks.view.picked, confirm.disabled])
	v.shot("b2_pad_pick")
	await _pad(v, JOY_BUTTON_B)
	await v.wait(0.3)
	var b_kept: bool = asks.is_open(HandDiscardAsk.KIND) and asks.view.picked.size() == 1
	v.note("B after B open=%s picked=%s" % [asks.is_open(HandDiscardAsk.KIND), asks.view.picked])
	await _pad(v, JOY_BUTTON_X)
	await v.wait(0.5)
	v.note("B answered %s open=%s" % [answers, asks.is_open()])
	v.shot("b3_pad_answered")
	if not landed.begins_with("hand_") or not b_stayed or not b_kept or answers.size() != 1 \
			or (answers[0] as Array).size() != 1 or asks.is_open():
		v.note("FAIL B: the controller did not pick and confirm one card")
		return
	await v.wait(0.8)

	# --- A: mouse ---
	_ask(v, answers, 2)
	await v.wait(0.5)
	var selectable := _selectable_ids(hand)
	v.note("A open=%s view=%s selectable=%d/%d prompt=%s confirm_disabled=%s" % [
			asks.is_open(HandDiscardAsk.KIND), asks.view, selectable.size(), hand.managed_cards.size(),
			_prompt(v), confirm.disabled])
	v.shot("a1_discard_prompt")
	if selectable.size() != hand.managed_cards.size() or not confirm.disabled:
		v.note("FAIL A: every card should be selectable and Confirm disabled")
		return
	var first: Control = hand.managed_cards[0]
	var second: Control = hand.managed_cards[2]
	_click(v, _grip(first))
	await v.wait(0.3)
	var one_pick: bool = asks.view.picked == [0] and confirm.disabled and first.modulate != Color.WHITE
	v.note("A one pick=%s prompt=%s confirm_disabled=%s tint=%s" % [asks.view.picked, _prompt(v),
			confirm.disabled, first.modulate])
	v.shot("a2_one_pick")
	_click(v, _grip(second))
	await v.wait(0.3)
	var two_picks: bool = asks.view.picked == [0, 2] and not confirm.disabled
	v.note("A two picks=%s prompt=%s confirm_disabled=%s" % [asks.view.picked, _prompt(v), confirm.disabled])
	v.shot("a3_two_picks")
	_click(v, _grip(first)) # unpick
	await v.wait(0.3)
	var unpicked: bool = asks.view.picked == [2] and confirm.disabled and first.modulate == Color.WHITE
	v.note("A after unpick=%s prompt=%s confirm_disabled=%s" % [asks.view.picked, _prompt(v), confirm.disabled])
	v.shot("a4_unpicked")
	_key(v, KEY_ESCAPE)
	await v.wait(0.4)
	var leave_shown: bool = v.board._leave_dialog.visible
	var esc_kept: bool = asks.is_open(HandDiscardAsk.KIND) and asks.view.picked == [2]
	v.note("A after Esc open=%s picked=%s leave_dialog=%s" % [asks.is_open(HandDiscardAsk.KIND),
			asks.view.picked, leave_shown])
	v.shot("a5_after_esc")
	v.board._leave_dialog.hide()
	await v.wait(0.2)
	_click(v, _grip(first))
	await v.wait(0.3)
	var expected: Array[int] = [_logical(v, _id(second)), _logical(v, _id(first))]
	_click(v, confirm.get_global_rect().get_center())
	await v.wait(0.5)
	v.note("A answered %s (expected %s) open=%s selection_mode=%s tint=%s" % [answers, expected,
			asks.is_open(), hand.selection_mode, second.modulate if is_instance_valid(second) else "freed"])
	v.shot("a6_answered")
	if not (one_pick and two_picks and unpicked and esc_kept) or answers.size() != 2 \
			or str(answers[1]) != str(expected) or asks.is_open() or hand.selection_mode:
		v.note("FAIL A: the mouse toggles / Esc / Confirm did not behave")

## Asks seat 0 to discard `count` cards (not awaited).
func _ask(v: Node, answers: Array, count: int) -> void:
	var ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		var chosen: Array[int] = await v.tm.player_input.choose_hand_discards(0, count, v.gs.players[0].hand.size())
		answers.append(chosen)
	ask.call()


func _prompt(v: Node) -> String:
	return v.board.card_select_prompt.text.replace("\n", " / ")


func _id(card: Control) -> String:
	return card.card_data.get("id", "")


func _logical(v: Node, card_id: String) -> int:
	var cards: Array = v.gs.players[0].hand
	for i in range(cards.size()):
		if cards[i].get("id", "") == card_id:
			return i
	return -1


## A point on `card`'s own top-left part (a fanned hand card's right part
## lies under its neighbour).
func _grip(card: Control) -> Vector2:
	return card.get_global_transform() * Vector2(card.size.x * 0.12, card.size.y * 0.3)


func _selectable_ids(hand: CardManager) -> Array[String]:
	var ids: Array[String] = []
	for card: Control in hand.managed_cards:
		if "is_selectable" in card and card.is_selectable:
			ids.append(card.card_data.get("id", ""))
	return ids


func _until_main(v: Node, seat: int) -> void:
	for _i in range(160):
		if v.gs.current_player_id == seat and v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			return
		v.close_overlays()
		if v.board.btn_confirm.visible and not v.board.btn_confirm.disabled:
			v.board.btn_confirm.pressed.emit()
		await v.wait(0.25)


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
