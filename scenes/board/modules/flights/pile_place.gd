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
## took it away already (a host or solo board) or not yet (a client). By
## default it counts them (`shown_count`: the deck, the rage stack); a pile
## that keeps more of a leaving card (the discard pile: the card) overrides
## `_on_leaving` / `_on_took_off`.
##
## Arriving: the pile leaves each card out until it lands (`_incoming`), so
## a card that reaches it unanimated meanwhile still shows.
##
## A card that comes back (an activation of a card on the pile) never
## leaves: its holds keep nothing, and it is left out only from its
## take-off until it lands (a Showcase's take-off notes it incoming, keyed
## as its landing is: both ends share the flight).

## The pile's look changed: the board redraws it.
signal changed

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The board whose pile this is.
var board: PlayerBoardScript
## The cards flying to the pile (or away and coming back) that have not
## landed yet, in the order noted.
var _incoming: Array[Incoming] = []
## How many cards flights will take off the pile and have not yet (a
## counting pile's: the default `_on_leaving` / `_on_took_off`).
var _leaving_count: int = 0


func _init(on_board: PlayerBoardScript) -> void:
	board = on_board


## On its board's side: the board's `is_viewers_board`.
func is_viewers_side() -> bool:
	return board.is_viewers_board()


func _leaving_hold(leg: FlightLeg) -> LeavingHold:
	return Leaving.new(self, leg)


func _arriving_hold(leg: FlightLeg) -> ArrivingHold:
	return Arriving.new(self, leg)


## An adapter that keeps more clears it, then calls this.
func _reset() -> void:
	_incoming.clear()
	_leaving_count = 0
	changed.emit()


## `synced` (the pile's count in the last synced state) as a counting pile
## shows it now: with the cards still to take off it that it no longer
## holds, and without the ones still flying to it.
func shown_count(synced: int) -> int:
	return maxi(0, synced + _leaving_count - _incoming.size())


## Where card `k` of `flight` stands among the incoming cards (0 = the
## first noted), or -1 when it is not incoming.
func incoming_index(flight: Dictionary, k: int) -> int:
	for i in range(_incoming.size()):
		if _incoming[i].is_card(flight, k):
			return i
	return -1


## Where card `k` of leaving end `held` stands on the pile. For an adapter.
func _leaving_pose(_held: LeavingHold, _k: int) -> FlightPose:
	return FlightPose.new()


## Where card `k` of arriving end `held` lands on the pile, read live. For
## an adapter.
func _arriving_pose(_held: ArrivingHold, _k: int) -> FlightPose:
	return FlightPose.new()


## Flights will take the cards of `leg` off the pile: by default it counts
## them until each takes off (`_on_took_off`).
func _on_leaving(leg: FlightLeg) -> void:
	_leaving_count += leg.ids().size()
	changed.emit()


## Card `k` of leaving end `held` took off: by default the pile stops
## counting it and stands nothing in. Returns its stand-in, or null.
func _on_took_off(_held: LeavingHold, _k: int) -> Control:
	_leaving_count = maxi(0, _leaving_count - 1)
	changed.emit()
	return null


## Arriving end `held` starts: the pile leaves each of its cards out until
## it lands (`_on_arrived`).
func _on_arriving(held: ArrivingHold) -> void:
	for k in range(held.leg.ids().size()):
		_incoming.append(Incoming.new(held.leg, k))
	changed.emit()


## Card `k` of arriving end `held` landed: the pile shows it again.
func _on_arrived(held: ArrivingHold, k: int) -> void:
	var i := incoming_index(held.leg.flight, k)
	if i >= 0:
		_incoming.remove_at(i)
	changed.emit()


## Card `k` of leaving end `held`, an activation's, took off: the pile
## leaves it out until it comes back (`_on_arrived` of the same flight).
func _on_away(held: LeavingHold, k: int) -> void:
	_incoming.append(Incoming.new(held.leg, k))
	changed.emit()


## A card flying to the pile: card `k` of a flight, and its id ("" for a
## card this viewer may not see). Both ends of a flight share its record,
## so an activation's take-off and landing name the same card.
class Incoming:
	extends RefCounted

	var flight: Dictionary
	var k: int
	var id: String

	func _init(of_leg: FlightLeg, card: int) -> void:
		flight = of_leg.flight
		k = card
		id = of_leg.id_at(card)

	## Whether this is card `card` of `of_flight`.
	func is_card(of_flight: Dictionary, card: int) -> bool:
		return is_same(flight, of_flight) and k == card


## A leaving end: the pile keeps its cards until each takes off.
class Leaving:
	extends LeavingHold

	## The PilePlace this hold is on.
	func _pile() -> PilePlace:
		return place as PilePlace

	func start() -> void:
		if not leg.comes_back():
			_pile()._on_leaving(leg)

	func pose(k: int) -> FlightPose:
		return _pile()._leaving_pose(self, k)

	## The pile stops keeping card `k` (an activation's card: the pile only
	## leaves it out until it comes back, with no stand-in).
	func _take_off(k: int) -> Control:
		if leg.comes_back():
			if leg.is_showcase():
				_pile()._on_away(self, k)
			return null
		return _pile()._on_took_off(self, k)


## An arriving end: the pile leaves its cards out until each lands.
class Arriving:
	extends ArrivingHold

	## The PilePlace this hold is on.
	func _pile() -> PilePlace:
		return place as PilePlace

	func start() -> void:
		if not leg.comes_back():
			_pile()._on_arriving(self)

	func pose(k: int) -> FlightPose:
		return _pile()._arriving_pose(self, k)

	func _land(k: int) -> void:
		if k >= 0 and k < leg.ids().size():
			_pile()._on_arrived(self, k)
