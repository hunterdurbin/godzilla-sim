class_name PilePlace
extends FlightPlace

## A pile of PlayerBoard's as a flight place: its main deck (DeckPlace), its
## discard pile (DiscardPlace) and its rage stack (RagePlace)
## (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#266). Each shows a count (and the
## discard pile a top card) that its board draws on `changed`; the holds
## and the rules they share live here, what differs per pile in each.
##
## Leaving: the pile keeps each card until it takes off
## (hunterdurbin/godzilla-sim-issue-tracker#239 row 11), whether the state
## took it away already (a host or solo board) or not yet (a client). What
## it keeps of a leaving card (a count, the card) is the pile's own
## (`_note_leaving`, `_took_off`).
##
## Arriving: the pile leaves each card out until it lands (`_incoming`), so
## a card that reaches it unanimated meanwhile still shows.
##
## A card that comes back (an activation of a card on the pile) never
## leaves: its holds keep nothing, and it is left out only from its
## take-off until it lands (a Showcase's take-off notes it incoming).

## The pile's look changed: the board redraws it.
signal changed

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The board whose pile this is.
var board: PlayerBoardScript
## The cards flying to the pile (or away and coming back) that have not
## landed yet, by their key (`_incoming_key`: the card's id, "" for a card
## this viewer may not see).
var _incoming: Array[String] = []


func _init(on_board: PlayerBoardScript) -> void:
	board = on_board


func _leaving_hold(leg: FlightLeg) -> LeavingHold:
	return Leaving.new(self, leg)


func _arriving_hold(leg: FlightLeg) -> ArrivingHold:
	return Arriving.new(self, leg)


## An adapter that keeps more clears it, then calls this.
func _reset() -> void:
	_incoming.clear()
	changed.emit()


## Where card `k` of leaving end `held` stands on the pile. For an adapter.
func _leaving_pose(_held: LeavingHold, _k: int) -> FlightPose:
	return FlightPose.new()


## Where card `k` of arriving end `held` lands on the pile, read live. For
## an adapter.
func _arriving_pose(_held: ArrivingHold, _k: int) -> FlightPose:
	return FlightPose.new()


## Flights will take the cards of `leg` off the pile: it keeps them until
## each takes off (`_took_off`). For an adapter.
func _note_leaving(_leg: FlightLeg) -> void:
	pass


## Card `k` of leaving end `held` took off: the pile no longer keeps it.
## Returns its stand-in, or null. For an adapter.
func _took_off(_held: LeavingHold, _k: int) -> Control:
	return null


## The key card `k` of arriving end `held` is noted incoming by: its id.
## An adapter whose cards share one id gives each its own.
func _incoming_key(held: ArrivingHold, k: int) -> String:
	return held.leg.id_at(k)


## Arriving end `held` starts: the pile leaves each of its cards out until
## it lands (`_note_arrived`).
func _note_arriving(held: ArrivingHold) -> void:
	for k in range(held.leg.ids().size()):
		_incoming.append(_incoming_key(held, k))
	changed.emit()


## Card `k` of arriving end `held` landed: the pile shows it again.
func _note_arrived(held: ArrivingHold, k: int) -> void:
	_incoming.erase(_incoming_key(held, k))
	changed.emit()


## Card `id` of an activation took off the pile: the pile leaves it out
## until it comes back (`_note_arrived`).
func _note_away(id: String) -> void:
	_incoming.append(id)
	changed.emit()


## A leaving end: the pile keeps its cards until each takes off.
class Leaving:
	extends LeavingHold

	## The PilePlace this hold is on.
	func _pile() -> PilePlace:
		return place as PilePlace

	func start() -> void:
		if not leg.comes_back():
			_pile()._note_leaving(leg)

	func pose(k: int) -> FlightPose:
		return _pile()._leaving_pose(self, k)

	## The pile stops keeping card `k` (an activation's card: the pile only
	## leaves it out until it comes back, with no stand-in).
	func _take_off(k: int) -> Control:
		if leg.comes_back():
			if leg.kind == FlightQueue.KIND_SHOWCASE:
				_pile()._note_away(leg.id_at(k))
			return null
		return _pile()._took_off(self, k)


## An arriving end: the pile leaves its cards out until each lands.
class Arriving:
	extends ArrivingHold

	## The PilePlace this hold is on.
	func _pile() -> PilePlace:
		return place as PilePlace

	func start() -> void:
		if not leg.comes_back():
			_pile()._note_arriving(self)

	func pose(k: int) -> FlightPose:
		return _pile()._arriving_pose(self, k)

	func _land(k: int) -> void:
		if k >= 0 and k < leg.ids().size():
			_pile()._note_arrived(self, k)
