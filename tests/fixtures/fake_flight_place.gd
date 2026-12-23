extends FlightPlace

## A test FlightPlace (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): it holds nothing on any
## board, poses every card at `rect` (unshown when `shown` is false), and
## writes each call into `calls` ("hold leaving", "pose arriving 0",
## "take_off 1", "land 0", "heard land 0" — a leaving end told its card
## landed, `LeavingHold.landed` —, "reset", "animate 0.100"), so FlightQueue suites
## see exactly what the queue asked of a place. `stand_in`, when set, is
## what `take_off` hands over (once). With `moves`, a shown pose has an
## in-place motion (`FlightPose.animate`) that ends when the test emits
## `moved`.

## The in-place motion `animate` started ends (the test emits it).
signal moved

## Where every card of this place stands.
var rect := Rect2(100, 100, 75, 105)
## Whether the place is shown.
var shown := true
## Every call, in order.
var calls: Array[String] = []
## A log several places may share (assign the same Array), each call as
## "<label> <call>", to see the order across places.
var journal: Array[String] = []
var label: String = ""

## Every leg held, in order.
var legs: Array[FlightLeg] = []
## The card `take_off` hands over as its stand-in (then cleared), or null.
var stand_in: Control = null
## Whether a shown pose moves the card in place (`animate`).
var moves := false
## What `is_viewers_side` answers (the base's default: true).
var viewers_side := true


func hold(leg: FlightLeg) -> FlightHold:
	legs.append(leg)
	_note("hold %s" % _end(leg))
	if leg.leaving:
		return FakeLeaving.new(self, leg)
	return FakeArriving.new(self, leg)


func _reset() -> void:
	_note("reset")


func is_viewers_side() -> bool:
	return viewers_side


## The calls whose text starts with `prefix`.
func calls_of(prefix: String) -> Array[String]:
	var out: Array[String] = []
	for made in calls:
		if made.begins_with(prefix):
			out.append(made)
	return out


func pose_of(leg: FlightLeg, k: int) -> FlightPose:
	_note("pose %s %d" % [_end(leg), k])
	var pose := FlightPose.at_rect(rect)
	pose.shown = shown and rect.has_area()
	if moves and pose.shown:
		pose.animate = play_motion
	return pose


## A pose's `animate`: notes the duration asked for; ends on `moved`.
func play_motion(duration: float) -> Signal:
	_note("animate %.3f" % duration)
	return moved


## What `take_off` hands over: `stand_in`, once.
func hand_over(k: int) -> Control:
	_note("take_off %d" % k)
	var handed := stand_in
	stand_in = null
	return handed


func note_land(k: int) -> void:
	_note("land %d" % k)


func note_heard_land(k: int) -> void:
	_note("heard land %d" % k)


func _note(made: String) -> void:
	calls.append(made)
	journal.append("%s %s" % [label, made])


static func _end(leg: FlightLeg) -> String:
	return "leaving" if leg.leaving else "arriving"


class FakeLeaving:
	extends LeavingHold

	func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
		super(at, of_leg)

	func pose(k: int) -> FlightPose:
		return place.call(&"pose_of", leg, k)

	func _take_off(k: int) -> Control:
		return place.call(&"hand_over", k)

	func _landed(k: int) -> void:
		place.call(&"note_heard_land", k)


class FakeArriving:
	extends ArrivingHold

	func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
		super(at, of_leg)

	func pose(k: int) -> FlightPose:
		return place.call(&"pose_of", leg, k)

	func _land(k: int) -> void:
		place.call(&"note_land", k)
