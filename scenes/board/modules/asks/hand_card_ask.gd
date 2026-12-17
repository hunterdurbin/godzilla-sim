class_name HandCardAsk
extends BoardAsk

## The hand card prompt (PlayerInput.select_hand_card): the player picks one
## card of their own hand, or skips when the prompt allows it. A BoardAsk of
## kind `hand_card_selection` (hunterdurbin/godzilla-sim-issue-tracker#259).
##
## Opening turns the chooser's hand face up and puts it in selection mode
## with the offered cards selectable. A press (a click, the pad's A) on a
## card the rules offer is a HAND_CARD gesture whose pick (PICK_HAND_CARD,
## staged here) answers at once (ANSWER `hand_card_selection`, naming the
## card by id): the pair BoardIntentTraceTest pins. Cards the policy refuses
## are not selectable; a pick on one is refused (signalled) and the ask
## stays open. Closing puts the hands back face up or down as the turn shows
## them.
##
## The engine names cards by hand index; the ask resolves them to their ids
## when it opens, and `AskView.offered` holds their fan slots
## (CardManager.managed_cards indices, re-read on every render, so a hand
## sort while the prompt is open moves nothing).
##
## Skippable when the prompt allows it (`AskView.can_skip`): Skip (the
## Confirm button, shown as Skip and enabled while the policy allows the
## skip), Esc and B make a SKIP gesture, answered with no card (index -1).
## Not mandatory: with no skip, Esc / B fall through to the next rung.

const KIND := &"hand_card_selection"

## The seat choosing (from its own hand).
var chooser: int = -1
## The hand indices the engine offers.
var valid_indices: Array[int] = []
## The prompt may be skipped (answered with no card).
var allow_skip: bool = false

## The offered cards' ids (resolved on the first render).
var _valid_ids: Array[String] = []
var _prompt: AskPrompt
var _opened := false


func _init(player_id: int, hand_indices: Array, prompt: String, skippable: bool = false,
		source_id: String = "") -> void:
	chooser = player_id
	valid_indices.assign(hand_indices)
	allow_skip = skippable
	_prompt = AskPrompt.new(prompt, source_id)


func render(ctx: AskContext) -> AskView:
	if not _opened:
		_opened = true
		ctx.reveal_hand(chooser)
		_valid_ids = ctx.hand_card_ids(chooser, valid_indices)
	_prompt.render(ctx)
	var offered_ids: Array[String] = []
	for card_id in _valid_ids:
		if ctx.allows(_pick(card_id, BoardIntent.PROBE)) and ctx.allows(_answer(card_id, BoardIntent.PROBE)):
			offered_ids.append(card_id)
	var offered := ctx.hand_fan_indices(chooser, offered_ids)
	ctx.light_hand_cards(chooser, offered)
	ctx.show_skip_button(allow_skip, allow_skip and ctx.allows(_answer("", BoardIntent.PROBE)))
	var view := AskView.new()
	view.kind = KIND
	view.chooser = chooser
	view.hand_pid = chooser
	view.offered = offered
	view.can_skip = allow_skip
	return view


## A press on a card the rules offer in the chooser's hand is its pick; a
## SKIP gesture is the skip, when the prompt allows one.
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	if gesture.target == BoardGesture.Target.SKIP:
		return _answer("", gesture.source) if allow_skip else null
	if gesture.target != BoardGesture.Target.HAND_CARD or gesture.seat != chooser \
			or gesture.card_id not in _valid_ids:
		return null
	return _pick(gesture.card_id, gesture.source)


func stage(intent: BoardIntent, ctx: AskContext) -> BoardAsk:
	match intent.kind:
		BoardIntent.Kind.PICK_HAND_CARD:
			ctx.answer(_answer(intent.card_id, intent.source))
			return self
		BoardIntent.Kind.ANSWER:
			return null
	return self


func clear(ctx: AskContext) -> void:
	ctx.unlight_hand(chooser)
	ctx.show_skip_button(false, false)
	_prompt.clear(ctx)
	ctx.restore_hand_visibility()


func _pick(card_id: String, source: StringName) -> BoardIntent:
	return BoardIntent.pick_hand_card(chooser, card_id, -1, KIND, source)


## The answer naming `card_id` ("": the skip).
func _answer(card_id: String, source: StringName) -> BoardIntent:
	var intent := BoardIntent.answer(chooser, KIND, source)
	intent.card_id = card_id
	return intent
