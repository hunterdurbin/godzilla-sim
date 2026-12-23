extends Node

## A policy refuses what it does not name, on the real board (ADR 0009,
## hunterdurbin/godzilla-sim-issue-tracker#184;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 5, 21). Boots a
## solo GameBoard and installs a fixture IntentPolicy that allows only the
## PLAY of one battle card into Zone 2 (and the staging on the way to it:
## Play Battle, that card's pick and its drag). Then drives real input:
## - the board offers only that: Play Battle is the one enabled action
##   button, only the card is selectable, only Zone 2 lights (zone step and
##   drag), and the controller's hand hints name only its play;
## - every other drag, click and pad press is refused and signalled
##   (`intent_refused`) and nothing runs: a drag of another card (which
##   still reorders the fan: hand sort is never refused), a drop,
##   pad A or click on another valid zone (the placement step stays open),
##   the pad's A on another card, Esc in the zone step;
## - a refused answer keeps its prompt open: a deck search overlay and the
##   choice panel (whose options the policy disables) stay up, unanswered,
##   until the policy allows answers (`policy_answers_changed`);
## - looking is still allowed: the discard pile viewer opens on a click,
##   hand sort is pressed (chrome, never asked about);
## - the allowed click on Zone 2 plays the card.
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> IntentPolicyBoardTest
## Done = INTENT_POLICY_BOARD_PASS (exit 0).

const ZONE_2 := 1 # Zone index of Zone 2


## Allows only the PLAY of `card_id` (as a battle card) into Zone 2 and the
## staging that leads to it; engine-choice answers once `allow_answers`.
class OnlyPlayPolicy extends IntentPolicy:
	var card_id: String = ""
	var allow_answers: bool = false

	func allows(intent: BoardIntent) -> bool:
		match intent.kind:
			BoardIntent.Kind.BEGIN_ACTION:
				return intent.action == CardEnums.ActionType.PLAY_BATTLE
			BoardIntent.Kind.PICK_HAND_CARD:
				# The button pick (action PLAY_BATTLE) or the drag pickup (none).
				return intent.card_id == card_id and intent.prompt == &"" \
						and intent.action in [-1, CardEnums.ActionType.PLAY_BATTLE]
			BoardIntent.Kind.PLAY:
				return intent.action == CardEnums.ActionType.PLAY_BATTLE \
						and intent.card_id == card_id and intent.zone == ZONE_2
			BoardIntent.Kind.ANSWER:
				return allow_answers
		return false


var _board: Node
var _sel: SelectionController
var _nav: GamepadBoardNav
var _tm: TurnManager
var _ed: BoardEditor
var _policy := OnlyPlayPolicy.new()
var _refused: Array[String] = []
var _expected: Array[String] = []
var _mobile_before: bool
var _saves_disabled_before: bool = false


func _ready() -> void:
	# Card flights hold game-action offers until they land (FlightQueue.holds):
	# off, so the offers re-derive at once, whatever settings.cfg says.
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map()
	_mobile_before = GameSettings.use_mobile_layout
	_saves_disabled_before = GameSettings.saves_disabled
	# The layout override is in memory only: no save during the run may
	# persist it (hunterdurbin/godzilla-sim-issue-tracker#314).
	GameSettings.saves_disabled = true
	GameSettings.use_mobile_layout = false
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
	_board.turn_tracker.player_settings[0]["confirm_main_phase_pass"] = false
	# Opponent's monster in zone 5: a rank-2 battle card is playable.
	_ed.set_monster_zone(1, 5)
	var card_id: String = await _stage("ESD01-008")
	var other_id: String = await _stage("ESD01-008") # Same card, another copy
	await _stage("ESD01-004") # A monster card: Gain Rage is valid by the rules
	_policy.card_id = card_id
	var router: BoardInputRouter = _board.input_router
	router.intent_refused.connect(func(intent: BoardIntent) -> void: _refused.append(_line(intent)))
	router.policy = _policy
	await _tick(2)

	if not _check_offers(card_id, other_id):
		return
	if not await _check_drags(card_id, other_id):
		return
	if not await _check_zone_step(card_id, other_id):
		return
	if not await _check_looking():
		return
	if not await _check_play(card_id):
		return
	if not await _check_prompts():
		return
	if _refused != _expected:
		_fail("refusals differ:\n  expected:\n    %s\n  got:\n    %s"
				% ["\n    ".join(_expected), "\n    ".join(_refused)])
		return
	print("INTENT_POLICY_BOARD_PASS")
	_finish(0)


## The offers before any input: one action button, the card's hints only.
func _check_offers(card_id: String, other_id: String) -> bool:
	var buttons := {
		"Play Battle": [_board.btn_play_battle, false],
		"Play Strategy": [_board.btn_play_strategy, true],
		"Gain Rage": [_board.btn_gain_rage, true],
		"Play Monster": [_board.btn_play_monster, true],
		"Invade": [_board.btn_invade, true],
		"End Main": [_board.btn_end_main, true],
	}
	for label: String in buttons:
		var btn: Button = buttons[label][0]
		if btn.disabled != buttons[label][1]:
			_fail("%s is %s under the policy" % [label, "disabled" if btn.disabled else "enabled"])
			return false
	if _tm.rules_engine.get_monster_cards_for_rage(_tm.game_state.players[0]).is_empty():
		_fail("fixture: Gain Rage is not valid by the rules, so its narrowing proves nothing")
		return false
	var card_hints := _sel.hand_card_hint_actions(_hand_card(card_id))
	var other_hints := _sel.hand_card_hint_actions(_hand_card(other_id))
	if card_hints != [CardEnums.ActionType.PLAY_BATTLE] or not other_hints.is_empty():
		_fail("hand hints not narrowed: card %s, other copy %s" % [card_hints, other_hints])
		return false
	return true


## Drags: another card's pickup is refused; the card's drag lights only
## Zone 2, and its drop on another valid zone is a refused PLAY.
func _check_drags(card_id: String, other_id: String) -> bool:
	var from: Vector2 = await _drag_press(other_id)
	_expected.append("PICK_HAND_CARD card=%s source=drag" % other_id)
	if _sel._drag_card != null:
		_fail("a refused drag pickup started a play drag")
		return false
	if _board.hand_for(0).dragged_card != _hand_card(other_id):
		_fail("a refused drag pickup stopped the drag (the fan reorder needs it)")
		return false
	if not _only_zone_lit("a refused drag", -1):
		return false
	await _drag_drop(from, _board.board_for(0).zone_slots[ZONE_2])
	if _hand_visual(other_id) < 0:
		_fail("the drop of a refused drag played the card")
		return false

	# Hand sort is never refused: the refused card still reorders the fan.
	if _hand_visual(other_id) == 0:
		_fail("fixture: the reordered card is already first in the fan")
		return false
	# Let the fan's re-arrange tween settle: a running one drags the card home.
	if not await _until_settled(_hand_card(other_id)):
		_fail("the hand fan never settled after the drop")
		return false
	from = await _drag_press(other_id)
	_expected.append("PICK_HAND_CARD card=%s source=drag" % other_id)
	var first: Control = _board.hand_for(0).managed_cards[0]
	var left_of_fan: Vector2 = first.get_global_rect().get_center() - Vector2(first.size.x * 1.5, 0.0)
	await _drag_to(from, left_of_fan)
	if _hand_visual(other_id) != 0:
		_fail("a refused drag pickup could not reorder the fan (card at %d)" % _hand_visual(other_id))
		return false

	from = await _drag_press(card_id)
	if _sel._drag_card == null:
		_fail("the allowed drag pickup did not start a drag")
		return false
	if _sel._drag_valid_zones.size() < 2 or ZONE_2 not in _sel._drag_valid_zones:
		_fail("fixture: the card needs Zone 2 and another valid zone, has %s" % [_sel._drag_valid_zones])
		return false
	if not _only_zone_lit("the drag"):
		return false
	var other_zone := _other_valid_zone(_sel._drag_valid_zones)
	await _drag_drop(from, _board.board_for(0).zone_slots[other_zone])
	_expected.append("PLAY action=PLAY_BATTLE card=%s zone=%d source=drag" % [card_id, other_zone])
	if _hand_visual(card_id) < 0 or not await _until_awaiting_action():
		_fail("a drop on an unlit zone played the card")
		return false
	return true


## The zone step: pad A on another card is refused; A on the card opens the
## zone step with only Zone 2 lit; Esc, pad A and a
## click on another valid zone are refused and the step stays open.
func _check_zone_step(card_id: String, other_id: String) -> bool:
	await _press_joy(JOY_BUTTON_DPAD_DOWN) # Enter gamepad mode
	_nav._enter_element("hand_%d" % _hand_visual(other_id))
	await _tick(1)
	await _tap(&"pad_confirm")
	await _tick(2)
	_expected.append("PICK_HAND_CARD action=PLAY_BATTLE card=%s source=pad" % other_id)
	if _board.asks.is_open():
		_fail("pad A on a refused card opened a step")
		return false

	_nav._enter_element("hand_%d" % _hand_visual(card_id))
	await _tick(1)
	await _tap(&"pad_confirm")
	await _tick(3)
	if not _board.asks.is_open(ZoneSlotStage.KIND):
		_fail("pad A on the allowed card did not open the zone step")
		return false
	if not _only_zone_lit("the zone step"):
		return false
	if not _board.btn_cancel.disabled:
		_fail("Cancel is offered though the policy refuses it")
		return false

	await _tap(&"ui_cancel")
	_expected.append("CANCEL source=cancel_key")
	if not _board.asks.is_open(ZoneSlotStage.KIND):
		_fail("a refused Esc left the zone step")
		return false

	var other_zone := _other_valid_zone(_sel.battle_zones(0, card_id))
	_nav._enter_element("bot_z%d" % (other_zone + 1))
	await _tick(1)
	await _tap(&"pad_confirm")
	_expected.append("PLAY action=PLAY_BATTLE card=%s zone=%d source=pad" % [card_id, other_zone])
	if not _board.asks.is_open(ZoneSlotStage.KIND) or _hand_visual(card_id) < 0:
		_fail("a refused pad A on an unlit zone ended the placement step")
		return false

	var slot: Slot = _board.board_for(0).zone_slots[other_zone]
	await _click(slot.global_position + slot.size / 2.0)
	_expected.append("PLAY action=PLAY_BATTLE card=%s zone=%d source=zone_click" % [card_id, other_zone])
	if not _board.asks.is_open(ZoneSlotStage.KIND):
		_fail("a refused click on an unlit zone ended the placement step")
		return false
	if _hand_visual(card_id) < 0:
		_fail("a refused click on an unlit zone played the card")
		return false
	return true


## Looking is never refused: a click on the discard pile opens its viewer,
## the pad's A on hand sort (chrome) sorts the hand.
func _check_looking() -> bool:
	_board.input_router.press_button(_board.sort_hand_button)
	await _tick(2)
	if _refused.size() != _expected.size():
		_fail("a hand sort press was refused")
		return false
	var pile: Control = _board.board_for(0).discard_display
	await _click(pile.get_global_rect().get_center())
	await _tick(2)
	if not _board.discard_view_overlay.visible:
		_fail("a click on the discard pile did not open its viewer")
		return false
	_board.discard_view_overlay.try_close()
	await _tick(2)
	return true


## The allowed click on Zone 2 plays the card.
func _check_play(card_id: String) -> bool:
	var slot: Slot = _board.board_for(0).zone_slots[ZONE_2]
	await _click(slot.global_position + slot.size / 2.0)
	if _board.asks.is_open(ZoneSlotStage.KIND):
		_fail("the allowed click on Zone 2 did not place the card")
		return false
	if not await _until_awaiting_action() or _hand_visual(card_id) >= 0:
		_fail("the card clicked into Zone 2 was not played")
		return false
	return true


## A refused answer keeps its prompt open; once the policy allows answers
## (and the board refreshes its offers) the same input answers it.
func _check_prompts() -> bool:
	var a: Dictionary = _ed.mint_card("ESD01-004")
	var b: Dictionary = _ed.mint_card("ESD01-008")
	var pool: Array[Dictionary] = [a, b]

	# --- Deck search overlay ---
	var search_answer: Array = [null]
	var search_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		search_answer[0] = await _tm.player_input.search_cards(0, pool, pool, "policy: search", true)
	search_ask.call()
	await _tick(3)
	var overlay: Control = _board.deck_search_overlay
	var b_card: Control = _find_card(overlay, b["id"])
	if not overlay.visible or b_card == null:
		_fail("deck search overlay not shown")
		return false
	b_card.card_clicked.emit(b_card)
	await _tick(2)
	_expected.append("ANSWER prompt=deck_search value=%s source=deck_search_overlay" % b["id"])
	if not overlay.visible or search_answer[0] != null:
		_fail("a refused deck search answer closed the overlay (answer %s)" % [search_answer[0]])
		return false

	# --- Choice panel: options disabled, a pad press on one refused ---
	var choice_answer: Array[int] = [-2]
	var options: Array[String] = ["first", "second"]
	var choice_ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		choice_answer[0] = await _tm.player_input.choose_option(0, options, "policy: choose")
	choice_ask.call()
	await _tick(3)
	var choice_buttons: Array[Button] = _sel.choice_panel().buttons if _sel.choice_panel() else []
	if choice_buttons.size() != 2 or not choice_buttons[1].disabled \
			or not _board.asks.view.offered.is_empty():
		_fail("the choice options are offered though the policy refuses their answers")
		return false
	_board.input_router.press_button(choice_buttons[1])
	await _tick(2)
	_expected.append("ANSWER prompt=choice value=1 source=choice_button")
	if not _board.asks.is_open(ChoiceAsk.KIND) or choice_answer[0] != -2:
		_fail("a refused choice answer closed the panel")
		return false

	# --- Answers allowed: the same input answers both prompts ---
	_policy.allow_answers = true
	_board.input_router.policy_answers_changed()
	if choice_buttons[1].disabled or _board.asks.view.offered != [0, 1]:
		_fail("policy_answers_changed did not re-enable the allowed choice options")
		return false
	_board.input_router.press_button(choice_buttons[1])
	await _tick(2)
	if _board.asks.is_open() or choice_answer[0] != 1:
		_fail("the allowed choice answer did not resolve (got %d)" % choice_answer[0])
		return false
	b_card = _find_card(overlay, b["id"])
	b_card.card_clicked.emit(b_card)
	await _tick(2)
	if overlay.visible or search_answer[0] == null or search_answer[0].get("id", "") != b["id"]:
		_fail("the allowed deck search answer did not resolve (got %s)" % [search_answer[0]])
		return false
	return true


# --- Helpers ---

## Only zone `lit` (default Zone 2; -1 = none) is highlighted.
func _only_zone_lit(where: String, lit: int = ZONE_2) -> bool:
	var slots: Array = _board.board_for(0).zone_slots
	for i in range(slots.size()):
		var slot: Slot = slots[i]
		if slot and slot.is_highlighted != (i == lit):
			_fail("in %s, zone %d is %s" % [where, i + 1, "lit" if slot.is_highlighted else "unlit"])
			return false
	return true


func _other_valid_zone(valid: Array[int]) -> int:
	for zone: int in valid:
		if zone != ZONE_2:
			return zone
	return -1


## One refusal line: the kind, then only the fields the intent sets (seat 0
## throughout, so it is left out).
func _line(intent: BoardIntent) -> String:
	var parts: Array[String] = [BoardIntent.Kind.keys()[intent.kind]]
	if intent.action >= 0:
		parts.append("action=%s" % CardEnums.ActionType.keys()[intent.action])
	if not intent.card_id.is_empty():
		parts.append("card=%s" % intent.card_id)
	if intent.zone >= 0:
		parts.append("zone=%d" % intent.zone)
	if intent.prompt != &"":
		parts.append("prompt=%s" % intent.prompt)
	if intent.value != null:
		parts.append("value=%s" % (intent.value.get("id", "") if intent.value is Dictionary else str(intent.value)))
	parts.append("source=%s" % intent.source)
	return " ".join(parts)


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


## True once `card`'s position tween (the fan's re-arrange) has finished.
func _until_settled(card: Control) -> bool:
	for _i in range(120):
		if card.tween == null or not card.tween.is_running():
			return true
		await _tick(1)
	return false


func _until_awaiting_action() -> bool:
	for _i in range(120):
		if _tm.flow_state == TurnManager.FlowState.AWAITING_ACTION and not _board._action_pending:
			return true
		await _tick(5)
	return false


func _stage(base_id: String) -> String:
	var card := _ed.mint_card(base_id)
	_ed.add_to_hand(0, card)
	await _tick(3)
	return card["id"]


func _hand_visual(card_id: String) -> int:
	var cards: Array = _board.hand_for(0).managed_cards
	for i in range(cards.size()):
		if cards[i].card_data.get("id", "") == card_id:
			return i
	return -1


func _hand_card(card_id: String) -> Control:
	var visual := _hand_visual(card_id)
	return _board.hand_for(0).managed_cards[visual] if visual >= 0 else null


## A canvas point in the window coordinates Input.parse_input_event takes.
func _screen(canvas_pos: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * canvas_pos


func _click(at: Vector2) -> void:
	await _mouse_button(at, true)
	await _mouse_button(at, false)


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


## Press the left button on the hand card `card_id` (its left edge, which
## the next card in the fan does not cover). Returns the pressed point.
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
	await _drag_to(from, target.get_global_rect().get_center())


## Move the held pointer from `from` to `to` in steps, then release it there.
func _drag_to(from: Vector2, to: Vector2) -> void:
	var last := from
	for step in range(1, 7):
		var at: Vector2 = from.lerp(to, step / 6.0)
		await _mouse_move(last, at, true)
		last = at
	await _tick(2)
	await _mouse_button(to, false)
	await _tick(2)


func _find_card(root: Node, card_id: String) -> Control:
	for child in root.get_children():
		if child is Control and child.has_signal("card_clicked") and "card_data" in child \
				and child.card_data.get("id", "") == card_id:
			return child
		var found: Control = _find_card(child, card_id)
		if found != null:
			return found
	return null


func _fail(msg: String) -> void:
	push_error("INTENT_POLICY_BOARD_FAIL: " + msg)
	print("INTENT_POLICY_BOARD_FAIL: " + msg)
	print("refusals so far:\n  " + "\n  ".join(_refused))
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
