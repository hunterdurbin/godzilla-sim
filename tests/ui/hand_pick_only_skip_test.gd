extends Node

## An optional pick from a hand in which no card fits
## (hunterdurbin/godzilla-sim-issue-tracker#441), on the desktop and the
## mobile layout: the prompt opens with no card selectable, a press on any
## hand card does nothing, and Skip lies on the screen, enabled, and answers
## by mouse (a tap on mobile), Escape and the controller's B and X.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> HandPickOnlySkipTest
## Done = HAND_PICK_ONLY_SKIP_PASS.

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const ScenarioDriver := preload("res://.claude/skills/verify/scenario_driver.gd")
const SOURCE := "EBP03-012"

var _settings: Dictionary = {} # SettingsOverride snapshot
var _board: GameBoard
var _failures: PackedStringArray = []
## The answers of the prompts opened so far: the card taken, {} for none.
var _answers: Array[Dictionary] = []


func _ready() -> void:
	GamepadInput._map = GlyphDB.default_map() # hermetic pad bindings
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	_settings = SettingsOverride.enter_memory_only()
	NetworkManager.mode = NetworkManager.Mode.SOLO
	for mobile: bool in [false, true]:
		GameSettings.use_mobile_layout = mobile
		await _check_board("mobile" if mobile else "desktop")
	SettingsOverride.restore(_settings)
	for failure in _failures:
		print("HAND_PICK_ONLY_SKIP_FAIL: ", failure)
	if _failures.is_empty():
		print("HAND_PICK_ONLY_SKIP_PASS")
	AppQuit.quit(get_tree())


func _check_board(layout: String) -> void:
	_board = ScenarioDriver.mount_board(self, false, 2)
	await _tick(40)
	_expect(_board.mobile.is_mobile_layout == (layout == "mobile"), "%s: the other layout is up" % layout)
	if not await _until_awaiting_action():
		_expect(false, "%s: the game never reached an action" % layout)
	else:
		for way: String in ["mouse", "escape", "pad B", "pad X"]:
			await _check_skip("%s, %s" % [layout, way], way)
	_board.queue_free()
	await _tick(5)


func _check_skip(what: String, way: String) -> void:
	var seat := _board.session.match.current_seat()
	var hand: CardManager = _board.hand_for(seat)
	var held: Array = _hand_ids(seat)
	_answers.clear()
	_ask(seat) # not awaited: the prompt waits
	await _tick(6)
	_expect(_board.asks.is_open(HandCardAsk.KIND), "%s: the prompt did not open" % what)
	if not _board.asks.is_open(HandCardAsk.KIND):
		return
	_expect(_board.asks.view.offered.is_empty(), "%s: cards on offer: %s" % [what, _board.asks.view.offered])
	_expect(_board.action_prompt_panel.visible and not _board.card_select_prompt.text.is_empty(),
			"%s: no prompt text" % what)
	_expect(not hand.managed_cards.is_empty(), "%s: no hand card on screen" % what)

	for card: Control in hand.managed_cards:
		_expect(not card.is_selectable, "%s: %s is selectable" % [what, card.card_data["id"]])
		# Its top left: the next card of the fan and the screen's edge hide the rest.
		var at: Vector2 = card.get_global_transform() * Vector2(card.size.x * 0.12, card.size.y * 0.08)
		await _click(at)
		var under := get_viewport().gui_get_hovered_control()
		_expect(under != null and (under == card or card.is_ancestor_of(under)), "%s: the press at %s found %s" % [
				what, at, under])
	_expect(_answers.is_empty() and _board.asks.is_open(HandCardAsk.KIND), "%s: a press on a hand card answered" % what)
	_expect(_hand_ids(seat) == held, "%s: a press on a hand card changed the hand" % what)

	var skip: Button = _board.btn_confirm
	_expect(skip.is_visible_in_tree() and not skip.disabled, "%s: Skip cannot be pressed" % what)
	_expect(_board.layout.confirm_text == tr("STR_GB_SKIP"), "%s: the button says '%s'" % [
			what, _board.layout.confirm_text])
	_expect(get_viewport().get_visible_rect().encloses(skip.get_global_rect()), "%s: Skip is at %s" % [
			what, skip.get_global_rect()])
	match way:
		"mouse":
			await _click(skip.get_global_rect().get_center())
		"escape":
			await _press(_key.bind(KEY_ESCAPE))
		"pad B":
			await _press(_pad.bind(JOY_BUTTON_B))
		"pad X":
			# A has no card to take; X is the button Skip's glyph shows.
			await _press(_pad.bind(JOY_BUTTON_A))
			_expect(_answers.is_empty(), "%s: A answered" % what)
			await _press(_pad.bind(JOY_BUTTON_X))
	await _tick(4)
	_expect(_answers == ([{}] as Array[Dictionary]), "%s: answered %s" % [what, _answers])
	_expect(not _board.asks.is_open() and not hand.selection_mode, "%s: the prompt is still open" % what)
	_expect(_hand_ids(seat) == held, "%s: the hand changed" % what)


## The hand prompt of a resolving ability, with no card that fits.
func _ask(seat: int) -> void:
	var handler: EffectHandler = _board.session.effect_handler
	await handler.check_timing.run_effect(seat, CardData.get_card_by_id(SOURCE), func() -> void:
		_answers.append(await handler.choose_hand_card(seat, func(_card: Dictionary) -> bool: return false,
				"STR_EFF_EBP03_012_PROMPT", true)))


func _hand_ids(seat: int) -> Array:
	return _board.session.game_state.players[seat].hand.map(func(card: Dictionary) -> String: return card["id"])


func _until_awaiting_action() -> bool:
	for _i in range(120):
		if _board.session.turn_manager.flow_state == TurnManager.FlowState.AWAITING_ACTION \
				and not _board.action_pending:
			return true
		if _board.awaiting_confirmation:
			_board.btn_confirm.pressed.emit()
		await _tick(5)
	return false


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _expect(ok: bool, failure: String) -> void:
	if not ok:
		_failures.append(failure)


func _click(at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	_place(motion, at)
	Input.parse_input_event(motion)
	await _tick(2)
	await _press(func(pressed: bool) -> InputEvent:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		ev.pressed = pressed
		_place(ev, at)
		return ev)


func _place(ev: InputEventMouse, at: Vector2) -> void:
	ev.position = get_viewport().get_final_transform() * at
	ev.global_position = ev.position


## Sends `event` (Callable(pressed) -> InputEvent) pressed, then released.
func _press(event: Callable) -> void:
	for pressed: bool in [true, false]:
		Input.parse_input_event(event.call(pressed))
		await _tick(2)


func _key(pressed: bool, code: Key) -> InputEvent:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	return ev


func _pad(pressed: bool, button: JoyButton) -> InputEvent:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.pressed = pressed
	return ev
