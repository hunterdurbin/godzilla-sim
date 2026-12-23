extends Node

## Board intent-trace golden (ADR 0009, hunterdurbin/godzilla-sim-issue-tracker#178,
## #179). Boots a real solo GameBoard, installs a recording IntentPolicy on
## its BoardInputRouter and drives real input paths — the action buttons,
## hand-card picks, Cancel / Esc, the controller cursor, a synthetic mouse
## click placing a battle card (#180), zone / strategy slot clicks on
## prompts, the multi-pick prompts and their Confirm, the choice panel, the
## advance confirmation, the pass confirmation, the F4 editor's click
## intercept — then compares the recorded BoardIntents (staging and commit)
## with a golden trace. Every game action the board takes, and every staging
## step toward one, must show up here: a path that bypasses the router
## leaves a hole in the trace.
##
## Card ids are written as base ids (instance ids are minted per run).
## The gallery overlays (deck search, card select, deck arrange, rank-up,
## reveal) answer through the router too (#183), and so does the controller
## cursor (#182): A on hand cards, buttons, slots and choices, LT / RT, the
## End Main / Confirm binding, and the pad-A twin dropped. The pointer's
## battle-card placement is a synthetic click (#180). Hand-card drags are
## real mouse events (#181): the pickup, a refused pickup, and drops on a
## zone, the monster's zone, the rage and discard displays and a strategy
## slot. Later router tickets (R8) extend the golden with their paths.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> BoardIntentTraceTest
## Done = BOARD_INTENT_TRACE_PASS (exit 0).

## Records every intent the router asks about, and allows it — except a
## kind set in `refuse_kind` (a refusal case), which it records and refuses.
## Offer probes (source BoardIntent.PROBE, hunterdurbin/godzilla-sim-issue-tracker#184) are answered, not recorded:
## the golden is the input's intents.
class RecordingPolicy extends IntentPolicy:
	var trace: Array[String] = []
	var refuse_kind: int = -1

	func allows(intent: BoardIntent) -> bool:
		if intent.source != BoardIntent.PROBE:
			trace.append(RecordingPolicy.line(intent))
		return intent.kind != refuse_kind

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


	## Card ids and card dictionaries print as base ids; a payload
	## dictionary prints its keys sorted.
	static func _value_str(value: Variant) -> String:
		if value is Array:
			var out: Array[String] = []
			for v: Variant in value:
				out.append(_value_str(v))
			return "[%s]" % ",".join(out)
		if value is String:
			return CardUtils.base_id({"id": value})
		if value is Dictionary:
			var dict: Dictionary = value
			if dict.has("id"):
				return CardUtils.base_id(dict)
			var keys: Array = dict.keys()
			keys.sort()
			var out: Array[String] = []
			for key: Variant in keys:
				out.append("%s:%s" % [key, _value_str(dict[key])])
			return "{%s}" % ",".join(out)
		return str(value)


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


func _press_joy(button: JoyButton) -> void:
	var down := InputEventJoypadButton.new()
	down.button_index = button
	down.pressed = true
	Input.parse_input_event(down)
	await _tick(2)
	var up := InputEventJoypadButton.new()
	up.button_index = button
	up.pressed = false
	Input.parse_input_event(up)
	await _tick(1)


## A left click (press + release) at board position `at`, through the
## viewport's input pipeline like a real mouse; the OS cursor never moves.
## Parsed events are in window pixels, so `at` goes through the root's
## final (stretch) transform first.
func _click(at: Vector2) -> void:
	await _mouse_button(at, true)
	await _mouse_button(at, false)


func _fail(msg: String) -> void:
	push_error("BOARD_INTENT_TRACE_FAIL: " + msg)
	print("BOARD_INTENT_TRACE_FAIL: " + msg)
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


## The board's open ask (the play stages are its asks).
func _asks() -> BoardAsks:
	return _board.asks


## The staged card's visual index in player 0's hand fan.
func _hand_visual(card_id: String) -> int:
	var cards: Array = _board.hand_for(0).managed_cards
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
	_board.turn_tracker.player_settings[0]["confirm_main_phase_pass"] = false
	# Opponent's monster in zone 5: a rank-2 battle card is playable.
	_ed.set_monster_zone(1, 5)
	router.policy = _policy

	var golden: Array[String] = []

	# --- Button path: Gain Rage, then the monster card in the hand ---
	var monster_id: String = await _stage("ESD01-004")
	_board.btn_gain_rage.pressed.emit()
	await _tick(2)
	golden.append("BEGIN_ACTION seat=0 action=GAIN_RAGE source=action_button")
	if not _asks().is_open(CardPickStage.KIND):
		_fail("Gain Rage did not open card selection")
		return
	_board.hand_for(0).card_selected.emit(
		_board.hand_for(0).managed_cards[_hand_visual(monster_id)], _hand_visual(monster_id))
	golden.append("PICK_HAND_CARD seat=0 action=GAIN_RAGE card=ESD01-004 source=hand_card")
	golden.append("PLAY seat=0 action=GAIN_RAGE card=ESD01-004 source=hand_card")
	if not await _until_awaiting_action():
		_fail("gain rage did not return to an action")
		return

	# --- Cancel: Play Battle backed out by the Esc key, then by the button ---
	await _stage("ESD01-008")
	_board.btn_play_battle.pressed.emit()
	await _tick(2)
	golden.append("BEGIN_ACTION seat=0 action=PLAY_BATTLE source=action_button")
	if not _asks().is_open(CardPickStage.KIND):
		_fail("Play Battle did not open card selection")
		return
	await _tap(&"ui_cancel")
	golden.append("CANCEL seat=0 source=cancel_key")
	if _asks().is_open(CardPickStage.KIND) or _board.btn_play_battle.disabled:
		_fail("Esc did not back out of the card selection")
		return
	_board.btn_play_battle.pressed.emit()
	await _tick(2)
	golden.append("BEGIN_ACTION seat=0 action=PLAY_BATTLE source=action_button")
	_board.btn_cancel.pressed.emit()
	await _tick(2)
	golden.append("CANCEL seat=0 source=cancel_button")
	if _asks().is_open(CardPickStage.KIND) or _board.btn_play_battle.disabled:
		_fail("Cancel did not back out of the card selection")
		return

	# --- The other action buttons: each makes its BEGIN_ACTION (the handler
	# then gates on what is playable); an opened selection is cancelled ---
	var other_buttons := {
		"PLAY_STRATEGY": _board.btn_play_strategy,
		"PLAY_MONSTER": _board.btn_play_monster,
		"INVADE": _board.btn_invade,
	}
	for action_name: String in other_buttons:
		(other_buttons[action_name] as Button).pressed.emit()
		await _tick(2)
		golden.append("BEGIN_ACTION seat=0 action=%s source=action_button" % action_name)
		if _asks().is_open(CardPickStage.KIND):
			_board.btn_cancel.pressed.emit()
			await _tick(2)
			golden.append("CANCEL seat=0 source=cancel_button")

	# --- Pad path: A on the battle card in the hand, A on a valid zone ---
	var battle_id: String = await _stage("ESD01-008")
	# Release matters: GamepadInput edge-filters rebindable actions (#224), so an
	# unreleased A would swallow every later A.
	await _press_joy(JOY_BUTTON_A)
	if not GamepadHelper.is_using_gamepad():
		_fail("joypad press did not enter gamepad mode")
		return
	_nav._enter_element("hand_%d" % _hand_visual(battle_id))
	await _tick(1)
	await _tap(&"pad_confirm")
	await _tick(3)
	# A in free browse plays the card by its type: the action begins with
	# no button pressed (source=pad), then the card's pick.
	golden.append("BEGIN_ACTION seat=0 action=PLAY_BATTLE source=pad")
	golden.append("PICK_HAND_CARD seat=0 action=PLAY_BATTLE card=ESD01-008 source=hand_card")
	if not _asks().is_open(ZoneSlotStage.KIND) or _asks().view.offered.is_empty():
		_fail("A on the battle card did not open zone selection")
		return
	var zone: int = _asks().view.offered[0]
	_nav._enter_element("bot_z%d" % (zone + 1))
	await _tick(1)
	await _tap(&"pad_confirm")
	golden.append("PLAY seat=0 action=PLAY_BATTLE card=ESD01-008 zone=%d source=pad" % zone)
	if not await _until_awaiting_action():
		_fail("battle play did not return to an action")
		return

	if not await _trace_pad(golden):
		return

	# --- Pointer path (#180): a synthetic left click on a valid zone places
	# the battle card; the router hit-tests the event's own position ---
	var click_id: String = await _stage("ESD01-008")
	_board.btn_play_battle.pressed.emit()
	await _tick(2)
	golden.append("BEGIN_ACTION seat=0 action=PLAY_BATTLE source=action_button")
	_board.hand_for(0).card_selected.emit(
		_board.hand_for(0).managed_cards[_hand_visual(click_id)], _hand_visual(click_id))
	await _tick(2)
	golden.append("PICK_HAND_CARD seat=0 action=PLAY_BATTLE card=ESD01-008 source=hand_card")
	if not _asks().is_open(ZoneSlotStage.KIND) or _asks().view.offered.is_empty():
		_fail("picking the battle card did not open zone selection")
		return
	var click_zone: int = _asks().view.offered[-1]
	var click_slot: Slot = _board.board_for(0).zone_slots[click_zone]
	await _click(click_slot.global_position + click_slot.size / 2.0)
	golden.append("PLAY seat=0 action=PLAY_BATTLE card=ESD01-008 zone=%d source=zone_click" % click_zone)
	if _asks().is_open(ZoneSlotStage.KIND):
		_fail("a click on a valid zone did not place the battle card")
		return
	if not await _until_awaiting_action():
		_fail("clicked battle play did not return to an action")
		return

	if not await _trace_drags(golden):
		return

	# --- Slot path: an engine zone-target prompt answered by a slot click ---
	var valid_zones: Array[int] = [0, 2]
	var zone_answer: Array[int] = [-2]
	var zone_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		zone_answer[0] = await _tm.player_input.select_zone(0, 1, valid_zones, "trace: pick", false)
	zone_ask.call()
	await _tick(3)
	var opp_board: Control = _board.board_for(1)
	var own_board: Control = _board.board_for(0)
	# Not the prompt's board, then not a valid zone: no intent.
	(own_board.zone_slots[2] as Slot).slot_clicked.emit(3, 0)
	(opp_board.zone_slots[1] as Slot).slot_clicked.emit(2, 1)
	await _tick(2)
	# The F4 editor's click intercept runs ahead of the router: a stack-pick
	# click opens its inspector and answers nothing.
	var editor: Control = _board.board_editor_overlay
	editor.toggle()
	editor._pick_stack = true
	(opp_board.zone_slots[2] as Slot).slot_clicked.emit(3, 1)
	await _tick(2)
	editor.toggle()
	await _tick(2)
	if zone_answer[0] != -2 or not _board.asks.is_open(&"zone_target"):
		_fail("a click the F4 editor consumed answered the zone prompt")
		return
	(opp_board.zone_slots[2] as Slot).slot_clicked.emit(3, 1)
	await _tick(2)
	golden.append("PICK_ZONE seat=0 zone=2 board=1 prompt=zone_target source=zone_slot")
	golden.append("ANSWER seat=0 zone=2 board=1 prompt=zone_target source=zone_slot")
	if zone_answer[0] != 2:
		_fail("zone prompt answered %d, expected 2" % zone_answer[0])
		return

	# --- An optional zone prompt skipped with Esc ---
	var skip_answer: Array[int] = [-2]
	var skip_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		skip_answer[0] = await _tm.player_input.select_zone(0, 1, valid_zones, "trace: skip", true)
	skip_ask.call()
	await _tick(3)
	await _tap(&"ui_cancel")
	golden.append("ANSWER seat=0 board=1 prompt=zone_target source=skip")
	if skip_answer[0] != -1:
		_fail("skipped zone prompt answered %d, expected -1" % skip_answer[0])
		return

	# --- Multi-zone prompt: two toggles, then Confirm ---
	var zones_valid: Array[int] = [0, 2, 3]
	var zones_answer: Array = [null]
	var zones_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		zones_answer[0] = await _tm.player_input.select_zones(0, 1, zones_valid, 2, false, "trace: zones")
	zones_ask.call()
	await _tick(3)
	(opp_board.zone_slots[0] as Slot).slot_clicked.emit(1, 1)
	(opp_board.zone_slots[3] as Slot).slot_clicked.emit(4, 1)
	await _tick(2)
	golden.append("TOGGLE_PICK seat=0 zone=0 board=1 prompt=zones_target source=zone_slot")
	golden.append("TOGGLE_PICK seat=0 zone=3 board=1 prompt=zones_target source=zone_slot")
	_board.btn_confirm.pressed.emit()
	await _tick(2)
	golden.append("ANSWER seat=0 board=1 prompt=zones_target value=[0,3] source=confirm_button")
	if str(zones_answer[0]) != str([0, 3]):
		_fail("zones prompt answered %s, expected [0, 3]" % str(zones_answer[0]))
		return

	# --- Strategy-target prompt: a strategy slot click ---
	var strat_valid: Array[int] = [1]
	var strat_answer: Array[int] = [-2]
	var strat_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		strat_answer[0] = await _tm.player_input.select_strategy(0, 1, strat_valid, "trace: strategy")
	strat_ask.call()
	await _tick(3)
	(opp_board.strategy_slots[1] as Slot).slot_clicked.emit(0, 1)
	await _tick(2)
	golden.append("PICK_STRATEGY seat=0 board=1 strategy=1 prompt=strategy_target source=strategy_slot")
	golden.append("ANSWER seat=0 board=1 strategy=1 prompt=strategy_target source=strategy_slot")
	if strat_answer[0] != 1:
		_fail("strategy prompt answered %d, expected 1" % strat_answer[0])
		return

	# --- Choice panel button ---
	var options: Array[String] = ["first", "second"]
	var choice_answer: Array[int] = [-2]
	var choice_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		choice_answer[0] = await _tm.player_input.choose_option(0, options, "trace: choose")
	choice_ask.call()
	await _tick(3)
	if _sel.choice_panel() == null or _sel.choice_panel().buttons.size() != 2:
		_fail("choice panel did not show two buttons")
		return
	_sel.choice_panel().buttons[1].pressed.emit()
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
	_board.hand_for(0).card_selected.emit(
		_board.hand_for(0).managed_cards[_hand_visual(pick_id)], _hand_visual(pick_id))
	await _tick(2)
	golden.append("PICK_HAND_CARD seat=0 card=ESD01-009 prompt=hand_card_selection source=hand_card")
	golden.append("ANSWER seat=0 card=ESD01-009 prompt=hand_card_selection source=hand_card")
	if pick_answer[0] != pick_index:
		_fail("hand-card prompt answered %d, expected %d" % [pick_answer[0], pick_index])
		return

	# --- Hand discard: toggle a card, then Confirm ---
	var discard_id: String = await _stage("ESD01-009")
	var discard_index: int = _hand_logical(discard_id)
	var discard_answer: Array = [null]
	var discard_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		discard_answer[0] = await _tm.player_input.choose_hand_discards(0, 1, _tm.game_state.players[0].hand.size())
	discard_ask.call()
	await _tick(3)
	_board.hand_for(0).card_selected.emit(
		_board.hand_for(0).managed_cards[_hand_visual(discard_id)], _hand_visual(discard_id))
	await _tick(1)
	golden.append("TOGGLE_PICK seat=0 card=ESD01-009 prompt=hand_discard source=hand_card")
	_board.btn_confirm.pressed.emit()
	await _tick(2)
	golden.append("ANSWER seat=0 prompt=hand_discard value=[ESD01-009] source=confirm_button")
	if str(discard_answer[0]) != str([discard_index]):
		_fail("discard answered %s, expected [%d]" % [str(discard_answer[0]), discard_index])
		return

	if not await _trace_overlays(golden):
		return

	# --- Advance confirmation (the Confirm button) ---
	var confirmed: Array[bool] = [false]
	var confirm_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		await _tm.player_input.confirm_step(0, "trace: confirm", "__trace_never_auto")
		confirmed[0] = true
	confirm_ask.call()
	await _tick(3)
	if not _board._awaiting_confirmation:
		_fail("advance confirmation not shown")
		return
	_board.btn_confirm.pressed.emit()
	await _tick(2)
	golden.append("CONFIRM_ADVANCE seat=0 source=confirm_button")
	if not confirmed[0]:
		_fail("advance confirmation not answered")
		return

	# --- Pass confirmation: End Main, Esc backs out; pad A on End Main,
	# then Confirm passes ---
	_board.selection.update_action_buttons(_tm.rules_engine.get_valid_actions(_tm.game_state))
	_board.turn_tracker.player_settings[0]["confirm_main_phase_pass"] = true
	await _tick(2)
	_board.btn_end_main.pressed.emit()
	await _tick(2)
	golden.append("BEGIN_END_MAIN seat=0 source=end_main_button")
	if not _asks().is_open(EndMainConfirmStage.KIND):
		_fail("End Main did not ask for the pass confirmation")
		return
	# B on the pad is the same ladder as Esc.
	await _press_joy(JOY_BUTTON_B)
	golden.append("CANCEL seat=0 source=cancel_key")
	if _asks().is_open(EndMainConfirmStage.KIND):
		_fail("B did not back out of the pass confirmation")
		return
	_nav._enter_element("ap_end_main")
	await _tick(1)
	await _tap(&"pad_confirm")
	golden.append("BEGIN_END_MAIN seat=0 source=end_main_button")
	if not _asks().is_open(EndMainConfirmStage.KIND):
		_fail("pad A on End Main did not ask for the pass confirmation")
		return
	# The End Main / Confirm binding presses Confirm while it shows.
	await _tap(&"pad_end_main")
	golden.append("END_MAIN seat=0 source=confirm_button")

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


## The controller paths (#182): the cursor names its element and the router
## makes the intent a click there makes; only the hovered play (A / LT / RT
## on a hand card in free browse) begins its action with source=pad.
## Returns false after reporting a failure.
func _trace_pad(golden: Array[String]) -> bool:
	var router: BoardInputRouter = _board.input_router
	var top: String = _nav._side_for_pid(1)

	# --- LT on a hovered monster card: Gain Rage with it ---
	var rage_id: String = await _stage("ESD01-004")
	_nav._enter_element("hand_%d" % _hand_visual(rage_id))
	await _tick(1)
	await _tap(&"pad_play_card_rage")
	golden.append("BEGIN_ACTION seat=0 action=GAIN_RAGE source=pad")
	golden.append("PICK_HAND_CARD seat=0 action=GAIN_RAGE card=ESD01-004 source=hand_card")
	golden.append("PLAY seat=0 action=GAIN_RAGE card=ESD01-004 source=hand_card")
	if not await _until_awaiting_action():
		_fail("LT gain rage did not return to an action")
		return false

	# --- LT on a battle card: Gain Rage is valid (a monster card is in the
	# hand) but its card pick would not offer the hovered card, so no step
	# opens (no BEGIN_ACTION, no CANCEL) ---
	await _stage("ESD01-004")
	var unrage_id: String = await _stage("ESD01-008")
	_nav._enter_element("hand_%d" % _hand_visual(unrage_id))
	await _tick(1)
	await _tap(&"pad_play_card_rage")
	if _asks().is_open() or _board.btn_gain_rage.disabled:
		_fail("LT on a card Gain Rage would not offer opened its card selection")
		return false

	# --- RT on a hovered card while invading is used up: nothing to pick,
	# so the action does not begin ---
	var p0: PlayerState = _tm.game_state.players[0]
	var invaded_before := p0.has_invaded_this_turn
	p0.has_invaded_this_turn = true
	await _tap(&"pad_play_card_invasion")
	p0.has_invaded_this_turn = invaded_before
	if _asks().is_open(CardPickStage.KIND):
		_fail("RT with invading used up opened a card selection")
		return false

	# --- A on an action button, then A on Cancel ---
	_nav._enter_element("ap_play_battle")
	await _tick(1)
	await _tap(&"pad_confirm")
	golden.append("BEGIN_ACTION seat=0 action=PLAY_BATTLE source=action_button")
	if not _asks().is_open(CardPickStage.KIND):
		_fail("pad A on Play Battle did not open card selection")
		return false
	_nav._enter_element("ap_cancel")
	await _tick(1)
	await _tap(&"pad_confirm")
	golden.append("CANCEL seat=0 source=cancel_button")
	if _asks().is_open(CardPickStage.KIND):
		_fail("pad A on Cancel did not back out of the card selection")
		return false

	# --- Zone-target prompt: A on a zone it does not take, then on one ---
	var valid_zones: Array[int] = [0, 2]
	var zone_answer: Array[int] = [-2]
	var zone_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		zone_answer[0] = await _tm.player_input.select_zone(0, 1, valid_zones, "trace: pad zone", false)
	zone_ask.call()
	await _tick(3)
	_nav._enter_element("%s_z2" % top)
	await _tick(1)
	await _tap(&"pad_confirm")
	_nav._enter_element("%s_z3" % top)
	await _tick(1)
	await _tap(&"pad_confirm")
	golden.append("PICK_ZONE seat=0 zone=2 board=1 prompt=zone_target source=zone_slot")
	golden.append("ANSWER seat=0 zone=2 board=1 prompt=zone_target source=zone_slot")
	if zone_answer[0] != 2:
		_fail("pad zone prompt answered %d, expected 2" % zone_answer[0])
		return false

	# --- Multi-zone prompt: two A toggles, then the End Main / Confirm
	# binding presses Confirm ---
	var zones_valid: Array[int] = [0, 2, 3]
	var zones_answer: Array = [null]
	var zones_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		zones_answer[0] = await _tm.player_input.select_zones(0, 1, zones_valid, 2, false, "trace: pad zones")
	zones_ask.call()
	await _tick(3)
	for zone_num: int in [1, 4]:
		_nav._enter_element("%s_z%d" % [top, zone_num])
		await _tick(1)
		await _tap(&"pad_confirm")
	golden.append("TOGGLE_PICK seat=0 zone=0 board=1 prompt=zones_target source=zone_slot")
	golden.append("TOGGLE_PICK seat=0 zone=3 board=1 prompt=zones_target source=zone_slot")
	await _tap(&"pad_end_main")
	golden.append("ANSWER seat=0 board=1 prompt=zones_target value=[0,3] source=confirm_button")
	if str(zones_answer[0]) != str([0, 3]):
		_fail("pad zones prompt answered %s, expected [0, 3]" % str(zones_answer[0]))
		return false

	# --- Strategy-target prompt: A on the slot ---
	var strat_valid: Array[int] = [1]
	var strat_answer: Array[int] = [-2]
	var strat_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		strat_answer[0] = await _tm.player_input.select_strategy(0, 1, strat_valid, "trace: pad strategy")
	strat_ask.call()
	await _tick(3)
	_nav._enter_element("%s_strategy_1" % top)
	await _tick(1)
	await _tap(&"pad_confirm")
	golden.append("PICK_STRATEGY seat=0 board=1 strategy=1 prompt=strategy_target source=strategy_slot")
	golden.append("ANSWER seat=0 board=1 strategy=1 prompt=strategy_target source=strategy_slot")
	if strat_answer[0] != 1:
		_fail("pad strategy prompt answered %d, expected 1" % strat_answer[0])
		return false

	# --- Choice panel: A on the second option ---
	var options: Array[String] = ["first", "second"]
	var choice_answer: Array[int] = [-2]
	var choice_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		choice_answer[0] = await _tm.player_input.choose_option(0, options, "trace: pad choose")
	choice_ask.call()
	await _tick(3)
	_nav._enter_element("choice_1")
	await _tick(1)
	await _tap(&"pad_confirm")
	golden.append("ANSWER seat=0 prompt=choice value=1 source=choice_button")
	if choice_answer[0] != 1:
		_fail("pad choice answered %d, expected 1" % choice_answer[0])
		return false

	# --- The pad-A twin: A's mirrored ui_accept commits the same answer in
	# the same frame; the router drops it before the policy ---
	var twin_answer: Array[int] = [-2]
	var twin_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		twin_answer[0] = await _tm.player_input.choose_option(0, options, "trace: pad twin")
	twin_ask.call()
	await _tick(3)
	_nav._enter_element("choice_0")
	await _tick(1)
	var twin := BoardIntent.answer(0, &"choice", &"ui_accept")
	twin.value = 0
	_nav._confirm()
	var twin_ran := router.submit(twin)
	golden.append("ANSWER seat=0 prompt=choice value=0 source=choice_button")
	await _tick(2)
	if twin_ran or twin_answer[0] != 0:
		_fail("the pad-A twin was not dropped (ran=%s, answer=%d)" % [twin_ran, twin_answer[0]])
		return false

	# --- Hand-card prompt: A on the card ---
	var pick_id: String = await _stage("ESD01-009")
	var pick_index: int = _hand_logical(pick_id)
	var pick_valid: Array[int] = [pick_index]
	var pick_answer: Array[int] = [-2]
	var pick_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		pick_answer[0] = await _tm.player_input.select_hand_card(0, pick_valid, "trace: pad pick", false)
	pick_ask.call()
	await _tick(3)
	_nav._enter_element("hand_%d" % _hand_visual(pick_id))
	await _tick(1)
	await _tap(&"pad_confirm")
	golden.append("PICK_HAND_CARD seat=0 card=ESD01-009 prompt=hand_card_selection source=hand_card")
	golden.append("ANSWER seat=0 card=ESD01-009 prompt=hand_card_selection source=hand_card")
	if pick_answer[0] != pick_index:
		_fail("pad hand-card prompt answered %d, expected %d" % [pick_answer[0], pick_index])
		return false
	if not await _until_awaiting_action():
		_fail("pad prompts did not return to an action")
		return false
	return true


## The gallery overlays: each engine prompt opens its overlay, a real widget
## signal answers it, and the answer must arrive as one ANSWER intent and
## reach the engine. Returns false after reporting a failure.
func _trace_overlays(golden: Array[String]) -> bool:
	var a: Dictionary = _ed.mint_card("ESD01-004")
	var b: Dictionary = _ed.mint_card("ESD01-008")
	var c: Dictionary = _ed.mint_card("ESD01-009")
	var pool: Array[Dictionary] = [a, b, c]

	# --- Deck search: click a matching card ---
	var matching: Array[Dictionary] = [a, b]
	var search_answer: Array = [null]
	var search_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		search_answer[0] = await _tm.player_input.search_cards(0, matching, pool, "trace: search", true)
	search_ask.call()
	await _tick(3)
	if not _board.deck_search_overlay.visible:
		_fail("deck search overlay not shown")
		return false
	var b_card: Control = _find_card(_board.deck_search_overlay, b["id"])
	if b_card == null:
		_fail("deck search overlay has no card %s" % b["id"])
		return false
	b_card.card_clicked.emit(b_card)
	await _tick(2)
	golden.append("ANSWER seat=0 prompt=deck_search value=ESD01-008 source=deck_search_overlay")
	if search_answer[0] == null or search_answer[0].get("id", "") != b["id"]:
		_fail("deck search answered %s, expected %s" % [search_answer[0], b["id"]])
		return false

	# --- Card select: pick one pool card, then Confirm ---
	var select_answer: Array = [null]
	var select_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		select_answer[0] = await _tm.player_input.select_cards(0, pool, pool, "trace: select", 1, 2)
	select_ask.call()
	await _tick(3)
	var select_overlay: Control = _board.card_pool_select_overlay
	if not select_overlay.visible:
		_fail("card select overlay not shown")
		return false
	var c_card: Control = _find_card(select_overlay._pool_grid, c["id"])
	if c_card == null:
		_fail("card select pool has no card %s" % c["id"])
		return false
	c_card.card_clicked.emit(c_card)
	await _tick(2)
	select_overlay._confirm.pressed.emit()
	await _tick(2)
	golden.append("ANSWER seat=0 prompt=card_select value=[ESD01-009] source=card_select_overlay")
	if select_answer[0] == null or select_answer[0].size() != 1 or select_answer[0][0].get("id", "") != c["id"]:
		_fail("card select answered %s, expected [%s]" % [select_answer[0], c["id"]])
		return false

	# --- Deck arrange: Confirm keeps the cards in order ---
	var arrange_cards: Array[Dictionary] = [a, b]
	var arrange_answer: Array = [null]
	var arrange_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		arrange_answer[0] = await _tm.player_input.arrange_deck(0, arrange_cards, "trace: arrange")
	arrange_ask.call()
	await _tick(3)
	if not _board.deck_arrange_overlay.visible:
		_fail("deck arrange overlay not shown")
		return false
	_board.deck_arrange_confirm.pressed.emit()
	await _tick(2)
	golden.append("ANSWER seat=0 prompt=deck_arrange value={discard:[],keep:[ESD01-004,ESD01-008]} source=deck_arrange_overlay")
	if arrange_answer[0] == null or arrange_answer[0].get("keep", []).size() != 2:
		_fail("deck arrange answered %s, expected keep=2" % [arrange_answer[0]])
		return false

	# --- Monster rank-up: click the one valid monster ---
	var monsters: Array[Dictionary] = [a, b]
	var rank_valid: Array[int] = [1]
	var rank_answer: Array[int] = [-2]
	var rank_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		rank_answer[0] = await _tm.player_input.choose_rankup(0, monsters, rank_valid, "trace: rank up")
	rank_ask.call()
	await _tick(3)
	var rank_overlay: Control = _board.monster_deck_view_overlay
	if not rank_overlay.rankup_selecting:
		_fail("rank-up overlay not shown")
		return false
	var rank_card: Control = _find_card(rank_overlay, b["id"])
	if rank_card == null:
		_fail("rank-up overlay has no card %s" % b["id"])
		return false
	rank_card.card_clicked.emit(rank_card)
	await _tick(2)
	golden.append("ANSWER seat=0 prompt=monster_rankup value=1 source=rankup_overlay")
	if rank_answer[0] != 1:
		_fail("rank-up answered %d, expected 1" % rank_answer[0])
		return false

	# --- Reveal: Close dismisses it and releases the engine ---
	var revealed: Array[Dictionary] = [c]
	var reveal_done: Array[bool] = [false]
	var reveal_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		await _tm.player_input.acknowledge_reveal(0, revealed, "trace: reveal")
		reveal_done[0] = true
	reveal_ask.call()
	await _tick(3)
	var reveal_overlay: Control = _board.zone_stack_view_overlay
	if not reveal_overlay.visible:
		_fail("reveal overlay not shown")
		return false
	reveal_overlay._close.pressed.emit()
	await _tick(2)
	golden.append("ANSWER seat=0 prompt=cards_revealed source=reveal_overlay")
	if not reveal_done[0]:
		_fail("closing the reveal did not release the engine")
		return false
	return true


## Hand-card drags with real mouse events (hunterdurbin/godzilla-sim-issue-tracker#181):
## the pickup is a PICK_HAND_CARD (source=drag), the drop on a target the
## PLAY it means — a refused pickup plays nothing, its drag only reorders
## the fan. Returns false after reporting a failure.
func _trace_drags(golden: Array[String]) -> bool:
	var own_board: Control = _board.board_for(0)
	var me: PlayerState = _tm.game_state.players[0]

	# --- A refused pickup: no play drag (the fan reorder goes on), its drop
	# plays nothing ---
	var battle_id: String = await _stage("ESD01-008")
	_policy.refuse_kind = BoardIntent.Kind.PICK_HAND_CARD
	var from: Vector2 = await _drag_press(battle_id)
	_policy.refuse_kind = -1
	golden.append("PICK_HAND_CARD seat=0 card=ESD01-008 source=drag")
	var refused_card: Control = _hand_card(battle_id)
	if refused_card == null or _sel._drag_card != null:
		_fail("a refused drag pickup started a play drag")
		return false
	var any_zone: Slot = own_board.zone_slots[0]
	await _drag_drop(from, any_zone)
	if _hand_logical(battle_id) < 0:
		_fail("the drop of a refused drag played the card")
		return false

	# --- Battle card onto a zone ---
	from = await _drag_press(battle_id)
	golden.append("PICK_HAND_CARD seat=0 card=ESD01-008 source=drag")
	if _sel._drag_card == null or _sel._drag_valid_zones.is_empty():
		_fail("dragging the battle card found no zone to drop on")
		return false
	var zone: int = _sel._drag_valid_zones[_sel._drag_valid_zones.size() - 1]
	await _drag_drop(from, own_board.zone_slots[zone])
	golden.append("PLAY seat=0 action=PLAY_BATTLE card=ESD01-008 zone=%d source=drag" % zone)
	if not await _until_awaiting_action() or _hand_logical(battle_id) >= 0:
		_fail("the battle card dropped on zone %d was not played" % (zone + 1))
		return false

	# --- Monster card onto the monster's zone (a same-rank copy) ---
	_ed.set_current_monster(0, _ed.mint_card("ESD01-001"), "discard")
	var monster_id: String = await _stage("ESD01-001")
	from = await _drag_press(monster_id)
	golden.append("PICK_HAND_CARD seat=0 card=ESD01-001 source=drag")
	if _sel._drag_action != CardEnums.ActionType.PLAY_MONSTER:
		_fail("dragging the monster card offered no monster play")
		return false
	await _drag_drop(from, own_board.zone_slots[me.monster_zone - 1])
	golden.append("PLAY seat=0 action=PLAY_MONSTER card=ESD01-001 source=drag")
	if not await _until_awaiting_action() or _hand_logical(monster_id) >= 0:
		_fail("the monster card dropped on its zone was not played")
		return false

	# --- Monster card onto the rage display ---
	var rage_id: String = await _stage("ESD01-004")
	from = await _drag_press(rage_id)
	golden.append("PICK_HAND_CARD seat=0 card=ESD01-004 source=drag")
	await _drag_drop(from, own_board.rage_display)
	golden.append("PLAY seat=0 action=GAIN_RAGE card=ESD01-004 source=drag")
	if not await _until_awaiting_action() or _hand_logical(rage_id) >= 0:
		_fail("the monster card dropped on the rage display was not discarded for rage")
		return false

	# --- Strategy card onto an empty strategy slot ---
	var strategy_id: String = await _stage("EBP01-061")
	from = await _drag_press(strategy_id)
	golden.append("PICK_HAND_CARD seat=0 card=EBP01-061 source=drag")
	var free: Array = me.get_empty_strategy_zone_indices()
	if free.is_empty():
		_fail("no empty strategy zone to drop on")
		return false
	var strategy_idx: int = free[free.size() - 1]
	await _drag_drop(from, own_board.strategy_slots[strategy_idx])
	golden.append("PLAY seat=0 action=PLAY_STRATEGY card=EBP01-061 strategy=%d source=drag" % strategy_idx)
	if not await _until_awaiting_action() or _hand_logical(strategy_id) >= 0:
		_fail("the strategy card dropped on a strategy slot was not played")
		return false

	# --- A card with an invasion icon onto the discard display ---
	var invade_id: String = await _stage("ESD01-008")
	from = await _drag_press(invade_id)
	golden.append("PICK_HAND_CARD seat=0 card=ESD01-008 source=drag")
	await _drag_drop(from, own_board.discard_display)
	golden.append("PLAY seat=0 action=INVADE card=ESD01-008 source=drag")
	if not await _until_awaiting_action() or _hand_logical(invade_id) >= 0:
		_fail("the card dropped on the discard display did not pay for an invasion")
		return false
	return true


## The Card control showing `card_id` in player 0's hand fan, null if absent.
func _hand_card(card_id: String) -> Control:
	var visual := _hand_visual(card_id)
	return _board.hand_for(0).managed_cards[visual] if visual >= 0 else null


## A canvas point in the window coordinates Input.parse_input_event takes.
func _screen(canvas_pos: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * canvas_pos


func _mouse_move(from: Vector2, to: Vector2, held: bool) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = _screen(to)
	ev.global_position = ev.position
	ev.relative = _screen(to) - _screen(from)
	ev.velocity = ev.relative * 60.0
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(ev)
	await _tick(1)


func _mouse_button(at: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	ev.position = _screen(at)
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	await _tick(2)


## Point at the hand card `card_id` and press the left button on it (on the
## card's left edge, which the next card in the fan does not cover).
## Returns the pressed point.
func _drag_press(card_id: String) -> Vector2:
	var card: Control = _hand_card(card_id)
	if card == null:
		return Vector2.ZERO
	var at: Vector2 = card.get_global_transform() * Vector2(card.size.x * 0.12, card.size.y * 0.3)
	await _mouse_move(at - Vector2(8.0, 0.0), at, false)
	at = card.get_global_transform() * Vector2(card.size.x * 0.12, card.size.y * 0.3)
	await _mouse_button(at, true)
	return at


## Move the held pointer from `from` to the centre of `target` in steps,
## then release it there.
func _drag_drop(from: Vector2, target: Control) -> void:
	var to: Vector2 = target.get_global_rect().get_center()
	var last := from
	for step in range(1, 7):
		var at: Vector2 = from.lerp(to, step / 6.0)
		await _mouse_move(last, at, true)
		last = at
	await _tick(2)
	await _mouse_button(to, false)
	await _tick(2)


## The overlay card widget showing `card_id`, searched depth-first.
func _find_card(root: Node, card_id: String) -> Control:
	for child in root.get_children():
		if child is Control and child.has_signal("card_clicked") and "card_data" in child \
				and child.card_data.get("id", "") == card_id:
			return child
		var found: Control = _find_card(child, card_id)
		if found != null:
			return found
	return null
