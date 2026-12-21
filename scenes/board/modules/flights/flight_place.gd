class_name FlightPlace
extends RefCounted

## One board place cards fly from and to — a hand, a deck, a discard pile,
## a zone, a strategy zone, the monster, the rage stack — as FlightQueue sees
## it (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265). The seam behind the queue:
## the queue keeps the choreography (timing, groups, stagger, Showcase,
## flips, speed); each place keeps its own holds, stand-ins and counts.
##
## Adapters: `PlayerBoard.flight_place(area, index)` (the board, through
## `LegacyPlace` while the place kinds migrate), the replay viewer's hand
## panels (`LegacyPlace` with its claims, until its HandPanelPlace) and the
## tests' FakePlace. Every real place passes
## tests/unit/board/test_flight_place_contract.gd.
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
## ArrivingHold for an arriving one.
func hold(leg: FlightLeg) -> FlightHold:
	if leg.leaving:
		return LeavingHold.new(self, leg)
	return ArrivingHold.new(self, leg)


## Drop every hold and show everything (FlightQueue.clear).
func reset() -> void:
	epoch += 1
	_reset()


## What `reset` drops, for an adapter.
func _reset() -> void:
	pass
