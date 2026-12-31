class_name DeckPlace
extends PilePlace

## PlayerBoard's main deck as a flight place (`PlayerBoard.flight_place` of
## LogPlace.AREA_DECK; docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): its leaving and arriving
## cards, what its count shows (`shown_count`; the board draws it on
## `changed`) and a shuffle's jostle
## (hunterdurbin/godzilla-sim-issue-tracker#266). A PilePlace: the holds,
## the incoming cards, the leaving count (`shown_count`) and `changed` are
## the base's, the poses this pile's.
##
## Leaving: the deck keeps counting each card until it takes off
## (hunterdurbin/godzilla-sim-issue-tracker#239 row 11), whether the state
## took it away already (a host or solo board) or not yet (a client).
##
## Arriving: the deck leaves each card out of its count until it lands (a
## card put on it, shuffled in, a destroy's redirect to its bottom).
##
## A card that comes back (an activation of a card on the deck) never
## leaves: it is left out only from its take-off until it lands. A reveal
## and a shuffle (KIND_FLIP, KIND_JOSTLE) hold nothing either.
##
## A shuffle jostles the deck in place (CardFlight.CAUSE_DECK_SHUFFLE,
## hunterdurbin/godzilla-sim-issue-tracker#248): its leaving pose's
## `animate` is its pile's `DeckPile.jostle`, which FlightQueue plays for as
## long as it says; `reset` stops a jostle playing.
##
## Stand-ins: none. The deck shows no card, only backs and a count, so
## nothing of it stands where a leaving card was: FlightQueue draws the
## flying card itself at take-off, at the deck's pose, face down unless the
## flight is revealed, as it did before the seam.
##
## Not shown (the deck is not visible in the tree): every pose is unshown,
## so a flight to or from it lands with no flight, a reveal on it flips
## nothing, a shuffle jostles nothing, and a Showcase from it takes the
## queue's own path for a card with no start (a token's: it grows into view
## mid-board).


func _reset() -> void:
	super()
	if is_instance_valid(board) and board.deck_pile():
		board.deck_pile().stop_jostle()


## Where a card stands on the deck: the deck's rect, face down; unshown,
## with no rect, when the deck is not shown.
func pose_at() -> FlightPose:
	var display: Control = board.deck_display() if is_instance_valid(board) else null
	if display == null or not display.is_visible_in_tree():
		return FlightPose.new()
	var out := FlightPose.at_rect(display.get_global_rect())
	out.face_down = true
	return out


## The deck's rect, face down; a shuffle's jostles the deck in place
## (`animate`).
func _leaving_pose(held: LeavingHold, _k: int) -> FlightPose:
	var out := pose_at()
	if out.shown and held.leg.kind == FlightQueue.KIND_JOSTLE:
		out.animate = board.deck_pile().jostle
	return out


## The deck's rect, face down (a hidden area).
func _arriving_pose(_held: ArrivingHold, _k: int) -> FlightPose:
	return pose_at()
