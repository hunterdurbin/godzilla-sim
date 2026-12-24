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
## `moved`. With `stands_in`, a leaving hold stands its first card in when
## it starts, as a real place does (`FlightQueue.stand_in` at `rect`,
## waiting in the place: it follows `rect`, `FlightPlace.follow_layout`),
## and hands it over at take-off — unless `forgets_stand_in`: then it never
## does (a broken place, for the Quiet board's safety net).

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
## Whether a leaving hold stands its first card in when it starts.
var stands_in := false
## Whether that stand-in is never handed over (a broken place).
var forgets_stand_in := false
## The stand-ins made when a hold started, in order.
var stood_in: Array[Control] = []


func hold(leg: FlightLeg) -> FlightHold:
	legs.append(leg)
	_note("hold %s" % _end(leg))
	if leg.leaving:
		var held := FakeLeaving.new(self, leg)
		if stands_in and leg.stage != null and shown:
			held.stand_in = FlightQueue.stand_in(leg, leg.id_at(0), {}, false, FlightPose.at_rect(rect))
			stood_in.append(held.stand_in)
			_wait(held.stand_in, rect_pose) # a method Callable: no cycle
		return held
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


## Where a waiting stand-in stands now: `rect`.
func rect_pose() -> FlightPose:
	return FlightPose.at_rect(rect)


## A pose's `animate`: notes the duration asked for; ends on `moved`.
func play_motion(duration: float, _make_tween: Callable = Callable()) -> Signal:
	_note("animate %.3f" % duration)
	return moved


## What `take_off` hands over: `stand_in`, once; else the hold's own
## (`stands_in`), unless `forgets_stand_in`.
func hand_over(k: int, held: Control) -> Control:
	_note("take_off %d" % k)
	if stand_in == null and held != null and not forgets_stand_in:
		_stop_waiting(held)
		return held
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

	## The card stood in when the hold started (`stands_in`), or null.
	var stand_in: Control = null

	func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
		super(at, of_leg)

	func pose(k: int) -> FlightPose:
		return place.call(&"pose_of", leg, k)

	func _take_off(k: int) -> Control:
		var held: Control = stand_in if k == 0 and is_instance_valid(stand_in) else null
		return place.call(&"hand_over", k, held)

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
