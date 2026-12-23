class_name LeavingHold
extends FlightHold

## The end a flight's cards take off from (`FlightPlace.hold` of a leaving
## leg; docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): the place keeps showing
## each card until it takes off.

var _taken: Dictionary[int, bool] = {}
## The cards `landed` was told of.
var _heard: Dictionary[int, bool] = {}


func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
	super(at, of_leg)


## Card `k` leaves: the place stops showing it. Returns the card standing
## in for it where it stood (FlightQueue flies it on and frees it), or null.
## At most once per card; nothing after the place's `reset`. Always null
## for a leg taken on (`FlightLeg.taken_on`: the flight before it hands its
## card on); a stand-in the adapter made anyway is freed.
func take_off(k: int) -> Control:
	if is_stale() or _taken.has(k):
		return null
	_taken[k] = true
	var stand_in := _take_off(k)
	if stand_in and leg.taken_on:
		stand_in.queue_free()
		return null
	return stand_in


## Whether card `k` took off.
func has_taken_off(k: int) -> bool:
	return _taken.has(k)


## What `take_off` does, for an adapter.
func _take_off(_k: int) -> Control:
	return null


## Card `k` landed at the flight's other end (FlightQueue calls it after
## that end's `ArrivingHold.land`): a hook that does nothing by default.
## The monster's place shows its card again here after a step onto the
## other seat's board (the victory step; MonsterPlace,
## hunterdurbin/godzilla-sim-issue-tracker#266 decision 7). At most once
## per card; nothing after the place's `reset`.
func landed(k: int) -> void:
	if is_stale() or _heard.has(k):
		return
	_heard[k] = true
	_landed(k)


## What `landed` does, for an adapter.
func _landed(_k: int) -> void:
	pass
