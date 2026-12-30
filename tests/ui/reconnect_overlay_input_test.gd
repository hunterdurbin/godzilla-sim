extends Node

## Under the reconnect overlay the board takes no input: a prompt that is open
## when the link drops stays as its player left it
## (hunterdurbin/godzilla-sim-issue-tracker#412). On the real board, in both
## layouts, for a client whose link dropped and for a host whose opponent did.
##   - clicks over a lit zone, a choice, Confirm, a gallery's card; Esc; the
##     pad's A, Y, B and End Main; a press that began before the drop: no pick
##     changes and nothing is answered;
##   - Return to Menu takes its click with a lit zone right under it, and
##     the pad's A;
##   - a prompt that opens meanwhile takes no pad input either;
##   - an open chat field goes on taking keys; the mobile bar takes presses
##     too, over the overlay's buttons as well, and is drawn over it;
##   - with no overlay too, the mobile bar takes the presses on it, not the
##     prompt or the card zoom under it
##     (hunterdurbin/godzilla-sim-issue-tracker#451);
##   - what is held as the link drops ends with its release: the fingers on a
##     card zoom, a dragged hand card;
##   - a host's automatic steps go on;
##   - with the overlay gone the same clicks work again;
##   - the board can go with the overlay up, whatever holds the pad's focus.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> ReconnectOverlayInputTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const Kept := preload("res://tests/ui/kept_prompt_test.gd")

var _board: GameBoard
var _sync: MultiplayerSync
var _nav: Node
var _seat: int
var _pool: Array = []
var _answers: Kept.Answers
var _where: String
var _menu_presses: int = 0


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map()
	SettingsOverride.enter_memory_only()
	NetworkManager.mode = NetworkManager.Mode.SOLO
	await _tick(1)
	for mobile: bool in [false, true]:
		GameSettings.use_mobile_layout = mobile
		await _boot()
		assert(_board.mobile.is_mobile_layout == mobile, "fixture: the wrong layout")
		for side: NetworkManager.Mode in [NetworkManager.Mode.ONLINE_CLIENT, NetworkManager.Mode.ONLINE_HOST]:
			_where = "%s, mobile=%s" % [NetworkManager.Mode.keys()[side], mobile]
			await _check_pointer(side)
			await _check_esc(side)
			await _check_pad(side)
			await _check_opened_meanwhile(side)
			await _check_chat(side)
			await _check_zoom_fingers(side)
			await _check_hand_drag(side)
		if mobile:
			await _check_bar_over_prompts()
		await _check_auto_steps()
		await _check_board_goes()
	print("RECONNECT_OVERLAY_INPUT_TEST_PASS")
	AppQuit.quit(get_tree())


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _boot() -> void:
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(_board)
	await _tick(40)
	_sync = _board.get_node("GameSession/MultiplayerSync")
	_nav = _board.get_node("GamepadBoardNav")
	_seat = _board.session.table.viewer()
	var tm := _board.session.turn_manager
	for i in range(600):
		if tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			break
		if _board.awaiting_confirmation:
			_board.btn_confirm.pressed.emit()
		await _tick(1)
	assert(tm.flow_state == TurnManager.FlowState.AWAITING_ACTION, "fixture: no action awaited")
	_pool = StateCodec.cards_to_ids(tm.game_state.players[_seat].main_deck.slice(0, 5))
	_answers = Kept.Answers.new()
	_board.session.commands = _answers
	_board.reconnect._build_overlay()
	# Count the presses, don't leave the board.
	var menu := _board.reconnect._menu_btn
	menu.pressed.disconnect(_board.system_menu.on_main_menu_pressed)
	menu.pressed.connect(func() -> void: _menu_presses += 1)


func _zones(target: Array, count: int) -> void:
	_sync._rpc_zones_target_requested(_seat, JSON.stringify(target), count, false, "STR_GB_SELECT_ZONE")


func _one_zone() -> void:
	_sync._rpc_zone_target_requested(_seat, "[1,2,3]", "STR_GB_SELECT_ZONE", true)


func _choice() -> void:
	_sync._rpc_choice_requested('["a","b","c"]', "STR_GB_SELECT_ZONE")


func _gallery() -> void:
	var ids := JSON.stringify(_pool)
	_sync._rpc_card_select_requested(ids, ids, "STR_GB_SELECT_ZONE", 0, 2)


func _drop(side: NetworkManager.Mode) -> void:
	var reconnect := _board.reconnect
	NetworkManager.mode = side
	reconnect.attempting = true # no reconnect loop
	reconnect._on_opponent_disconnected(0)
	NetworkManager.mode = NetworkManager.Mode.SOLO
	assert(reconnect.is_overlay_active(), "fixture: no reconnect overlay")
	await _tick(3)


func _return() -> void:
	_board.reconnect.hide_overlay()
	await _tick(3)


func _press_mouse(at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.pressed = pressed
	event.position = at
	event.global_position = at
	get_viewport().push_input(event, true)
	await _tick(2)


func _click(at: Vector2) -> void:
	await _press_mouse(at, true)
	await _press_mouse(at, false)


func _press_key(key: Key, unicode: int = 0) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.unicode = unicode
		event.pressed = pressed
		get_viewport().push_input(event, true)
		await _tick(2)


func _press_pad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		Input.parse_input_event(event)
		await _tick(3)


func _zone_at(zone: int) -> Vector2:
	return _board.board_for(_seat).zone_drawn_rect(zone).get_center()


func _center(control: Control) -> Vector2:
	return control.get_global_rect().get_center()


## Nothing answered and the open prompt's picks as they were.
func _assert_untouched(picked: Array, what: String) -> void:
	assert(_answers.given.is_empty(), "%s answered %s: %s" % [what, _answers.given, _where])
	assert(_board.asks.view.picked == picked, "%s: picks %s, not %s: %s" % [what, _board.asks.view.picked, picked, _where])


func _check_pointer(side: NetworkManager.Mode) -> void:
	_zones([1, 2, 3], 2)
	await _tick(3)
	await _click(_zone_at(1))
	assert(_board.asks.view.picked == [1], "fixture: the click picked nothing: %s" % _where)
	await _drop(side)
	await _click(_zone_at(2))
	_assert_untouched([1], "a click on a lit zone")

	# Return to Menu, a lit zone right under it.
	var menu: Button = _board.reconnect._menu_btn
	var box: Control = menu.get_parent()
	var place := box.global_position
	box.global_position += _zone_at(2) - _center(menu)
	_menu_presses = 0
	await _click(_zone_at(2))
	box.global_position = place
	_assert_untouched([1], "a click on Return to Menu")
	assert(_menu_presses == 1, "Return to Menu got %d presses: %s" % [_menu_presses, _where])
	await _return()

	# Confirm: a click, and a press that began before the drop.
	await _click(_zone_at(2))
	assert(_board.asks.view.picked == [1, 2], "the board takes no clicks after the return: %s" % _where)
	await _drop(side)
	await _click(_center(_board.btn_confirm))
	_assert_untouched([1, 2], "a click on Confirm")
	await _return()
	var confirm := _center(_board.btn_confirm)
	if _board.btn_confirm.action_mode == BaseButton.ACTION_MODE_BUTTON_RELEASE: # the mobile one acts on the press
		await _press_mouse(confirm, true)
		await _drop(side)
		await _press_mouse(confirm, false)
		_assert_untouched([1, 2], "a press of Confirm that began before the drop")
		await _return()
	await _click(confirm)
	assert(_answers.given == [[1, 2]], "Confirm answered %s: %s" % [_answers.given, _where])

	_answers.given.clear()
	_one_zone()
	await _tick(3)
	await _drop(side)
	await _click(_zone_at(2))
	_assert_untouched([], "a click on a zone target")
	await _return()
	await _click(_zone_at(2))
	assert(_answers.given == [2], "the zone answered %s: %s" % [_answers.given, _where])

	_answers.given.clear()
	_choice()
	await _tick(3)
	var option := _center(_board.choice_panel.buttons[1])
	await _drop(side)
	await _click(option)
	_assert_untouched([], "a click on a choice")
	await _return()
	await _click(option)
	assert(_answers.given == [1], "the choice answered %s: %s" % [_answers.given, _where])

	_answers.given.clear()
	_gallery()
	await _tick(4)
	var overlay := _board.card_pool_select_overlay
	var card := _center(OverlayGridUtil.grid_cards(overlay._pool_grid)[0])
	await _drop(side)
	await _click(card)
	assert(overlay._selected.is_empty(), "a click picked a gallery card: %s" % _where)
	await _return()
	await _click(card)
	assert(overlay._selected.size() == 1, "the gallery takes no clicks after the return: %s" % _where)
	_board.card_pool_select_confirm.pressed.emit()
	await _tick(3)
	_answers.given.clear()


func _check_esc(side: NetworkManager.Mode) -> void:
	_one_zone()
	await _tick(3)
	await _drop(side)
	await _press_key(KEY_ESCAPE)
	_assert_untouched([], "Esc")
	assert(_board.asks.is_open(&"zone_target"), "Esc closed the prompt: %s" % _where)
	_board._leave_dialog.hide()
	await _return()
	await _press_key(KEY_ESCAPE)
	assert(_answers.given == [-1], "Esc answered %s: %s" % [_answers.given, _where])
	_answers.given.clear()

	_gallery()
	await _tick(4)
	await _drop(side)
	await _press_key(KEY_ESCAPE)
	assert(_answers.given.is_empty() and _board.card_pool_select_overlay.visible, "Esc skipped the gallery: %s" % _where)
	_board._leave_dialog.hide()
	await _return()
	_board.card_pool_select_overlay.try_skip()
	await _tick(3)
	_answers.given.clear()


func _check_pad(side: NetworkManager.Mode) -> void:
	await _press_pad(JOY_BUTTON_DPAD_DOWN)
	assert(GamepadHelper.is_using_gamepad(), "fixture: no gamepad mode")
	_one_zone()
	await _tick(3)
	_nav.place_cursor("bot_z2")
	await _tick(2)
	var cursor: String = _nav.snapshot().element
	await _drop(side)
	_menu_presses = 0
	await _press_pad(JOY_BUTTON_A)
	assert(_menu_presses == 1, "A pressed Return to Menu %d times: %s" % [_menu_presses, _where])
	for button: JoyButton in [JOY_BUTTON_Y, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_START, JOY_BUTTON_DPAD_UP,
			JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_A]:
		await _press_pad(button)
		_assert_untouched([], "pad button %d" % button)
		assert(not _board.card_zoom_overlay.visible, "pad button %d zoomed a card: %s" % [button, _where])
	_board._leave_dialog.hide()
	await _return()
	assert(_nav.snapshot().element == cursor, "the cursor went from %s to %s: %s" % [cursor, _nav.snapshot().element, _where])
	await _press_pad(JOY_BUTTON_A)
	assert(_answers.given.size() == 1, "A answered %s: %s" % [_answers.given, _where])
	_answers.given.clear()


## The host's engine goes on while the opponent is away, and may ask its player.
func _check_opened_meanwhile(side: NetworkManager.Mode) -> void:
	await _drop(side)
	_gallery()
	await _tick(4)
	_menu_presses = 0
	await _press_pad(JOY_BUTTON_A)
	var overlay := _board.card_pool_select_overlay
	assert(overlay._selected.is_empty(), "A picked in a gallery under the overlay: %s" % _where)
	assert(_menu_presses == 1, "Return to Menu lost the pad to a gallery: %s" % _where)
	await _return()
	await _press_pad(JOY_BUTTON_A)
	assert(overlay._selected.size() == 1, "the gallery has no pad focus after the return: %s" % _where)
	_board.card_pool_select_confirm.pressed.emit()
	await _tick(3)
	_answers.given.clear()


func _check_chat(side: NetworkManager.Mode) -> void:
	await _click(Vector2(2, 2)) # back to the pointer
	if _board.mobile.is_mobile_layout:
		await _check_mobile_chat_bar(side)
		return
	_board.chat_input.text = ""
	_board.chat_input.grab_focus()
	await _drop(side)
	await _press_key(KEY_H, "h".unicode_at(0))
	assert(_board.chat_input.text == "h", "the chat field has '%s': %s" % [_board.chat_input.text, _where])
	_board.chat_input.text = ""
	_board.chat_input.release_focus()
	await _return()


## The real bar, which build() leaves out where there is no on-screen keyboard.
func _check_mobile_chat_bar(side: NetworkManager.Mode) -> void:
	var chat := _board.mobile.chat_bar
	if chat._bar == null:
		chat._build_bar()
	chat.open()
	chat.set_process(false) # no keyboard to follow
	await _press_key(KEY_H, "h".unicode_at(0))
	assert(chat._field.text == "h", "fixture: the chat bar has '%s': %s" % [chat._field.text, _where])
	await _drop(side)
	var overlay := _board.reconnect.overlay
	assert(chat._bar.z_index > overlay.z_index, "the overlay (z %d) is drawn over the open chat bar (z %d): %s" % [
			overlay.z_index, chat._bar.z_index, _where])
	assert(overlay.z_index > _board.card_zoom_overlay.z_index, "the overlay's z ties with the card zoom's: %s" % _where)
	await _click(_center(chat._field))
	await _press_key(KEY_I, "i".unicode_at(0))
	assert(chat._field.text.length() == 2, "the open chat bar has '%s': %s" % [chat._field.text, _where])
	# Both of the overlay's buttons, under the strip in turn.
	_board.reconnect._claim_btn.visible = true
	await _tick(2)
	_menu_presses = 0
	for button: Button in [_board.reconnect._menu_btn, _board.reconnect._claim_btn]:
		await _click_bar_over(_center(button))
	assert(_menu_presses == 0, "a press on the chat bar pressed Return to Menu: %s" % _where)
	_board.reconnect._claim_btn.visible = false
	await _check_bar_after_pad()
	await _click(Vector2(640, 60))
	assert(not chat._bar.visible, "a press beside the chat bar left it open: %s" % _where)
	await _return()


## The first tap on a bar the controller opened, over Return to Menu.
func _check_bar_after_pad() -> void:
	await _tick(2) # the overlay lays its buttons out
	var warps := GamepadHelper._warp_allowed
	GamepadHelper._warp_allowed = false # as on a phone
	var chat := _board.mobile.chat_bar
	var at := _center(_board.reconnect._menu_btn)
	for touch: bool in [false, true]:
		chat._close()
		await _press_pad(JOY_BUTTON_DPAD_DOWN)
		assert(GamepadHelper.is_using_gamepad(), "fixture: no gamepad mode: %s" % _where)
		chat.open()
		chat.set_process(false)
		chat._field.text = "hello"
		chat._set_lift(get_viewport().get_visible_rect().end.y - at.y - MobileChatBar.BAR_HEIGHT / 2.0)
		await _tick(3)
		_menu_presses = 0
		await _press_mouse(at, true)
		if touch:
			await _touch(0, at, true)
		await _press_mouse(at, false)
		if touch:
			await _touch(0, at, false)
		assert(_menu_presses == 0, "the first tap on the chat bar pressed Return to Menu: %s" % _where)
		assert(chat._bar.visible and chat._field.has_focus() and chat._field.text == "hello",
				"the first tap on the chat bar closed it: %s" % _where)
	GamepadHelper._warp_allowed = warps


## Puts the open bar's strip over `at` and clicks there: the bar takes it.
func _click_bar_over(at: Vector2) -> void:
	var chat := _board.mobile.chat_bar
	chat._set_lift(get_viewport().get_visible_rect().end.y - at.y - MobileChatBar.BAR_HEIGHT / 2.0)
	await _tick(2)
	await _click(at)
	var taker := get_viewport().gui_get_hovered_control()
	assert(taker != null and (taker == chat._bar or chat._bar.is_ancestor_of(taker)),
			"%s takes the chat bar's press at %s: %s" % [taker, at, _where])
	assert(chat._bar.visible and chat._field.has_focus(), "a press on the chat bar at %s closed it: %s" % [at, _where])


## The bar over a lit zone, a choice, a gallery's card and a zoomed card.
func _check_bar_over_prompts() -> void:
	_where = "the bar over a prompt"
	var chat := _board.mobile.chat_bar
	chat.open()
	chat.set_process(false) # no keyboard to follow
	_zones([1, 2, 3], 2)
	await _tick(3)
	await _click_bar_over(_zone_at(2))
	_assert_untouched([], "a click on the bar over a lit zone")
	chat._close()
	await _click(_zone_at(2))
	assert(_board.asks.view.picked == [2], "the zone takes no click with the bar closed: %s" % _where)
	_board.btn_cancel.pressed.emit()
	await _tick(2)
	_answers.given.clear()

	_choice()
	await _tick(4)
	chat.open()
	chat.set_process(false)
	await _click_bar_over(_center(_board.choice_panel.buttons[1]))
	_assert_untouched([], "a click on the bar over a choice")
	_board.choice_panel.buttons[1].pressed.emit()
	await _tick(2)
	_answers.given.clear()

	_gallery()
	await _tick(4)
	var overlay := _board.card_pool_select_overlay
	await _click_bar_over(_center(OverlayGridUtil.grid_cards(overlay._pool_grid)[0]))
	assert(overlay._selected.is_empty(), "a click on the bar picked a gallery card under it")
	_board.card_pool_select_confirm.pressed.emit()
	await _tick(3)
	_answers.given.clear()

	_board.look.show_card_zoom(StateCodec.id_to_card(_pool[0]))
	await _tick(5)
	await _click_bar_over(get_viewport().get_visible_rect().get_center())
	await _touch(0, _center(chat._field), true)
	await _touch(0, _center(chat._field), false)
	assert(_board.card_zoom_overlay.visible, "a tap on the bar closed the zoomed card under it")
	chat._close()
	_board.look.cancel_zoom()
	await _tick(2)


func _touch(finger: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = at
	event.pressed = pressed
	get_viewport().push_input(event, true)
	await _tick(2)


## Fingers on a card zoom as the link drops, lifted under the overlay: the
## zoom is still there after the return, and one tap closes it.
func _check_zoom_fingers(side: NetworkManager.Mode) -> void:
	var zoom := _board.card_zoom_overlay
	var places: Array[Vector2] = [Vector2(300, 300), Vector2(500, 300)]
	for fingers: int in [1, 2]:
		_board.look.show_card_zoom(StateCodec.id_to_card(_pool[0]))
		await _tick(5)
		for finger in range(fingers):
			await _touch(finger, places[finger], true)
		await _drop(side)
		for finger in range(fingers):
			await _touch(finger, places[finger], false)
		await _return()
		assert(zoom.visible, "the zoom closed under the overlay: %s" % _where)
		await _touch(0, places[0], true)
		await _touch(0, places[0], false)
		assert(not zoom.visible, "a tap doesn't close the zoom, %d fingers were on it: %s" % [fingers, _where])


## A hand card held as the link drops goes back to its hand.
func _check_hand_drag(side: NetworkManager.Mode) -> void:
	await _click(Vector2(2, 2)) # back to the mouse
	var hand: CardManager = _board.board_for(_seat).hand_manager
	var count := hand.managed_cards.size()
	var card: Control = hand.managed_cards[0]
	await _press_mouse(_center(card), true)
	assert(card.is_dragging, "fixture: no card is dragged: %s" % _where)
	await _drop(side)
	await _press_mouse(_zone_at(2), false)
	await _return()
	assert(not card.is_dragging and hand.dragged_card == null and _board.play_drag.current == null,
			"the dragged card is still held: %s" % _where)
	assert(hand.managed_cards.size() == count, "the dragged card left the hand: %s" % _where)
	_assert_untouched([], "a drag's end")


## A host's match goes on: its automatic steps are no input.
func _check_auto_steps() -> void:
	await _drop(NetworkManager.Mode.ONLINE_HOST)
	var step := BoardIntent.confirm_advance(_seat, &"confirm_button")
	assert(not _board.input_router.submit(step), "a pressed step went through under the overlay")
	step.source = &"auto_skip"
	assert(_board.input_router.submit(step), "an automatic step was held under the overlay")
	await _return()


## The scene goes (the window closes) under the overlay: it leaves the tree
## ahead of the board's cursor, so it can't take the pad's focus back.
func _check_board_goes() -> void:
	var changes: Array[int] = [0]
	var count := func() -> void: changes[0] += 1
	await _drop(NetworkManager.Mode.ONLINE_CLIENT)
	GamepadHelper.context_stack_changed.connect(count)
	_board.queue_free()
	await _tick(5)
	GamepadHelper.context_stack_changed.disconnect(count)
	assert(changes[0] < 10, "the pad's focus changed hands %d times as the board went" % changes[0])
