class_name FlightPose
extends RefCounted

## Where a card of a flight stands at one end, and how it looks there: what
## a place answers `FlightHold.pose(k)` with
## (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265). A plain record.

## The card's global transform: its top-left corner, turn and scale.
var xf: Transform2D = Transform2D.IDENTITY
## The card's size before `xf` scales it.
var size: Vector2 = Vector2.ZERO
## A live Control to follow while flying to it (a hand card as the fan
## settles, the field card a Showcase lands on), or null. Read it as late as
## it is used: it may be freed mid-flight.
var follow: Control = null
## The card as the place shows it ({} when the place does not know it).
var card_data: Dictionary = {}
## Whether the card shows face down there.
var face_down: bool = false
## How opaque the card shows there.
var alpha: float = 1.0
## Whether the place is shown: false lands the card with no flight.
var shown: bool = false
## Whether the place moves the card itself in place (no travel).
var animate: bool = false


## A pose filling `global_rect` (no turn, no scale); shown when the rect
## has an area.
static func at_rect(global_rect: Rect2) -> FlightPose:
	var pose := FlightPose.new()
	pose.xf = Transform2D(0.0, global_rect.position)
	pose.size = global_rect.size
	pose.shown = global_rect.has_area()
	return pose


## The global rect of a pose made by `at_rect`.
func rect() -> Rect2:
	return Rect2(xf.origin, size)
