class_name DiscardPlace
extends PilePlace

## PlayerBoard's discard pile as a flight place (`PlayerBoard.flight_place`
## of LogPlace.AREA_DISCARD; docs/architecture/maintainability-patterns.md
## § T4, hunterdurbin/godzilla-sim-issue-tracker#265): its leaving and
## arriving cards, its stand-ins and what its count and top card show
## (`shown_pile`; the board draws it on `changed`). A PilePlace: the
## holds, the incoming cards and `changed` are the base's, the leaving
## cards and the stand-ins this pile's.
##
## Leaving: the pile keeps showing each card, counted and on top, until it
## takes off (hunterdurbin/godzilla-sim-issue-tracker#239 row 11, #248),
## whether the state took it away already (a host or solo board) or not yet
## (a client). The pile is public, so every id is known. At take-off it
## hands FlightQueue its stand-in, a face-up card where the pile showed it,
## which the queue flies on: fitted to the pile for a direct flight,
## card-shaped for a Showcase (a play from the discard pile), as the queue
## drew them itself before the seam. None at speed Off (the leg has no
## stage then).
##
## Arriving: the pile leaves each card out of its count and top card until
## it lands, so a card that reaches it unanimated meanwhile still shows on
## top.
##
## A card that comes back (an activation of a card in the pile) never
## leaves: it is left out only from its take-off until it lands.
##
## Not shown (the pile is not visible in the tree): every pose is unshown
## and nothing is stood in for, so a direct flight lands with no flight. A
## Showcase from it takes the queue's own path for a card with no start (a
## token's: it grows into view mid-board), as one from a hidden hand does.

## The cards flights will take off the pile and have not yet, in the order
## held (each with its "id").
var _leaving: Array[Dictionary] = []


func _reset() -> void:
	_leaving.clear()
	super()


## `pile` (the discard pile in the last synced state, bottom first) as the
## pile shows it now: with the cards still to take off it that it no longer
## holds, and without the ones still flying to it.
func shown_pile(pile: Array[Dictionary]) -> Array[Dictionary]:
	var shown := pile.duplicate()
	for card in _leaving:
		var id := str(card.get("id", ""))
		if id.is_empty() or _last_index_of(shown, id) < 0:
			shown.append(card)
	for flying in _incoming:
		var i := _last_index_of(shown, flying.id)
		if i >= 0:
			shown.remove_at(i)
	return shown


## Where a card stands on the pile: its rect, card-shaped for a Showcase
## (`as_card`); unshown, with no rect, when the pile is not shown.
func pose_at(as_card: bool) -> FlightPose:
	var display: Control = board.discard_display if is_instance_valid(board) else null
	if display == null or not display.is_visible_in_tree():
		return FlightPose.new()
	var rect := display.get_global_rect()
	return FlightPose.at_rect(FlightQueue.card_rect_in(rect) if as_card else rect)


## The pile shows the cards of `leg` until each takes off (it keeps the
## cards, not a count).
func _on_leaving(leg: FlightLeg) -> void:
	for raw_id: Variant in leg.ids():
		var id := str(raw_id)
		var card := StateCodec.id_to_card(id)
		card["id"] = id
		_leaving.append(card)
	changed.emit()


## The pile stops showing card `k` and stands it in where it showed. No
## stand-in without a stage (speed Off) or for a pile not shown.
func _on_took_off(held: LeavingHold, k: int) -> Control:
	var id := held.leg.id_at(k)
	var card: Dictionary = {}
	for i in range(_leaving.size()):
		if str(_leaving[i].get("id", "")) == id:
			card = _leaving[i]
			_leaving.remove_at(i)
			break
	changed.emit()
	return stand_in_if_shown(held, k, func(stage: Node, stood: FlightPose) -> Control:
		return FlightQueue.stand_in(stage, id, card, false, held.leg.is_viewers, stood))


## The pile's rect, card-shaped for a Showcase (a play from the pile).
func _leaving_pose(held: LeavingHold, _k: int) -> FlightPose:
	return _pose_for(held.leg)


## The pile's rect, face up (a public pile); card-shaped for a Showcase
## (an activation's card coming back to the pile).
func _arriving_pose(held: ArrivingHold, _k: int) -> FlightPose:
	return _pose_for(held.leg)


## Either end of `leg` on the pile: card-shaped for a Showcase.
func _pose_for(leg: FlightLeg) -> FlightPose:
	return pose_at(leg.is_showcase())


## The index of the last card of `cards` with instance id `id`; for a blank
## id ("", a card this viewer may not see), the last card. -1 for none.
static func _last_index_of(cards: Array, id: String) -> int:
	if id.is_empty():
		return cards.size() - 1
	for i in range(cards.size() - 1, -1, -1):
		if str(cards[i].get("id", "")) == id:
			return i
	return -1
