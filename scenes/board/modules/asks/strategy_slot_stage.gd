class_name StrategySlotStage
extends SlotStage

## The slot pick of a strategy card (rule 10.5.2.1.3: the player indicates
## the strategy zone): the card is picked (CardPickStage) while more than
## one of the seat's strategy zones is free (`valid`), and the player
## presses the one to play it into. A SlotStage of kind `play_strategy`, the
## prompt its PICK_STRATEGY names
## (hunterdurbin/godzilla-sim-issue-tracker#260).
##
## It lights the free slots the policy lets the card be picked for and
## played into. A press on a free slot (a click, the pad's A) is its
## PICK_STRATEGY; staged here, it submits the card's PLAY there, which closes
## the stage once the policy accepts it — refused, the stage stays open. A
## card that has left the hand closes it.

const KIND := &"play_strategy"


func _prompt_key() -> String:
	return "STR_GB_SELECT_STRATEGY_ZONE"


func _kind() -> StringName:
	return KIND


func _offers(ctx: AskContext, slot: int) -> bool:
	return ctx.allows(_pick(slot, BoardIntent.PROBE)) and ctx.allows(_play(slot, BoardIntent.PROBE))


func _light(ctx: AskContext, slots: Array[int]) -> void:
	ctx.light_strategy_slots(seat, slots)


## A press on a free strategy slot of the seat's own board is its pick.
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	if gesture.target != BoardGesture.Target.STRATEGY or gesture.seat != seat or gesture.index not in valid:
		return null
	return _pick(gesture.index, gesture.source)


func stage(intent: BoardIntent, ctx: AskContext) -> BoardAsk:
	match intent.kind:
		BoardIntent.Kind.PICK_STRATEGY:
			if not ctx.holds_card(seat, card_id):
				return null
			ctx.answer(_play(intent.strategy_idx, &"strategy_slot"))
			return self
		BoardIntent.Kind.PLAY:
			return null
	return self


## The PICK_STRATEGY of strategy slot `slot`.
func _pick(slot: int, source: StringName) -> BoardIntent:
	return BoardIntent.pick_strategy(seat, seat, slot, KIND, source)


## The PLAY of the card into strategy slot `slot`.
func _play(slot: int, source: StringName) -> BoardIntent:
	return BoardIntent.play_strategy(seat, card_id, slot, source)
