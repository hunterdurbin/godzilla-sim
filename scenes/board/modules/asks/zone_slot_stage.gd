class_name ZoneSlotStage
extends PlayStage

## The slot pick of a battle card: the card is picked (CardPickStage), and
## the player presses the zone of their own board to play it into. A
## PlayStage of kind `card_to_zone`
## (hunterdurbin/godzilla-sim-issue-tracker#260).
##
## Opening gets the hand out of the board's way (the placing seat's hand
## collapses) and lights the rules' zones (AskContext.battle_zones) the
## policy lets the card be played into. A press on any of the rules' zones
## (a click — hit-tested by BoardInputRouter.pointer_pressed ahead of GUI
## picking, so a card on the slot cannot take it —, a zone slot click, the
## pad's A) is that zone's PLAY, which closes the stage once the policy
## accepts it: a press on an unlit one is a refused, signalled PLAY and the
## stage stays open. A card that has left the hand plays nothing and closes
## the stage (the router drops a PLAY whose card is gone).

const KIND := &"card_to_zone"

## The card being placed (per-copy id; "" for none: the battle-card zones).
var card_id: String = ""
## The zones (0-based) the rules let it be played into.
var valid: Array[int] = []


func _init(player_id: int, placed_id: String, valid_zones: Array) -> void:
	super(player_id)
	card_id = placed_id
	valid.assign(valid_zones)


func _prompt_key() -> String:
	return "STR_GB_SELECT_ZONE"


func _open(ctx: AskContext) -> void:
	ctx.collapse_hand_for_placement(seat)
	ctx.unlight_hand(seat)


func _render_stage(ctx: AskContext) -> AskView:
	var offered: Array[int] = []
	for zone in valid:
		if ctx.allows(_play(zone, BoardIntent.PROBE)):
			offered.append(zone)
	ctx.light_zone_slots(seat, offered)
	var view := AskView.new()
	view.kind = KIND
	view.board_pid = seat
	view.offered = offered
	view.takes_zone_slots = true
	# A strategy slot click does nothing while the card is placed.
	view.takes_strategy_slots = true
	return view


## A press on one of the rules' zones of the seat's own board is its PLAY.
func intent_for(gesture: BoardGesture, _ctx: AskContext) -> BoardIntent:
	if gesture.target != BoardGesture.Target.ZONE or gesture.seat != seat or gesture.index not in valid:
		return null
	return _play(gesture.index, gesture.source)


func stage(intent: BoardIntent, _ctx: AskContext) -> BoardAsk:
	return null if intent.kind == BoardIntent.Kind.PLAY else self


func _clear_stage(ctx: AskContext) -> void:
	var none: Array[int] = []
	ctx.light_zone_slots(seat, none)
	ctx.restore_hands()


func _play(zone: int, source: StringName) -> BoardIntent:
	return BoardIntent.play(seat, CardEnums.ActionType.PLAY_BATTLE, card_id, zone, source)
