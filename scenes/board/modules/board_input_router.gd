class_name BoardInputRouter
extends Node

## The one place board input becomes a game action (ADR 0009,
## hunterdurbin/godzilla-sim-issue-tracker#178). Input handlers build a
## BoardIntent and `submit` it; the router asks the IntentPolicy, then hands
## a commit intent to its executor, which sends it through the session's
## MatchCommands port (`scripts/session/README.md` § The send port).
##
## The router does not check legality: the handlers that build intents keep
## today's gates ("is it my turn", "is this zone valid"), and the host keeps
## validating actions. Read-only intents are accepted and run nothing.
##
## Staging (hunterdurbin/godzilla-sim-issue-tracker#179): the router connects
## once (`setup`) to the action buttons, End Main, Cancel, Confirm and both
## hands' `card_selected` and drag signals (#181: a pickup is a
## PICK_HAND_CARD, a drop on a target its PLAY); GameBoard hands it prompt
## slot clicks (after the F4 editor's `intercept_board_click`), the board
## rungs of the Esc/B ladder and, from `_input` ahead of GUI picking, the
## pointer press that places a battle card (`pointer_pressed`, #180). Each
## becomes a staging intent that SelectionController's state machine runs
## (`SelectionController.stage`), or a commit. A press that
## only means something while a prompt is open (a click with no open step,
## an invalid zone) makes no intent.
##
## Controller (hunterdurbin/godzilla-sim-issue-tracker#182): GamepadBoardNav
## names the element under its cursor and calls the entry points below
## (`press_button`, `pick_hand_card`, `play_hand_card`, the slot clicks), so
## the pad makes the intents the pointer makes there and fakes no press.
## Pad A arrives twice — `pad_confirm` plus GamepadInput's mirrored
## `ui_accept` — so a commit identical to one already submitted this frame
## is dropped before the policy sees it (`_is_twin`).
##
## Board-only module: the harness stub and HeadlessBoard never load it.

## A commit intent passed the policy and is about to run. Emitted before the
## executor, so a commit that synchronously triggers another (an auto-skipped
## step) is announced in causal order.
signal intent_committed(intent: BoardIntent)

## Asked before every intent. Default: allow everything.
var policy: IntentPolicy = IntentPolicy.new()

var _board: Node
var _sel: SelectionController
## Router-owned button -> the handler its `pressed` runs; `press_button`
## runs the same handler for the pad.
var _button_handlers: Dictionary = {}
## The last commit submitted and its process frame: the pad-A twin guard.
var _last_commit: BoardIntent = null
var _last_commit_frame: int = -1


func _ready() -> void:
	_board = get_parent()


## Connect the board widgets that make intents. Called from the board's
## _ready right after SelectionController.setup, before the mobile layout
## connects the FAB's collapse-on-press (which must run after the press).
func setup() -> void:
	_sel = _board._selection
	_button_handlers = {
		_board.btn_play_battle: _on_action_pressed.bind(CardEnums.ActionType.PLAY_BATTLE),
		_board.btn_play_strategy: _on_action_pressed.bind(CardEnums.ActionType.PLAY_STRATEGY),
		_board.btn_gain_rage: _on_action_pressed.bind(CardEnums.ActionType.GAIN_RAGE),
		_board.btn_play_monster: _on_action_pressed.bind(CardEnums.ActionType.PLAY_MONSTER),
		_board.btn_invade: _on_action_pressed.bind(CardEnums.ActionType.INVADE),
		_board.btn_end_main: _on_end_main_pressed,
		_board.btn_cancel: _on_cancel_pressed,
		_board.btn_confirm: _on_confirm_pressed,
	}
	for btn: BaseButton in _button_handlers:
		btn.pressed.connect(_button_handlers[btn])
	_board.player1_hand.card_selected.connect(_on_hand_card_selected.bind(_board.player1_hand))
	_board.player2_hand.card_selected.connect(_on_hand_card_selected.bind(_board.player2_hand))
	for hand: CardManager in [_board.player1_hand, _board.player2_hand]:
		hand.hand_card_drag_started.connect(_on_hand_drag_started.bind(hand))
		hand.hand_card_drag_ended.connect(_on_hand_drag_ended)


## Run `intent` unless the policy refuses it. Returns false when refused, or
## when a PLAY's card is no longer in the hand (nothing is sent).
func submit(intent: BoardIntent) -> bool:
	if _is_twin(intent):
		return false
	if not policy.allows(intent):
		return false
	if intent.is_read_only():
		return true
	if not intent.is_commit():
		_sel.stage(intent)
		return true
	# A PLAY names its card by id: resolve it now, so a commit is never
	# announced that cannot be sent (handlers gate on the hand index first).
	var hand_index := -1
	if intent.kind == BoardIntent.Kind.PLAY:
		hand_index = _hand_index(intent.seat, intent.card_id)
		if hand_index < 0:
			push_warning("[BoardInputRouter] %s: card not in hand" % intent)
			return false
	intent_committed.emit(intent)
	_execute(intent, hand_index)
	return true


## True for the pad-A twin: a commit identical but for its source to the
## last one submitted, in the same process frame. One gesture commits once;
## a real second commit always differs (the first changed the state it
## names). Auto-skipped step confirmations are the engine's, not a press:
## two can legitimately land in one frame.
func _is_twin(intent: BoardIntent) -> bool:
	if not intent.is_commit() or intent.source == &"auto_skip":
		return false
	var frame := int(Engine.get_process_frames())
	if frame == _last_commit_frame and intent.same_request(_last_commit):
		return true
	_last_commit = intent
	_last_commit_frame = frame
	return false


func _execute(intent: BoardIntent, hand_index: int) -> void:
	# The port is named in full on purpose: check_board_intents.py accepts a
	# submit_action only on `<...>session.commands`.
	var commands: MatchCommands = _board._session.commands
	match intent.kind:
		BoardIntent.Kind.PLAY:
			var params := {"hand_index": hand_index}
			if intent.zone >= 0:
				params["zone_index"] = intent.zone
			if intent.strategy_idx >= 0:
				params["strategy_index"] = intent.strategy_idx
			_board._before_action_sent()
			_board._session.commands.submit_action(intent.action, params)
		BoardIntent.Kind.END_MAIN:
			_sel.clear_for_end_main()
			_board._before_action_sent()
			_board._session.commands.submit_action(CardEnums.ActionType.PASS)
		BoardIntent.Kind.ANSWER:
			_answer(intent, commands)
		BoardIntent.Kind.CONFIRM_STEP:
			_board._close_step_confirmation()
			commands.resolve_confirmation()
		BoardIntent.Kind.CHOOSE_FIRST_PLAYER:
			commands.resolve_first_player(int(intent.value))
		BoardIntent.Kind.CONCEDE:
			_board._end_game.on_concede_pressed()


# --- Widget signals -> intents ---

func _on_action_pressed(action: CardEnums.ActionType) -> void:
	submit(BoardIntent.begin_action(_board._get_current_pid(), action, &"action_button"))


## End Main asks for the pass confirmation when the player's setting says
## so; otherwise it passes.
func _on_end_main_pressed() -> void:
	var seat: int = _board._get_current_pid()
	if _board._player_settings[seat].get("confirm_main_phase_pass", false):
		submit(BoardIntent.begin_end_main(seat, &"end_main_button"))
	else:
		submit(BoardIntent.end_main(seat, &"end_main_button"))


func _on_cancel_pressed() -> void:
	submit(BoardIntent.cancel(_board._get_current_pid(), &"cancel_button"))


## Confirm answers the step confirmation while one is shown; otherwise it
## commits whatever the open step stages (the pass, a prompt's picks, a
## skip) — SelectionController's Confirm handler builds that commit.
func _on_confirm_pressed() -> void:
	if _board._awaiting_confirmation:
		submit(BoardIntent.confirm_step(_board._confirmation_seat, &"confirm_button"))
		return
	_sel.confirm_staged()


## A hand card clicked (or picked by the pad) in a hand in selection mode.
func _on_hand_card_selected(card: Control, _visual_index: int, hand: CardManager) -> void:
	var intent := _sel.hand_pick_intent(hand, card)
	if intent:
		submit(intent)


## A hand card picked up by a drag (mouse or touch): a PICK_HAND_CARD
## (source `drag`) when the board offers drag plays now. A refused pickup
## cancels the drag — the card goes back to the fan.
func _on_hand_drag_started(card: Control, hand: CardManager) -> void:
	var intent := _sel.drag_pick_intent(hand, card)
	if intent and not submit(intent):
		hand.cancel_drag(card)


## A dragged hand card released at `drop_position` (the release event's
## point, never the OS cursor): a drop on a lit target submits its PLAY.
func _on_hand_drag_ended(card: Control, drop_position: Vector2) -> void:
	_sel.drop_dragged_card(card, drop_position)


## A zone slot click (`zone` 0-based) on `board_pid`'s board while a step is
## open; GameBoard calls it after the F4 editor's intercept.
func zone_slot_clicked(board_pid: int, zone: int) -> void:
	var intent := _sel.zone_pick_intent(board_pid, zone)
	if intent:
		submit(intent)


## A pointer press seen by GameBoard._input, ahead of GUI picking. While a
## battle card waits for its zone, a left press inside a valid zone slot of
## the active board places it there (the step ends even when the card has
## left the hand). Hit-tests the event's own position, so a synthetic click
## places a card. True when the press was taken.
func pointer_pressed(event: InputEvent) -> bool:
	var press := event as InputEventMouseButton
	if press == null or press.button_index != MOUSE_BUTTON_LEFT or not press.pressed:
		return false
	var zone := _sel.placement_zone_at(press.global_position)
	if zone < 0:
		return false
	var intent := _sel.end_placement(zone, &"zone_click")
	if intent:
		submit(intent)
	return true


## A strategy slot click on `board_pid`'s board while a step is open.
func strategy_slot_clicked(board_pid: int, strategy_idx: int) -> void:
	var intent := _sel.strategy_pick_intent(board_pid, strategy_idx)
	if intent:
		submit(intent)


# --- Controller entry points (GamepadBoardNav) ---

## A (or the End Main / Confirm button binding) on a button element. A
## router-owned button runs the handler its `pressed` runs, and a choice
## button answers its option — the intents a click makes. Any other button
## is chrome (hand sort and toggles, trays, menus, sound, the FAB toggle):
## no game action, so it is pressed the way the pointer presses it — the one
## press the pad still synthesizes, and only here. A mobile FAB action
## button also collapses the FAB, as its click does (MobileLayout wires that
## to the button's own `pressed`, which a handler call skips).
func press_button(btn: BaseButton) -> void:
	var handler: Callable = _button_handlers.get(btn, Callable())
	if handler.is_valid():
		handler.call()
		if _board._is_mobile_layout and btn in _board._fab_action_btns:
			_board._collapse_fab_instant()
	elif not _sel.press_choice_button(btn):
		btn.pressed.emit()


## A on a hand card while its hand is in selection mode: the pick a click on
## that card makes (CardManager's selectable gate, then its intent).
func pick_hand_card(hand: CardManager, card: Control) -> void:
	var index := hand.managed_cards.find(card)
	if hand.can_select_at(index):
		_on_hand_card_selected(card, index, hand)


## A / LT / RT on a hand card in free browse: play it as `action` — the
## action's BEGIN_ACTION (source `pad`: no button was pressed), then the
## card's pick, the intents of pressing the button and clicking the card.
## False when nothing was picked: a step is already open, the action is not
## available (its handler's gates), or `card` is not selectable for it (the
## opened selection is backed out with a CANCEL).
func play_hand_card(hand: CardManager, card: Control, action: CardEnums.ActionType) -> bool:
	if _sel.has_staged_step():
		return false
	var seat: int = _board._get_current_pid()
	submit(BoardIntent.begin_action(seat, action, &"pad"))
	if not _sel.waiting_for_card_select:
		return false
	if hand.managed_cards.find(card) < 0 or not ("is_selectable" in card and card.is_selectable):
		submit(BoardIntent.cancel(seat, &"pad"))
		return false
	pick_hand_card(hand, card)
	return true


## Esc / B after the overlays and the mobile FAB (GameBoard._input): the
## board rungs, which SelectionController's state decides
## (`SelectionController.cancel_key`). True when a rung took the key.
func cancel_key() -> bool:
	return _sel.cancel_key()


## The engine-choice answers: the board prompts (SelectionController) and
## the gallery overlays (EffectUIRouter builds their intents; value shapes in
## its header).
func _answer(intent: BoardIntent, commands: MatchCommands) -> void:
	match intent.prompt:
		&"deck_search":
			commands.resolve_deck_search(intent.value)
		&"card_select":
			commands.resolve_card_select(_cards(intent.value))
		&"deck_arrange":
			commands.resolve_deck_arrange(_cards(intent.value["keep"]), _cards(intent.value["discard"]))
		&"monster_rankup":
			commands.resolve_monster_rankup(int(intent.value))
		&"cards_revealed":
			commands.resolve_cards_revealed()
		&"choice":
			commands.resolve_choice(int(intent.value))
		&"zone_target":
			commands.resolve_zone_target(intent.zone)
		&"zones_target":
			var zones: Array[int] = []
			zones.assign(intent.value)
			commands.resolve_zones_target(zones)
		&"strategy_target":
			commands.resolve_strategy_target(intent.strategy_idx)
		&"hand_card_selection":
			# "" = skip (-1); an id no longer in the hand also answers -1.
			commands.resolve_hand_card_selection(_hand_index(intent.seat, intent.card_id))
		&"hand_discard":
			commands.resolve_hand_discard(intent.seat, _hand_indices(intent.seat, intent.value))
		_:
			push_error("[BoardInputRouter] no executor for %s" % intent)


## The card's index in the seat's hand at commit time, -1 if absent.
func _hand_index(seat: int, card_id: String) -> int:
	if card_id.is_empty():
		return -1
	var hand: Array = _board._get_player_state(seat).hand
	for i in range(hand.size()):
		if hand[i].get("id", "") == card_id:
			return i
	return -1


## A card list as the port's typed Array[Dictionary].
func _cards(cards: Array) -> Array[Dictionary]:
	var typed: Array[Dictionary] = []
	typed.assign(cards)
	return typed


## Each id's hand index, in order; an id matches one hand card at most.
func _hand_indices(seat: int, card_ids: Array) -> Array[int]:
	var hand: Array = _board._get_player_state(seat).hand
	var indices: Array[int] = []
	for card_id: String in card_ids:
		for i in range(hand.size()):
			if hand[i].get("id", "") == card_id and i not in indices:
				indices.append(i)
				break
	return indices
