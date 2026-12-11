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
## hands' `card_selected`; GameBoard hands it prompt slot clicks (after the
## F4 editor's `intercept_board_click`) and the board rungs of the Esc/B
## ladder. Each becomes a staging intent that SelectionController's state
## machine runs (`SelectionController.stage`), or a commit. A press that
## only means something while a prompt is open (a click with no open step,
## an invalid zone) makes no intent.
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


func _ready() -> void:
	_board = get_parent()


## Connect the board widgets that make intents. Called from the board's
## _ready, where SelectionController wired them before (same connection
## order relative to the mobile FAB's collapse-on-press).
func setup() -> void:
	_sel = _board._selection
	_board.btn_play_battle.pressed.connect(_on_action_pressed.bind(CardEnums.ActionType.PLAY_BATTLE))
	_board.btn_play_strategy.pressed.connect(_on_action_pressed.bind(CardEnums.ActionType.PLAY_STRATEGY))
	_board.btn_gain_rage.pressed.connect(_on_action_pressed.bind(CardEnums.ActionType.GAIN_RAGE))
	_board.btn_play_monster.pressed.connect(_on_action_pressed.bind(CardEnums.ActionType.PLAY_MONSTER))
	_board.btn_invade.pressed.connect(_on_action_pressed.bind(CardEnums.ActionType.INVADE))
	_board.btn_end_main.pressed.connect(_on_end_main_pressed)
	_board.btn_cancel.pressed.connect(_on_cancel_pressed)
	_board.btn_confirm.pressed.connect(_on_confirm_pressed)
	_board.player1_hand.card_selected.connect(_on_hand_card_selected.bind(_board.player1_hand))
	_board.player2_hand.card_selected.connect(_on_hand_card_selected.bind(_board.player2_hand))


## Run `intent` unless the policy refuses it. Returns false when refused, or
## when a PLAY's card is no longer in the hand (nothing is sent).
func submit(intent: BoardIntent) -> bool:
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


func _execute(intent: BoardIntent, hand_index: int) -> void:
	# The port is named in full on purpose: check_board_intents.py accepts a
	# submit_action only on `<...>session.commands`.
	var commands: MatchCommands = _board._session.commands
	match intent.kind:
		BoardIntent.Kind.PLAY:
			var params := {"hand_index": hand_index}
			if intent.zone >= 0:
				params["zone_index"] = intent.zone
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
	_sel._on_confirm_pressed()


## A hand card clicked (or picked by the pad) in a hand in selection mode.
func _on_hand_card_selected(card: Control, _visual_index: int, hand: CardManager) -> void:
	var intent := _sel.hand_pick_intent(hand, card)
	if intent:
		submit(intent)


## A zone slot click (`zone` 0-based) on `board_pid`'s board while a step is
## open; GameBoard calls it after the F4 editor's intercept.
func zone_slot_clicked(board_pid: int, zone: int) -> void:
	var intent := _sel.zone_pick_intent(board_pid, zone)
	if intent:
		submit(intent)


## A strategy slot click on `board_pid`'s board while a step is open.
func strategy_slot_clicked(board_pid: int, strategy_idx: int) -> void:
	var intent := _sel.strategy_pick_intent(board_pid, strategy_idx)
	if intent:
		submit(intent)


## The board rungs of the Esc/B ladder, after the overlays and the mobile FAB
## (GameBoard._input). Returns true when a rung took the key: a mandatory
## prompt refuses it, an optional one is skipped, a staged action or the pass
## confirmation is cancelled.
func cancel_key() -> bool:
	if _sel._choice_selecting:
		return true # Mandatory — must pick an option
	if _sel._hand_card_selecting and _sel._hand_card_allow_skip:
		_sel._skip_hand_card_selection()
		return true
	if _sel._zone_target_selecting and _sel._zone_target_allow_skip:
		_sel._skip_zone_target()
		return true
	if _sel._zones_target_selecting:
		return true # Mandatory — up-to prompts decline via Confirm, not ESC
	if _sel.waiting_for_card_select or _sel.waiting_for_zone_select or _sel._confirming_pass:
		submit(BoardIntent.cancel(_board._get_current_pid(), &"cancel_key"))
		return true
	return false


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
