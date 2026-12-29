class_name FlightLeg
extends RefCounted

## One end of one card flight, as FlightQueue hands it to the place at that
## end (`FlightPlace.hold`; docs/architecture/maintainability-patterns.md
## § T4, hunterdurbin/godzilla-sim-issue-tracker#265): where the cards
## leave or land, which cards, and the flight it belongs to. A plain
## record: the queue fills it, the place reads it.

## The flight (CardFlight), as queued for this board's seat.
var flight: Dictionary
## The location (LogPlace) of this end: the flight's `from` for a leaving
## end, its `to` for an arriving one.
var location: Dictionary
## Whether this is the end the cards leave from.
var leaving: bool
## The flight's animation kind (FlightQueue.KIND_*).
var kind: String
## Whether the cards fly as one stack, the top one drawn (a field move;
## FlightQueue.Entry.is_stack): the whole stack leaves and lands as card 0.
var is_stack: bool
## The node the queue draws flying cards under (its board): a place puts the
## stand-ins it makes there (`FlightQueue.make_card`). Null: the place makes
## none (a leg only read as a record, FlightQueue.Entry; the queue clears it
## when it lands a card at speed Off, `FlightQueue._take_off_place`). A plain parent
## node, not § T4's rejected Stage seam (2D tweens vs VR 3D).
var stage: Node
## A field move whose stack an earlier queued flight is still taking to
## this end (the next step of a multi-zone advance; FlightQueue.Entry.next):
## that flight's card flies on as this one's, so the place stands nothing
## in for it (hunterdurbin/godzilla-sim-issue-tracker#266). The queue sets
## it on a leaving end before `FlightPlace.hold`.
var taken_on: bool = false
## Whether this end's place is on the viewer's side, as the place answers
## it (`FlightPlace.is_viewers_side`): the stand-ins made for it take it as
## their `Card.is_viewers_card` (`FlightQueue.stand_in`;
## hunterdurbin/godzilla-sim-issue-tracker#302). The queue sets it before
## `FlightPlace.hold`; true (a card no board owns) until then.
var is_viewers_side: bool = true


func _init(of_flight: Dictionary, at: Dictionary, is_leaving: bool, animation_kind: String,
		as_stack: bool, on_stage: Node = null) -> void:
	flight = of_flight
	location = at
	leaving = is_leaving
	kind = animation_kind
	is_stack = as_stack
	stage = on_stage


## The flight's card ids, in the order they fly ("" for a card this seat
## may not see).
func ids() -> Array:
	return flight.get(CardFlight.KEY_CARD_IDS, [])


## Card `k`'s id ("" past the flight's cards, or for a card this seat may
## not see).
func id_at(k: int) -> String:
	var all := ids()
	return str(all[k]) if k >= 0 and k < all.size() else ""


func side() -> int:
	return LogPlace.side_of(location)


func area() -> String:
	return LogPlace.area_of(location)


func index() -> int:
	return LogPlace.index_of(location)


func from() -> Dictionary:
	return flight.get(CardFlight.KEY_FROM, {})


func to() -> Dictionary:
	return flight.get(CardFlight.KEY_TO, {})


func cause() -> String:
	return str(flight.get(CardFlight.KEY_CAUSE, ""))


## A resolving ability's card, a reveal, a shuffle: from = to, the cards
## never leave their place.
func comes_back() -> bool:
	return LogPlace.same(from(), to())


## A Showcase (a play, an activation: FlightQueue.KIND_SHOWCASE): the card
## shows mid-board before it lands.
func is_showcase() -> bool:
	return kind == FlightQueue.KIND_SHOWCASE
