class_name ZoneSlotStage
extends SlotStage

## The slot pick of a battle card: the card is picked (CardPickStage), and
## the player presses the zone of their own board to play it into. A
## SlotStage of kind `card_to_zone`
## (hunterdurbin/godzilla-sim-issue-tracker#260).
##
## It lights the rules' zones (AskContext.battle_zones) the policy lets the
## card be played into. A press on any of the rules' zones (a click —
## hit-tested by BoardInputRouter.pointer_pressed against the zone's drawn
## rect, ahead of GUI picking, so a card on the slot cannot take it —, a
## zone slot click, the pad's A) is that zone's PLAY, which closes the stage
## once the policy accepts it: a press on an unlit one is a refused,
## signalled PLAY and the stage stays open. A card that has left the hand
## plays nothing and closes the stage (the router drops a PLAY whose card is
## gone).

const KIND := &"card_to_zone"


func _prompt_key() -> String:
	return "STR_GB_SELECT_ZONE"


func _kind() -> StringName:
	return KIND


func _offers(ctx: AskContext, zone: int) -> bool:
	return ctx.allows(_play(zone, BoardIntent.PROBE))


func _light(ctx: AskContext, zones: Array[int]) -> void:
	ctx.light_zone_slots(seat, zones)


## A press on one of the rules' zones of the seat's own board is its PLAY.
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	if gesture.target != BoardGesture.Target.ZONE or gesture.seat != seat or gesture.index not in valid:
		return null
	return _play(gesture.index, gesture.source)


func stage(intent: BoardIntent, _ctx: AskContext) -> BoardAsk:
	return null if intent.kind == BoardIntent.Kind.PLAY else self


## The PLAY of the card into `zone`.
func _play(zone: int, source: StringName) -> BoardIntent:
	return BoardIntent.play(seat, CardEnums.ActionType.PLAY_BATTLE, card_id, zone, source)
