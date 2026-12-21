class_name LeavingHold
extends FlightHold

## The end a flight's cards take off from (`FlightPlace.hold` of a leaving
## leg; docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): the place keeps showing
## each card until it takes off.

var _taken: Dictionary[int, bool] = {}


func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
	super(at, of_leg)


## Card `k` leaves: the place stops showing it. Returns the card standing
## in for it where it stood (FlightQueue flies it on and frees it), or null.
## At most once per card; nothing after the place's `reset`.
func take_off(k: int) -> Control:
	if is_stale() or _taken.has(k):
		return null
	_taken[k] = true
	return _take_off(k)


## Whether card `k` took off.
func has_taken_off(k: int) -> bool:
	return _taken.has(k)


## What `take_off` does, for an adapter.
func _take_off(_k: int) -> Control:
	return null
