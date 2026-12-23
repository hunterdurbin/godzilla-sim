extends Node

## The player chooses the strategy zone a strategy card goes to (rule
## 10.5.2.1.3, hunterdurbin/godzilla-sim-issue-tracker#189). Boots a real
## solo GameBoard, records the BoardIntents its BoardInputRouter sees, and
## plays a strategy card by each input path:
##   - mouse: Play Strategy, the hand card, then a click on strategy slot 2;
##   - one free slot: the card goes there without a slot step;
##   - drag: real mouse events drop the card on strategy slot 2 (the drop
##     reads the release event's point, hunterdurbin/godzilla-sim-issue-tracker#181);
##   - controller: A on the hand card, A on the cursor's strategy slot.
## Each path must put the card in the slot picked and show its intents.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> StrategyZoneChoiceTest
## Done = STRATEGY_ZONE_CHOICE_PASS (exit 0).

const STRATEGY_ID := "ESD01-013" # rank 4, continuous: stays in its zone

## Records every intent the router asks about, and allows it.
class RecordingPolicy extends IntentPolicy:
	var trace: Array[String] = []

	func allows(intent: BoardIntent) -> bool:
		if intent.source == BoardIntent.PROBE:
			return true # An offer probe (hunterdurbin/godzilla-sim-issue-tracker#184), not input
		var parts: Array[String] = [BoardIntent.Kind.keys()[intent.kind], "seat=%d" % intent.seat]
		if intent.action >= 0:
			parts.append("action=%s" % CardEnums.ActionType.keys()[intent.action])
		if not intent.card_id.is_empty():
			parts.append("card=%s" % CardUtils.base_id({"id": intent.card_id}))
		if intent.board_pid >= 0:
			parts.append("board=%d" % intent.board_pid)
		if intent.strategy_idx >= 0:
			parts.append("strategy=%d" % intent.strategy_idx)
		if intent.prompt != &"":
			parts.append("prompt=%s" % intent.prompt)
		parts.append("source=%s" % intent.source)
		trace.append(" ".join(parts))
		return true


var _board: Node
var _sel: SelectionController
var _nav: GamepadBoardNav
var _tm: TurnManager
var _ed: BoardEditor
var _policy := RecordingPolicy.new()
var _mobile_before: bool
var _saves_disabled_before: bool = false


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _tap(action: StringName) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	Input.parse_input_event(ev)
	await _tick(2)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
	await _tick(1)


func _fail(msg: String) -> void:
	push_error("STRATEGY_ZONE_CHOICE_FAIL: " + msg)
	print("STRATEGY_ZONE_CHOICE_FAIL: " + msg)
	print("trace so far:\n  " + "\n  ".join(_policy.trace))
	_finish(1)


## Free the board (TurnManager teardown runs in its exit) before quitting.
func _finish(code: int) -> void:
	GameSettings.use_mobile_layout = _mobile_before
	GameSettings.saves_disabled = _saves_disabled_before
	_ed = null
	_tm = null
	if is_instance_valid(_board):
		_board.queue_free()
		await _tick(3)
	get_tree().quit(code)


func _until_awaiting_action() -> bool:
	for _i in range(120):
		if _tm.flow_state == TurnManager.FlowState.AWAITING_ACTION and not _board._action_pending:
			return true
		if _board._awaiting_confirmation:
			_board.btn_confirm.pressed.emit()
		await _tick(5)
	return false


## A fresh strategy card in player 0's hand; both strategy zones emptied.
func _stage() -> Control:
	for slot in range(2):
		if not _tm.game_state.players[0].strategy_zones[slot].is_empty():
			_ed.clear_strategy(0, slot)
	var card := _ed.mint_card(STRATEGY_ID)
	_ed.add_to_hand(0, card)
	await _tick(3)
	for c: Control in _board.hand_for(0).managed_cards:
		if c.card_data.get("id", "") == card["id"]:
			return c
	return null


func _mouse_event(ev: InputEventMouse, at: Vector2, held: bool) -> void:
	ev.position = get_viewport().get_final_transform() * at
	ev.global_position = ev.position
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(ev)
	await _tick(2)


## Point at `card`'s left edge (the next fan card does not cover it) and
## press the left button there. Returns the pressed point.
func _drag_press(card: Control) -> Vector2:
	var at: Vector2 = card.get_global_transform() * Vector2(card.size.x * 0.12, card.size.y * 0.3)
	await _mouse_event(InputEventMouseMotion.new(), at, false)
	at = card.get_global_transform() * Vector2(card.size.x * 0.12, card.size.y * 0.3)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	await _mouse_event(press, at, true)
	return at


## Move the held pointer from `from` to `target`'s centre, then release.
func _drag_drop(from: Vector2, target: Control) -> void:
	var to: Vector2 = target.get_global_rect().get_center()
	for step in range(1, 7):
		await _mouse_event(InputEventMouseMotion.new(), from.lerp(to, step / 6.0), true)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	await _mouse_event(release, to, false)
	await _tick(2)


func _zone_holds(slot: int, card_id: String) -> bool:
	return _tm.game_state.players[0].strategy_zones[slot].get("id", "") == card_id


## The trace since `from`, compared with `expected`; fails the run on a
## mismatch.
func _expect_trace(from: int, expected: Array[String], what: String) -> bool:
	var got: Array[String] = _policy.trace.slice(from)
	if got == expected:
		return true
	_fail("%s intents\n  expected:\n    %s\n  got:\n    %s" % [what,
			"\n    ".join(expected), "\n    ".join(got)])
	return false


func _ready() -> void:
	GamepadInput._map = GlyphDB.default_map()
	_mobile_before = GameSettings.use_mobile_layout
	_saves_disabled_before = GameSettings.saves_disabled
	# The layout override is in memory only: no save during the run may
	# persist it (hunterdurbin/godzilla-sim-issue-tracker#314).
	GameSettings.saves_disabled = true
	GameSettings.use_mobile_layout = false
	# Card flights Off (hunterdurbin/godzilla-sim-issue-tracker#239 row 6):
	# the driver acts as soon as the board offers, not after the queue.
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	await get_tree().process_frame
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(_board)
	await _tick(30)
	_tm = _board.session.turn_manager
	_sel = _board.get_node("SelectionController")
	_nav = _board.get_node("GamepadBoardNav")
	_ed = BoardEditor.new(_tm)
	if not await _until_awaiting_action():
		_fail("solo game never reached an action")
		return
	if _tm.game_state.current_player_id != 0:
		_fail("player 0 does not act first")
		return
	# Rank 4 strategy: player 0's monster in zone 5.
	_ed.set_monster_zone(0, 5)
	(_board.get_node("BoardInputRouter") as BoardInputRouter).policy = _policy
	var own_board: Control = _board.board_for(0)
	var opp_board: Control = _board.board_for(1)

	# --- Mouse: two free slots, so the player clicks one ---
	var card := await _stage()
	var card_id: String = card.card_data["id"]
	var mark := _policy.trace.size()
	_board.btn_play_strategy.pressed.emit()
	await _tick(2)
	_board.hand_for(0).card_selected.emit(card, _board.hand_for(0).managed_cards.find(card))
	await _tick(2)
	if not _board.asks.is_open(StrategySlotStage.KIND):
		_fail("picking the strategy card with two free slots did not ask for a slot")
		return
	if not (own_board.strategy_slots[0] as Slot).is_highlighted \
			or not (own_board.strategy_slots[1] as Slot).is_highlighted:
		_fail("the free strategy slots are not highlighted")
		return
	# The opponent's slot is no target.
	(opp_board.strategy_slots[1] as Slot).slot_clicked.emit(0, 1)
	await _tick(2)
	(own_board.strategy_slots[1] as Slot).slot_clicked.emit(0, 0)
	await _tick(2)
	if not _expect_trace(mark, [
		"BEGIN_ACTION seat=0 action=PLAY_STRATEGY source=action_button",
		"PICK_HAND_CARD seat=0 action=PLAY_STRATEGY card=%s source=hand_card" % STRATEGY_ID,
		"PICK_STRATEGY seat=0 board=0 strategy=1 prompt=play_strategy source=strategy_slot",
		"PLAY seat=0 action=PLAY_STRATEGY card=%s strategy=1 source=strategy_slot" % STRATEGY_ID,
	], "mouse"):
		return
	if not await _until_awaiting_action():
		_fail("the strategy play did not return to an action")
		return
	if not _zone_holds(1, card_id):
		_fail("the clicked strategy slot 2 does not hold the card")
		return

	# --- One free slot: no slot step ---
	var second := _ed.mint_card(STRATEGY_ID)
	_ed.add_to_hand(0, second)
	await _tick(3)
	var second_card: Control = null
	for c: Control in _board.hand_for(0).managed_cards:
		if c.card_data.get("id", "") == second["id"]:
			second_card = c
	mark = _policy.trace.size()
	_board.btn_play_strategy.pressed.emit()
	await _tick(2)
	_board.hand_for(0).card_selected.emit(second_card,
			_board.hand_for(0).managed_cards.find(second_card))
	await _tick(2)
	if not _expect_trace(mark, [
		"BEGIN_ACTION seat=0 action=PLAY_STRATEGY source=action_button",
		"PICK_HAND_CARD seat=0 action=PLAY_STRATEGY card=%s source=hand_card" % STRATEGY_ID,
		"PLAY seat=0 action=PLAY_STRATEGY card=%s strategy=0 source=hand_card" % STRATEGY_ID,
	], "one free slot"):
		return
	if not await _until_awaiting_action():
		_fail("the one-slot strategy play did not return to an action")
		return
	if not _zone_holds(0, second["id"]):
		_fail("the only free strategy slot does not hold the card")
		return

	# --- Drag: the card dropped on strategy slot 2 goes there ---
	card = await _stage()
	card_id = card.card_data["id"]
	mark = _policy.trace.size()
	var from: Vector2 = await _drag_press(card)
	await _drag_drop(from, own_board.strategy_slots[1])
	if not _expect_trace(mark, [
		"PICK_HAND_CARD seat=0 card=%s source=drag" % STRATEGY_ID,
		"PLAY seat=0 action=PLAY_STRATEGY card=%s strategy=1 source=drag" % STRATEGY_ID,
	], "drag"):
		return
	if not await _until_awaiting_action():
		_fail("the dragged strategy play did not return to an action")
		return
	if not _zone_holds(1, card_id):
		_fail("the strategy slot 2 the card was dropped on does not hold it")
		return

	# --- Controller: A on the hand card, A on the cursor's strategy slot ---
	card = await _stage()
	card_id = card.card_data["id"]
	# Release matters: GamepadInput edge-filters rebindable actions (#224), so an
	# unreleased A would swallow every later A.
	var joy := InputEventJoypadButton.new()
	joy.button_index = JOY_BUTTON_A
	joy.pressed = true
	Input.parse_input_event(joy)
	await _tick(2)
	var joy_up := InputEventJoypadButton.new()
	joy_up.button_index = JOY_BUTTON_A
	joy_up.pressed = false
	Input.parse_input_event(joy_up)
	await _tick(1)
	if not GamepadHelper.is_using_gamepad():
		_fail("joypad press did not enter gamepad mode")
		return
	mark = _policy.trace.size()
	_nav._enter_element("hand_%d" % _board.hand_for(0).managed_cards.find(card))
	await _tick(1)
	await _tap(&"pad_confirm")
	await _tick(3)
	if not _board.asks.is_open(StrategySlotStage.KIND):
		_fail("A on the strategy card did not ask for a slot")
		return
	_nav._enter_element("bot_strategy_1")
	await _tick(1)
	await _tap(&"pad_confirm")
	await _tick(2)
	# A in free browse begins the action with no button pressed (#182).
	if not _expect_trace(mark, [
		"BEGIN_ACTION seat=0 action=PLAY_STRATEGY source=pad",
		"PICK_HAND_CARD seat=0 action=PLAY_STRATEGY card=%s source=hand_card" % STRATEGY_ID,
		"PICK_STRATEGY seat=0 board=0 strategy=1 prompt=play_strategy source=strategy_slot",
		"PLAY seat=0 action=PLAY_STRATEGY card=%s strategy=1 source=strategy_slot" % STRATEGY_ID,
	], "controller"):
		return
	if not await _until_awaiting_action():
		_fail("the pad strategy play did not return to an action")
		return
	if not _zone_holds(1, card_id):
		_fail("the pad-picked strategy slot 2 does not hold the card")
		return

	print("STRATEGY_ZONE_CHOICE_PASS")
	_finish(0)
