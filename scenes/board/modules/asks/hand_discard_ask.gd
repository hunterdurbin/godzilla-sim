class_name HandDiscardAsk
extends BoardAsk

## The hand discard prompt (PlayerInput.choose_hand_discards): the player
## picks exactly `count` cards of their own hand, then Confirm answers with
## them. A BoardAsk of kind `hand_discard`
## (hunterdurbin/godzilla-sim-issue-tracker#259); the hand-card analogue of
## ZonesTargetAsk.
##
## Opening turns the chooser's hand face up and puts it in selection mode
## with every card whose pick the policy allows selectable (a picked card
## stays selectable, so it can be unpicked). A press (a click, the pad's A)
## on a card of the chooser's hand is a HAND_CARD gesture that toggles its
## pick (TOGGLE_PICK, staged here); the ask stays open and redraws (`stage`
## returns self). A pick past the count is ignored: unpick one first. A
## picked card is tinted red; the prompt line counts the picks down.
##
## Confirm (a CONFIRM gesture: the Confirm button, the pad's End Main /
## Confirm binding) answers with the picks (ANSWER `hand_discard`, value =
## the cards' ids in pick order) once there are exactly `count`; below that
## it is not the ask's. Closing clears the tint, takes the hand out of
## selection mode and puts the hands back face up or down as the turn shows
## them.
##
## Neither skippable nor mandatory: Esc / B are not the ask's and fall
## through to the board's next rung (the leave dialog on Esc), as they did
## before the ask.
##
## `AskView.offered` / `picked` hold fan slots (CardManager.managed_cards
## indices), re-read on every render; the picks themselves are kept by id.

const KIND := &"hand_discard"

## The seat discarding (from its own hand).
var chooser: int = -1
## Cards to discard (exact).
var count: int = 0

## The cards picked so far, by id, in pick order.
var _picked: Array[String] = []
## A pick has been toggled (the line counts down from then on).
var _toggled := false
## No engine text: the countdown line is the whole prompt row.
var _prompt: AskPrompt
var _hand: AskHand


func _init(player_id: int, discard_count: int, source_id: String = "") -> void:
	chooser = player_id
	count = discard_count
	_prompt = AskPrompt.new("", source_id)
	_hand = AskHand.new(chooser)


func render(ctx: AskContext) -> AskView:
	_hand.reveal(ctx)
	_prompt.render(ctx, _line())
	var fan := ctx.hand_fan_ids(chooser)
	var offered: Array[int] = []
	for i in range(fan.size()):
		if fan[i] in _picked or ctx.allows(_toggle(fan[i], BoardIntent.PROBE)):
			offered.append(i)
	ctx.light_hand_cards(chooser, offered)
	for card_id in _picked:
		ctx.show_hand_picked(chooser, card_id, true)
	ctx.show_confirm_button(_count_met() and ctx.allows(_answer(BoardIntent.PROBE)))
	var view := AskView.new()
	view.kind = KIND
	view.chooser = chooser
	view.hand_pid = chooser
	view.holds_hand = true
	view.offered = offered
	view.picked = ctx.hand_fan_indices(chooser, _picked)
	view.count = count
	return view


## A press on a card of the chooser's hand toggles its pick; Confirm
## answers once the count is met.
func intent_for(gesture: BoardGesture, ctx: AskContext) -> BoardIntent:
	if gesture.target == BoardGesture.Target.CONFIRM:
		return _answer(gesture.source) if _count_met() else null
	if gesture.target != BoardGesture.Target.HAND_CARD or gesture.seat != chooser \
			or gesture.card_id.is_empty() or gesture.card_id not in ctx.hand_fan_ids(chooser):
		return null
	return _toggle(gesture.card_id, gesture.source)


func stage(intent: BoardIntent, ctx: AskContext) -> BoardAsk:
	match intent.kind:
		BoardIntent.Kind.TOGGLE_PICK:
			_toggle_pick(intent.card_id, ctx)
			return self
		BoardIntent.Kind.ANSWER:
			return null
	return self


func clear(ctx: AskContext) -> void:
	for card_id in _picked:
		ctx.show_hand_picked(chooser, card_id, false)
	ctx.show_confirm_button(false)
	_prompt.clear(ctx)
	_hand.release(ctx)


func _toggle_pick(card_id: String, ctx: AskContext) -> void:
	_toggled = true
	if card_id in _picked:
		_picked.erase(card_id)
		ctx.show_hand_picked(chooser, card_id, false)
	elif _picked.size() < count:
		_picked.append(card_id)


func _count_met() -> bool:
	return _picked.size() == count


## The prompt line (AskPrompt's status, shown alone): how many to discard,
## then how many more, then Confirm.
func _line() -> String:
	if not _toggled:
		return tr("STR_GB_SELECT_DISCARD_FMT").replace("{N}", str(count))
	var remaining := count - _picked.size()
	if remaining > 0:
		return tr("STR_GB_SELECT_MORE_DISCARD_FMT").replace("{N}", str(remaining))
	return tr("STR_GB_PRESS_CONFIRM_DISCARD")


func _toggle(card_id: String, source: StringName) -> BoardIntent:
	return BoardIntent.toggle_hand_pick(chooser, KIND, card_id, source)


## The answer naming the picks by id.
func _answer(source: StringName) -> BoardIntent:
	var intent := BoardIntent.answer(chooser, KIND, source)
	intent.value = _picked.duplicate()
	return intent
