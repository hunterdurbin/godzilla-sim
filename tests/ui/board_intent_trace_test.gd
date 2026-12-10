extends Node

## Board intent-trace golden (ADR 0009, hunterdurbin/godzilla-sim-issue-tracker#178).
## Boots a real solo GameBoard, installs a recording IntentPolicy on its
## BoardInputRouter and drives real input paths — action button + hand card,
## the controller cursor, zone-slot clicks, the choice panel, the step
## confirmation — then compares the recorded BoardIntents with a golden
## trace. Every game action the board takes must show up here: a send that
## bypasses the router leaves a hole in the trace.
##
## Card ids are written as base ids (instance ids are minted per run).
## Later router tickets (R3..R8) extend the golden with staging intents and
## the pad/drag/overlay paths.
##
## Run:
##   godot --headless --quit-after 3000 res://tests/ui/BoardIntentTraceTest.tscn
## Done = BOARD_INTENT_TRACE_PASS (exit 0).

## Records every intent the router asks about, and allows it.
class RecordingPolicy extends IntentPolicy:
	var trace: Array[String] = []

	func allows(intent: BoardIntent) -> bool:
		trace.append(RecordingPolicy.line(intent))
		return true

	## One golden line: the kind, then only the fields the intent sets.
	static func line(intent: BoardIntent) -> String:
		var parts: Array[String] = [BoardIntent.Kind.keys()[intent.kind], "seat=%d" % intent.seat]
		if intent.action >= 0:
			parts.append("action=%s" % CardEnums.ActionType.keys()[intent.action])
		if not intent.card_id.is_empty():
			parts.append("card=%s" % CardUtils.base_id({"id": intent.card_id}))
		if intent.zone >= 0:
			parts.append("zone=%d" % intent.zone)
		if intent.board_pid >= 0:
			parts.append("board=%d" % intent.board_pid)
		if intent.strategy_idx >= 0:
			parts.append("strategy=%d" % intent.strategy_idx)
		if intent.prompt != &"":
			parts.append("prompt=%s" % intent.prompt)
		if intent.value != null:
			parts.append("value=%s" % _value_str(intent.value))
		parts.append("source=%s" % intent.source)
		return " ".join(parts)


	static func _value_str(value: Variant) -> String:
		if value is Array:
			var out: Array[String] = []
			for v in value:
				out.append(CardUtils.base_id({"id": v}) if v is String else str(v))
			return "[%s]" % ",".join(out)
		return str(value)


var _board: Node
var _sel: SelectionController
var _nav: GamepadBoardNav
var _tm: TurnManager
var _ed: BoardEditor
var _policy := RecordingPolicy.new()
var _mobile_before: bool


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
	push_error("BOARD_INTENT_TRACE_FAIL: " + msg)
	print("BOARD_INTENT_TRACE_FAIL: " + msg)
	print("trace so far:\n  " + "\n  ".join(_policy.trace))
	_finish(1)


## Free the board (TurnManager teardown runs in its exit) before quitting.
func _finish(code: int) -> void:
	GameSettings.use_mobile_layout = _mobile_before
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


## The staged card's visual index in player 0's hand fan.
func _hand_visual(card_id: String) -> int:
	var cards: Array = _board.player1_hand.managed_cards
	for i in range(cards.size()):
		if cards[i].card_data.get("id", "") == card_id:
			return i
	return -1


func _stage(base_id: String) -> String:
	var card := _ed.mint_card(base_id)
	_ed.add_to_hand(0, card)
	await _tick(3)
	return card["id"]


func _ready() -> void:
	GamepadInput._map = GlyphDB.default_map()
	_mobile_before = GameSettings.use_mobile_layout
	GameSettings.use_mobile_layout = false
	await get_tree().process_frame
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	get_tree().root.add_child(_board)
	await _tick(30)
	_tm = _board.turn_manager
	_sel = _board.get_node("SelectionController")
	_nav = _board.get_node("GamepadBoardNav")
	_ed = BoardEditor.new(_tm)
	var router: BoardInputRouter = _board.get_node_or_null("BoardInputRouter")
	if router == null:
		_fail("GameBoard has no BoardInputRouter module")
		return
	if not await _until_awaiting_action():
		_fail("solo game never reached an action")
		return
	if _tm.game_state.current_player_id != 0:
		_fail("player 0 does not act first")
		return
	_board._player_settings[0]["confirm_main_phase_pass"] = false
	# Opponent's monster in zone 5: a rank-2 battle card is playable.
	_ed.set_monster_zone(1, 5)
	router.policy = _policy

	var golden: Array[String] = []

	# --- Button path: Gain Rage, then the monster card in the hand ---
	var monster_id: String = await _stage("ESD01-004")
	_board.btn_gain_rage.pressed.emit()
	await _tick(2)
	if not _sel.waiting_for_card_select:
		_fail("Gain Rage did not open card selection")
		return
	_board.player1_hand.card_selected.emit(
		_board.player1_hand.managed_cards[_hand_visual(monster_id)], _hand_visual(monster_id))
	golden.append("PLAY seat=0 action=GAIN_RAGE card=ESD01-004 source=hand_card")
	if not await _until_awaiting_action():
		_fail("gain rage did not return to an action")
		return

	# --- Pad path: A on the battle card in the hand, A on a valid zone ---
	var battle_id: String = await _stage("ESD01-008")
	var joy := InputEventJoypadButton.new()
	joy.button_index = JOY_BUTTON_A
	joy.pressed = true
	Input.parse_input_event(joy)
	await _tick(2)
	if not GamepadHelper.is_using_gamepad():
		_fail("joypad press did not enter gamepad mode")
		return
	_nav._enter_element("hand_%d" % _hand_visual(battle_id))
	await _tick(1)
	await _tap(&"pad_confirm")
	await _tick(3)
	if not _sel.waiting_for_zone_select or _sel._zone_select_valid.is_empty():
		_fail("A on the battle card did not open zone selection")
		return
	var zone: int = _sel._zone_select_valid[0]
	_nav._enter_element("bot_z%d" % (zone + 1))
	await _tick(1)
	await _tap(&"pad_confirm")
	golden.append("PLAY seat=0 action=PLAY_BATTLE card=ESD01-008 zone=%d source=pad" % zone)
	if not await _until_awaiting_action():
		_fail("battle play did not return to an action")
		return

	# --- Slot path: an engine zone-target prompt answered by a slot click ---
	var valid_zones: Array[int] = [0, 2]
	var zone_answer: Array[int] = [-2]
	var zone_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		zone_answer[0] = await _tm.player_input.select_zone(0, 1, valid_zones, "trace: pick", false)
	zone_ask.call()
	await _tick(3)
	var opp_board: Control = _board.player2_board
	(opp_board.zone_slots[2] as Slot).slot_clicked.emit(3, 1)
	await _tick(2)
	golden.append("ANSWER seat=0 zone=2 board=1 prompt=zone_target source=zone_slot")
	if zone_answer[0] != 2:
		_fail("zone prompt answered %d, expected 2" % zone_answer[0])
		return

	# --- Choice panel button ---
	var options: Array[String] = ["first", "second"]
	var choice_answer: Array[int] = [-2]
	var choice_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		choice_answer[0] = await _tm.player_input.choose_option(0, options, "trace: choose")
	choice_ask.call()
	await _tick(3)
	if _sel._choice_buttons.size() != 2:
		_fail("choice panel did not show two buttons")
		return
	_sel._choice_buttons[1].pressed.emit()
	await _tick(2)
	golden.append("ANSWER seat=0 prompt=choice value=1 source=choice_button")
	if choice_answer[0] != 1:
		_fail("choice answered %d, expected 1" % choice_answer[0])
		return

	# --- Hand-card prompt: the card is named by id, resolved to its index ---
	var pick_id: String = await _stage("ESD01-009")
	var pick_index: int = _hand_logical(pick_id)
	var pick_valid: Array[int] = [pick_index]
	var pick_answer: Array[int] = [-2]
	var pick_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		pick_answer[0] = await _tm.player_input.select_hand_card(0, pick_valid, "trace: pick", false)
	pick_ask.call()
	await _tick(3)
	_board.player1_hand.card_selected.emit(
		_board.player1_hand.managed_cards[_hand_visual(pick_id)], _hand_visual(pick_id))
	await _tick(2)
	golden.append("ANSWER seat=0 card=ESD01-009 prompt=hand_card_selection source=hand_card")
	if pick_answer[0] != pick_index:
		_fail("hand-card prompt answered %d, expected %d" % [pick_answer[0], pick_index])
		return

	# --- Step confirmation (the Confirm button) ---
	var confirmed: Array[bool] = [false]
	var confirm_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		await _tm.player_input.confirm_step(0, "trace: confirm", "__trace_never_auto")
		confirmed[0] = true
	confirm_ask.call()
	await _tick(3)
	if not _board._awaiting_confirmation:
		_fail("step confirmation not shown")
		return
	_board.btn_confirm.pressed.emit()
	await _tick(2)
	golden.append("CONFIRM_STEP seat=0 source=confirm_button")
	if not confirmed[0]:
		_fail("step confirmation not answered")
		return

	# --- End Main by pad: A on the End Main button ---
	_sel._update_action_buttons(_tm.rules_engine.get_valid_actions(_tm.game_state))
	await _tick(2)
	_nav._enter_element("ap_end_main")
	await _tick(1)
	await _tap(&"pad_confirm")
	golden.append("END_MAIN seat=0 source=end_main_button")

	# The golden ends at END_MAIN: what the passed turn asks next (step
	# confirmations, auto-skipped per the player's settings) is not pinned.
	var got: Array[String] = _policy.trace.slice(0, golden.size())
	# Let the engine settle on the next action, so teardown finds no
	# coroutine mid-turn.
	await _until_awaiting_action()
	if got != golden:
		_fail("trace mismatch\nexpected:\n  %s\ngot:\n  %s" % [
			"\n  ".join(golden), "\n  ".join(got)])
		return
	print("BOARD_INTENT_TRACE_PASS")
	_finish(0)


## The card's index in player 0's PlayerState hand.
func _hand_logical(card_id: String) -> int:
	var hand: Array = _tm.game_state.players[0].hand
	for i in range(hand.size()):
		if hand[i].get("id", "") == card_id:
			return i
	return -1
