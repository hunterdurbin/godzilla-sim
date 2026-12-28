class_name FlightPose
extends RefCounted

## Where a card of a flight stands at one end, and how it looks there: what
## a place answers `FlightHold.pose(k)` with
## (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265). A plain record.

const CardScript := preload("res://scenes/cards/card.gd")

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
## The place's in-place motion there, or an empty Callable for none:
## `func(duration: float, make_tween: Callable = Callable()) -> Signal`. The
## place plays it for `duration` seconds (FlightQueue scales it by speed) on
## a tween from `make_tween` (`func(node: Node) -> Tween`: FlightQueue's,
## which follow its catch-up factor; unset, the place's own) and the signal
## reports its end;
## an empty Signal when nothing plays (the card lands at once). Only a
## shown pose has one, and nothing asks for it at speed Off (§ T4). The one
## today: a shuffle's jostle on the deck (DeckPlace.jostle,
## hunterdurbin/godzilla-sim-issue-tracker#266).
var animate: Callable = Callable()


## A pose filling `global_rect` (no turn, no scale); shown when the rect
## has an area.
static func at_rect(global_rect: Rect2) -> FlightPose:
	var pose := FlightPose.new()
	pose.xf = Transform2D(0.0, global_rect.position)
	pose.size = global_rect.size
	pose.shown = global_rect.has_area()
	return pose


## Where `card` (a hand card, a hand-panel card) stands now and how it
## shows: its global transform and size, its card data, face down or up;
## shown while it is visible in the tree.
static func of_card(card: Control) -> FlightPose:
	var pose := FlightPose.new()
	pose.xf = card.get_global_transform()
	pose.size = card.size
	pose.card_data = card.card_data if "card_data" in card else {}
	pose.face_down = shows_face_down(card)
	pose.shown = card.is_visible_in_tree()
	return pose


## Whether `card` is a Card (Card.tscn) showing face down.
static func shows_face_down(card: Control) -> bool:
	var shown_card := card as CardScript
	return shown_card != null and shown_card.is_face_down


## The global rect of a pose made by `at_rect`.
func rect() -> Rect2:
	return Rect2(xf.origin, size)


## The global transform that stands a card of `natural` size here: `xf`,
## scaled from `size` to it.
func card_xf(natural: Vector2) -> Transform2D:
	return xf * Transform2D(0.0, size / natural, 0.0, Vector2.ZERO)
