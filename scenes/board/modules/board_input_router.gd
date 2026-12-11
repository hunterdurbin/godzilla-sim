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
## validating actions. Staging and read-only intents are accepted but run
## nothing yet — SelectionController's state machine still takes its widget
## signals directly (R3).
##
## Board-only module: the harness stub and HeadlessBoard never load it.

## A commit intent passed the policy and is about to run. Emitted before the
## executor, so a commit that synchronously triggers another (an auto-skipped
## step) is announced in causal order.
signal intent_committed(intent: BoardIntent)

## Asked before every intent. Default: allow everything.
var policy: IntentPolicy = IntentPolicy.new()

var _board: Node


func _ready() -> void:
	_board = get_parent()


## Run `intent` unless the policy refuses it. Returns false when refused, or
## when a PLAY's card is no longer in the hand (nothing is sent).
func submit(intent: BoardIntent) -> bool:
	if not policy.allows(intent):
		return false
	if not intent.is_commit():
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
			_board._before_action_sent()
			_board._session.commands.submit_action(CardEnums.ActionType.PASS)
		BoardIntent.Kind.ANSWER:
			_answer(intent, commands)
		BoardIntent.Kind.CONFIRM_STEP:
			commands.resolve_confirmation()
		BoardIntent.Kind.CHOOSE_FIRST_PLAYER:
			commands.resolve_first_player(int(intent.value))
		BoardIntent.Kind.CONCEDE:
			_board._end_game.on_concede_pressed()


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
