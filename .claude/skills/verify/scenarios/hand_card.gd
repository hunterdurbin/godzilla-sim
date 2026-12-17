extends RefCounted
## The hand card prompt (HandCardAsk, a BoardAsks ask;
## hunterdurbin/godzilla-sim-issue-tracker#259) on the real board, seat 0's
## main phase, two battle cards added to seat 0's hand and offered:
##   A  the prompt makes only the two cards selectable and shows its text;
##      a mouse click on the second answers its hand index and the
##      hand leaves selection mode;
##   B  a skippable prompt shows Confirm as Skip; Esc skips it (-1) and the
##      button is Confirm again;
##   C  the same prompt answered with the controller: the cursor lands on an
##      offered card and A answers it.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/hand_card.gd <shots>

const BATTLE := "EBP01-016"


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	await _until_main(v, 0)
	var first: Dictionary = v.ed.mint_card(BATTLE)
	var second: Dictionary = v.ed.mint_card(BATTLE)
	v.ed.add_to_hand(0, first)
	v.ed.add_to_hand(0, second)
	await v.wait(0.5)
	var asks: BoardAsks = v.board.asks
	var confirm: Button = v.board.btn_confirm
	var hand: CardManager = v.board.hand_for(0)
	var valid: Array[int] = [_logical(v, first["id"]), _logical(v, second["id"])]
	v.note("offering hand indices %s of %d" % [valid, v.gs.players[0].hand.size()])

	# --- A: mouse ---
	var answers: Array[int] = []
	_ask(v, answers, valid, "Choose a battle card", false)
	await v.wait(0.5)
	var selectable := _selectable_ids(hand)
	v.note("A open=%s view=%s selectable=%s" % [asks.is_open(&"hand_card_selection"), asks.view, selectable])
	v.shot("a1_hand_prompt")
	if selectable.size() != 2 or first["id"] not in selectable or second["id"] not in selectable:
		v.note("FAIL the prompt did not make exactly the two offered cards selectable")
		return
	_click(v, _card(hand, second["id"]).get_global_rect().get_center())
	await v.wait(0.5)
	v.note("A answered %s open=%s selection_mode=%s" % [answers, asks.is_open(), hand.selection_mode])
	v.shot("a2_answered")
	if answers != [valid[1]] or asks.is_open() or hand.selection_mode:
		v.note("FAIL the click on the second card did not answer %d" % valid[1])
		return

	# --- B: skip with Esc ---
	_ask(v, answers, valid, "Choose a battle card (optional)", true)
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
		v.note("FAIL Esc did not skip the hand card prompt, or Skip stayed on the button")
		return

	# --- C: controller ---
	_ask(v, answers, valid, "Choose a battle card", false)
	await v.wait(0.2)
	await _pad(v, JOY_BUTTON_DPAD_LEFT) # wakes the pad: the cursor lands on an offered card
	await v.wait(0.4)
	var nav: Node = v.board.get_node("GamepadBoardNav")
	v.note("C cursor=%s mode=%s" % [nav._element, nav._mode])
	v.shot("c1_pad_landing")
	await _pad(v, JOY_BUTTON_A)
	await v.wait(0.5)
	v.note("C answered %s open=%s" % [answers, asks.is_open()])
	v.shot("c2_pad_answered")
	if answers.size() != 3 or answers[2] not in valid or asks.is_open():
		v.note("FAIL A on the landing card did not answer")


## Asks seat 0 to pick one of `valid` (hand indices) from its hand (not
## awaited).
func _ask(v: Node, answers: Array[int], valid: Array[int], prompt: String, allow_skip: bool) -> void:
	var ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		var chosen: int = await v.tm.player_input.select_hand_card(0, valid, prompt, allow_skip)
		answers.append(chosen)
	ask.call()


func _logical(v: Node, card_id: String) -> int:
	var cards: Array = v.gs.players[0].hand
	for i in range(cards.size()):
		if cards[i].get("id", "") == card_id:
			return i
	return -1


func _card(hand: CardManager, card_id: String) -> Control:
	for card: Control in hand.managed_cards:
		if "card_data" in card and card.card_data.get("id", "") == card_id:
			return card
	return null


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
