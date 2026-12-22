class_name DeckPlace
extends PilePlace

## PlayerBoard's main deck as a flight place (`PlayerBoard.flight_place` of
## LogPlace.AREA_DECK; docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): its leaving and arriving
## cards, what its count shows (`shown_count`; the board draws it on
## `changed`) and a shuffle's jostle
## (hunterdurbin/godzilla-sim-issue-tracker#266). A PilePlace: the holds,
## the incoming cards and `changed` are the base's, the leaving count and
## the jostle this pile's.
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
## `animate` is `jostle`, which FlightQueue plays for as long as it says;
## `reset` settles a jostle playing.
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

## The jostle playing ended or was cut short (by a new jostle, by `reset`):
## every card back is back in place. What `jostle` returns.
signal settled

## A jostle: how far each card back slides (over the deck's width), and
## how many of the top ones slide.
const JOSTLE_SHIFT := 0.12
const JOSTLE_LAYERS := 8

## How many cards flights will take off the deck and have not yet.
var _leaving_count: int = 0
## The jostle playing, or null.
var _jostle: Tween = null


func _reset() -> void:
	_leaving_count = 0
	super()
	_settle()


## `deck_size` (the main deck in the last synced state) as the deck counts
## it now: with the cards still to take off it that it no longer holds, and
## without the ones still flying to it.
func shown_count(deck_size: int) -> int:
	return maxi(0, deck_size + _leaving_count - _incoming.size())


## Where a card stands on the deck: the deck's rect, face down; unshown,
## with no rect, when the deck is not shown.
func pose_at() -> FlightPose:
	var display: Control = board.deck_display() if is_instance_valid(board) else null
	if display == null or not display.is_visible_in_tree():
		return FlightPose.new()
	var out := FlightPose.at_rect(display.get_global_rect())
	out.face_down = true
	return out


## Jostle the deck for `duration` seconds (a shuffle; a FlightPose's
## `animate`): its shown card backs slide apart, every other one the other
## way, twice, and settle back. Returns `settled`, emitted when it ends; an
## empty Signal when the deck is not shown or `duration` is not positive
## (nothing plays: the card lands at once).
func jostle(duration: float) -> Signal:
	var display: Control = board.deck_display() if is_instance_valid(board) else null
	if display == null or not display.is_visible_in_tree() or duration <= 0.0:
		return Signal()
	_settle()
	var visible_backs: Array[Control] = []
	for back in board.deck_backs():
		if back.visible:
			visible_backs.append(back)
	visible_backs = visible_backs.slice(maxi(0, visible_backs.size() - JOSTLE_LAYERS))
	var amp := display.size.x * JOSTLE_SHIFT
	_jostle = board.create_tween()
	var step := duration / 5.0
	for swing: float in [1.0, -1.0, 0.6, -0.6, 0.0]:
		for j in range(visible_backs.size()):
			var shift := amp * swing * (1.0 if j % 2 == 0 else -1.0)
			var back := visible_backs[j]
			var slide := _jostle.parallel() if j > 0 else _jostle
			slide.tween_method(_shift_back.bind(back), back.offset_left, shift, step)
	_jostle.tween_callback(_settle)
	return settled


static func _shift_back(x: float, back: Control) -> void:
	back.offset_left = x
	back.offset_right = x


## Put every card back of the deck back in place (a jostle ended or cut
## short) and say so (`settled`); nothing when no jostle plays.
func _settle() -> void:
	if _jostle == null:
		return
	if _jostle.is_valid():
		_jostle.kill()
	_jostle = null
	if is_instance_valid(board):
		for back in board.deck_backs():
			_shift_back(0.0, back)
	settled.emit()


## The deck counts the cards of `leg` until each takes off.
func _note_leaving(leg: FlightLeg) -> void:
	_leaving_count += leg.ids().size()
	changed.emit()


## The deck stops counting card `k`. No stand-in (the deck shows no card).
func _took_off(_held: LeavingHold, _k: int) -> Control:
	_leaving_count = maxi(0, _leaving_count - 1)
	changed.emit()
	return null


## The deck's rect, face down; a shuffle's jostles the deck in place
## (`animate`).
func _leaving_pose(held: LeavingHold, _k: int) -> FlightPose:
	var out := pose_at()
	if out.shown and held.leg.kind == FlightQueue.KIND_JOSTLE:
		out.animate = jostle
	return out


## The deck's rect, face down (a hidden area).
func _arriving_pose(_held: ArrivingHold, _k: int) -> FlightPose:
	return pose_at()
