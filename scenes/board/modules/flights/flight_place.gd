class_name FlightPlace
extends RefCounted

## One board place cards fly from and to — a hand, a deck, a discard pile,
## a zone, a strategy zone, the monster, the rage stack — as FlightQueue sees
## it (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265). The seam behind the queue:
## the queue keeps the choreography (timing, groups, stagger, Showcase,
## flips, speed); each place keeps its own holds, stand-ins and counts.
##
## Adapters: `PlayerBoard.flight_place(area, index)` (the board: its hand
## is a BoardHandPlace, its piles PilePlaces — its discard pile a
## DiscardPlace, its deck a DeckPlace, its rage stack a RagePlace —, its
## rage supply a RageSupplyPlace, each zone and strategy zone a
## FieldPlace and the monster a MonsterPlace, sharing the board's
## FieldHolds, and its monster deck a MonsterDeckPlace: a place for every
## LogPlace area), the replay viewer's hand panels (HandPanelPlace; both
## hands share HandPlace) and the tests' FakePlace. Every real place passes
## tests/unit/board/test_flight_place_contract.gd.
##
## A place is named by its LogPlace location (`FlightQueue.places`,
## `FlightLeg.location`); on a board, `flight_place` takes that location's
## area and index (the board is its seat). A place reads where it is from
## the leg it holds.
##
## Rules: each card `k` of a hold takes off at most once and lands at most
## once; a second call, or a call on a hold made before `reset`, does
## nothing (this base keeps the epoch). A place that is not shown poses
## `shown = false`, and its card lands with no flight.

## Bumped by `reset`: a hold made before it does nothing.
var epoch: int = 0


## A flight's end at this place, in the frame it is queued: start holding
## it (the pile keeps counting a card until it takes off, hides a card
## until it lands). Returns a LeavingHold for a leaving end, an
## ArrivingHold for an arriving one, made by the adapter's
## `_leaving_hold` / `_arriving_hold` and started (`FlightHold.start`).
func hold(leg: FlightLeg) -> FlightHold:
	var held: FlightHold = null
	if leg.leaving:
		held = _leaving_hold(leg)
	else:
		held = _arriving_hold(leg)
	held.start()
	return held


## The hold of leaving end `leg` at this place, not started yet. For an
## adapter.
func _leaving_hold(leg: FlightLeg) -> LeavingHold:
	return LeavingHold.new(self, leg)


## The hold of arriving end `leg` at this place, not started yet. For an
## adapter.
func _arriving_hold(leg: FlightLeg) -> ArrivingHold:
	return ArrivingHold.new(self, leg)


## Whether this place is on the viewer's side (its board's
## `PlayerBoard.is_viewers_board`: see `PlayerBoard.viewer_seat` for who
## sets the viewer): the queue copies it to each leg it
## holds (`FlightLeg.is_viewers_side`), and the flight cards stood in or
## drawn for it take it as their `Card.is_viewers_card` (custom card-back
## mode 1, "myself only"; hunterdurbin/godzilla-sim-issue-tracker#302).
## True by default: a card no board owns (a fake place).
func is_viewers_side() -> bool:
	return true


## Drop every hold and show everything (FlightQueue.clear).
func reset() -> void:
	epoch += 1
	_reset()


## What `reset` drops, for an adapter.
func _reset() -> void:
	pass


## Card `k` of leaving end `held` stood in where it stood: `make(stage,
## pose)`, under the leg's stage at the hold's pose. Null without a stage
## (speed Off, `FlightLeg.stage`: no pose is asked) or for a pose not shown
## (nothing is made). For an adapter's `take_off`.
static func stand_in_if_shown(held: LeavingHold, k: int, make: Callable) -> Control:
	if held.leg.stage == null:
		return null
	var stood := held.pose(k)
	return make.call(held.leg.stage, stood) if stood.shown else null
