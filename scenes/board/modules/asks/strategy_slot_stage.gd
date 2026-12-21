class_name StrategySlotStage
extends PlayStage

## The slot pick of a strategy card (rule 10.5.2.1.3: the player indicates
## the strategy zone): the card is picked (CardPickStage) while more than
## one of the seat's strategy zones is free, and the player presses the one
## to play it into. A PlayStage of kind `play_strategy`, the prompt its
## PICK_STRATEGY names (hunterdurbin/godzilla-sim-issue-tracker#260).
##
## Opening gets the hand out of the board's way and lights the free slots
## the policy lets the card be picked for and played into. A press on a
## free slot (a click, the pad's A) is its PICK_STRATEGY; staged here, it
## plays the card there, which closes the stage once the policy accepts the
## PLAY — refused, the stage stays open. A card that has left the hand
## closes it.

const KIND := &"play_strategy"

## The strategy card being played (per-copy id).
var card_id: String = ""
## The seat's free strategy zones.
var free: Array[int] = []


func _init(player_id: int, played_id: String, free_slots: Array) -> void:
	super(player_id)
	card_id = played_id
	free.assign(free_slots)


func _prompt_key() -> String:
	return "STR_GB_SELECT_STRATEGY_ZONE"


func _open(ctx: AskContext) -> void:
	ctx.collapse_hand_for_placement(seat)
	ctx.unlight_hand(seat)


func _render_stage(ctx: AskContext) -> AskView:
	var offered: Array[int] = []
	for idx in free:
		if ctx.allows(_pick(idx, BoardIntent.PROBE)) \
				and ctx.allows(BoardIntent.play_strategy(seat, card_id, idx, BoardIntent.PROBE)):
			offered.append(idx)
	ctx.light_strategy_slots(seat, offered)
	var view := AskView.new()
	view.kind = KIND
	view.board_pid = seat
	view.offered = offered
	view.takes_strategy_slots = true
	# A zone slot click does nothing while the slot is picked.
	view.takes_zone_slots = true
	return view


## A press on a free strategy slot of the seat's own board is its pick.
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	if gesture.target != BoardGesture.Target.STRATEGY or gesture.seat != seat or gesture.index not in free:
		return null
	return _pick(gesture.index, gesture.source)


func stage(intent: BoardIntent, ctx: AskContext) -> BoardAsk:
	match intent.kind:
		BoardIntent.Kind.PICK_STRATEGY:
			if not ctx.holds_card(seat, card_id):
				return null
			ctx.answer(BoardIntent.play_strategy(seat, card_id, intent.strategy_idx, &"strategy_slot"))
			return self
		BoardIntent.Kind.PLAY:
			return null
	return self


func _clear_stage(ctx: AskContext) -> void:
	var none: Array[int] = []
	ctx.light_strategy_slots(seat, none)
	ctx.restore_hands()


func _pick(idx: int, source: StringName) -> BoardIntent:
	return BoardIntent.pick_strategy(seat, seat, idx, KIND, source)
