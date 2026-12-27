extends Node

## A hand card can be dragged to play it only while clicking one could play
## it: while the board waits for this seat's action
## (ActionOffers.awaits_action,
## hunterdurbin/godzilla-sim-issue-tracker#367). Boots a real solo GameBoard
## and drags a monster card onto the rage display with real mouse events:
##   - at a phase step's confirmation ("Draw 1 card(s)"), while the action
##     buttons are locked with no ask open (an ability resolving), and after
##     the game ended: no play drag starts, nothing lights, the drop plays
##     nothing and locks nothing, and the card still drags in the fan;
##   - picked up before the buttons locked and dropped after: not played;
##   - while the board waits for an action, and again as soon as that action
##     resolved: the drop gains rage.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> PlayDragGateTest
## Done = PLAY_DRAG_GATE_PASS (exit 0).

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const MONSTER_ID := "ESD01-001"

var _board: Node
var _tm: TurnManager
var _ed: BoardEditor
var _failed: bool = false
var _settings: Dictionary = {} # SettingsOverride snapshot


func _ready() -> void:
	_settings = SettingsOverride.enter_memory_only()
	GameSettings.use_mobile_layout = false
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	await get_tree().process_frame
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(_board)
	await _tick(30)
	_tm = _board.session.turn_manager
	_ed = BoardEditor.new(_tm)
	_check(await _until_awaiting_action(), "the solo game never reached an action")
	if not _failed:
		await _run()
	if not _failed:
		print("PLAY_DRAG_GATE_PASS")
	SettingsOverride.restore(_settings)
	_ed = null
	_tm = null
	_board.queue_free()
	await _tick(3)
	AppQuit.quit(get_tree(), 1 if _failed else 0)


func _run() -> void:
	# Each card is dealt before the lock: a hand change while the engine
	# awaits an action offers the buttons again.
	var card := await _stage()
	# The step's own request, routed as the engine's (MatchHost).
	_board.turn_tracker.player_settings[0]["auto_draw"] = false
	(_tm.player_input as SignalPlayerInput).confirmation_requested.emit(0, "Draw 1 card(s)", "auto_draw")
	_check(_board.awaiting_confirmation, "fixture: the confirmation did not show")
	await _refused_drag(card, "at a confirmation")
	_check(_board.awaiting_confirmation and not _board.btn_confirm.disabled,
			"the confirmation cannot be answered after the drop")
	_board.close_advance_confirmation()

	_board.action_offers.disable_action_buttons()
	await _refused_drag(card, "with the buttons locked")

	_board.action_offers.restore_action_buttons()
	var card_id: String = card.card_data["id"]
	var from := await _press(card)
	_check(_board.play_drag.current != null, "no play drag while the board waits for an action")
	_board.action_offers.disable_action_buttons()
	await _drop(from)
	_check(_in_hand(card_id) and not _board.action_pending, "a drop after the buttons locked was played")

	_board.action_offers.restore_action_buttons()
	for play: String in ["the first", "the next"]:
		card = await _stage()
		card_id = card.card_data["id"]
		var rage: int = _tm.game_state.players[0].rage
		await _drop(await _press(card))
		_check(await _until_awaiting_action(), "%s dragged play never resolved" % play)
		_check(not _in_hand(card_id) and _tm.game_state.players[0].rage > rage,
				"%s legal drag gained no rage" % play)

	card = await _stage()
	_board.end_game.concede(0)
	await _tick(5)
	_check(_tm.is_game_over, "fixture: the game did not end")
	_board.end_game_panel.visible = false # It covers the hand; the board under it stays locked
	await _refused_drag(card, "after the game ended")


## A drag of `card` onto the rage display that must only move it in the fan.
func _refused_drag(card: Control, when: String) -> void:
	var card_id: String = card.card_data["id"]
	await _tick(40) # An earlier drop's return to the fan settles
	var from := await _press(card)
	_check(_board.play_drag.current == null, "%s: a play drag started" % when)
	_check(_board.hand_for(0).dragged_card == card, "%s: the card does not drag in the fan" % when)
	for slot: Slot in _board.board_for(0).zone_slots:
		_check(not slot.is_highlighted, "%s: a zone lit" % when)
	await _drop(from)
	_check(_in_hand(card_id), "%s: the drop played the card" % when)
	_check(not _board.action_pending, "%s: the drop left an action pending" % when)


func _check(ok: bool, what: String) -> void:
	if ok:
		return
	_failed = true
	print("PLAY_DRAG_GATE_FAIL: " + what)


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _until_awaiting_action() -> bool:
	for _i in range(120):
		if _tm.flow_state == TurnManager.FlowState.AWAITING_ACTION and not _board.action_pending:
			return true
		if _board.awaiting_confirmation:
			_board.btn_confirm.pressed.emit()
		await _tick(5)
	return false


## A fresh monster card in player 0's hand, settled in the fan.
func _stage() -> Control:
	var data := _ed.mint_card(MONSTER_ID)
	_ed.add_to_hand(0, data)
	await _tick(40)
	for card: Control in _board.hand_for(0).managed_cards:
		if card.card_data.get("id", "") == data["id"]:
			return card
	return null


func _in_hand(card_id: String) -> bool:
	return _tm.game_state.players[0].hand.any(func(c: Dictionary) -> bool: return c["id"] == card_id)


func _mouse_event(ev: InputEventMouse, at: Vector2, held: bool) -> void:
	ev.position = get_viewport().get_final_transform() * at
	ev.global_position = ev.position
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(ev)
	await _tick(2)


## Presses the left button on `card`'s left edge, which the next fan card
## does not cover. Returns the pressed point.
func _press(card: Control) -> Vector2:
	var spot := card.size * Vector2(0.12, 0.3)
	await _mouse_event(InputEventMouseMotion.new(), card.get_global_transform() * spot, false)
	var at: Vector2 = card.get_global_transform() * spot
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	await _mouse_event(press, at, true)
	return at


## Moves the held pointer to the rage display and releases it there.
func _drop(from: Vector2) -> void:
	var to: Vector2 = _board.board_for(0).rage_display.get_global_rect().get_center()
	for step in range(1, 7):
		await _mouse_event(InputEventMouseMotion.new(), from.lerp(to, step / 6.0), true)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	await _mouse_event(release, to, false)
	await _tick(2)
