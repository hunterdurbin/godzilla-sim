class_name ArrivingHold
extends FlightHold

## The end a flight's cards land on (`FlightPlace.hold` of an arriving leg;
## docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): the place leaves each card
## out until it lands. Its `pose` is read live while a card lands (it
## follows the hand fan, the field card).

var _landed: Dictionary[int, bool] = {}


func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
	super(at, of_leg)


## Card `k` landed: the place shows it, its counts catch up. At most once
## per card; nothing after the place's `reset`.
func land(k: int) -> void:
	if is_stale() or _landed.has(k):
		return
	_landed[k] = true
	_land(k)


## Whether card `k` landed.
func has_landed(k: int) -> bool:
	return _landed.has(k)


## What `land` does, for an adapter.
func _land(_k: int) -> void:
	pass
