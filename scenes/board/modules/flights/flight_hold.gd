class_name FlightHold
extends RefCounted

## A place's hold on one end of one flight (`FlightPlace.hold`;
## docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): a LeavingHold or an
## ArrivingHold.

var place: FlightPlace
var leg: FlightLeg
## The place's epoch when this hold was made (`FlightPlace.reset`).
var _epoch: int


func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
	place = at
	leg = of_leg
	_epoch = at.epoch


## Where card `k` stands now at this end. Never null.
func pose(_k: int) -> FlightPose:
	return FlightPose.new()


## Whether the place was reset since this hold was made.
func is_stale() -> bool:
	return place.epoch != _epoch
