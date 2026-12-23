class_name FieldPlace
extends FlightPlace

## A zone or a strategy zone of PlayerBoard's as a flight place
## (`PlayerBoard.flight_place` of LogPlace.AREA_ZONE / AREA_STRATEGY;
## docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#266): its stand-ins, their
## depth and the fit of a card in its slot. What it holds goes in the
## board's FieldHolds, which every field place shares (an index of -1 holds
## the whole area; the strategy badge counts the area; stand-in depth
## counts across the area).
##
## Index -1 (a play from under a strategy card whose zone is unknown): the
## area's shown slots taken together, with no Slot of its own.
##
## Poses: a card fitted in the slot, centred, as big as fits, turned -90°
## in a landscape slot as a strategy card is (`fitted_xf`,
## Slot._fit_card_in_slot), face up (the field is public).
##
## Leaving: when the hold starts, each card is stood in for at the slot,
## face up, so the slot still shows it until its flight takes off (the
## board's state may already have taken it away; earlier groups may still be
## playing), and `take_off` hands that stand-in over
## (hunterdurbin/godzilla-sim-issue-tracker#245). A stack (a field move;
## `FlightLeg.is_stack`) is stood in for once, as its top card, unless an
## earlier flight is still taking it here (`FlightLeg.taken_on`: that
## flight's card flies on). A later flight's cards stand under the ones
## already there or over it (`depth`: a stand-in at index -1 stands over
## every place of the area — a stack played from under a strategy card that
## has left, after that card's own flight from its slot), the top card (the
## first id) on top: by z_index,
## as a top_level card's draw order does not follow the tree's. At speed Off
## (the leg has no stage) nothing is stood in, and a card stood in at
## enqueue is freed as it takes off.
##
## Arriving: the card on top of the slot hides while its id is held there
## (FieldHolds), and shows again as it lands (a stack lands whole). A
## Showcase's play shows the card under it meanwhile (an Evolve's base
## card), and its pose follows the slot's card, with the card it stands for
## (the synced top card).
##
## A card that comes back (an activation of a card on the field) never
## leaves: nothing is stood in, and it hides at its slot only from its
## take-off until it lands.
##
## Not shown (the board is not visible in the tree): every pose is unshown
## and nothing is stood in, so a card lands with no flight.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")
## The areas a FieldPlace is a place of.
const AREAS: Array[String] = [LogPlace.AREA_ZONE, LogPlace.AREA_STRATEGY]

## The board whose zone or strategy zone this is.
var board: PlayerBoardScript
## The zone's or strategy zone's Slot (null for index -1, the whole area):
## what `slot_card` reads.
var slot: Slot
## The board's field holds, shared by its field places.
var holds: FieldHolds
## The LogPlace area (AREA_ZONE, AREA_STRATEGY) and index (zone 0-7,
## strategy zone 0-2; -1 for the whole area).
var area: String
var index: int
## Stand-ins made and not taken off yet (`reset` frees them). Typed arrays
## may hold a freed card: read an element only after `is_instance_valid`,
## never into a typed variable.
var _waiting: Array[Control] = []


func _init(on_board: PlayerBoardScript, shared: FieldHolds, at_area: String, at_index: int,
		at_slot: Slot) -> void:
	board = on_board
	holds = shared
	area = at_area
	index = at_index
	slot = at_slot


## On its board's side: the board's `is_viewers_board`.
func is_viewers_side() -> bool:
	return board.is_viewers_board()


func _leaving_hold(leg: FlightLeg) -> LeavingHold:
	return Leaving.new(self, leg)


func _arriving_hold(leg: FlightLeg) -> ArrivingHold:
	return Arriving.new(self, leg)


func _reset() -> void:
	for i in range(_waiting.size()):
		if is_instance_valid(_waiting[i]):
			_waiting[i].queue_free()
	_waiting.clear()
	holds.forget_stand_ins(area, index)
	holds.drop(area, index)


## Where a card of `natural` size sits in a field slot's global `rect`:
## centred, as big as fits, turned -90° in a landscape slot as a strategy
## card is (Slot._fit_card_in_slot).
static func fitted_xf(rect: Rect2, natural: Vector2) -> Transform2D:
	if rect.size.x > rect.size.y:
		var s := minf(rect.size.x / natural.y, rect.size.y / natural.x)
		var drawn := Vector2(natural.y, natural.x) * s
		var corner := rect.position + (rect.size - drawn) / 2.0
		return Transform2D(-PI / 2.0, Vector2(s, s), 0.0, corner + Vector2(0.0, drawn.y))
	var scale := minf(rect.size.x / natural.x, rect.size.y / natural.y)
	var size := natural * scale
	return Transform2D(0.0, Vector2(scale, scale), 0.0, rect.position + (rect.size - size) / 2.0)


## The slot's global rect (the area's shown slots together for index -1,
## or a strategy slot not shown); empty when the board is not shown.
func slot_rect() -> Rect2:
	if not is_instance_valid(board) or not board.is_visible_in_tree():
		return Rect2()
	var rects := board.log_location_rects(area, index, false)
	if rects.is_empty():
		return Rect2()
	var out := rects[0]
	for r in rects:
		out = out.merge(r)
	return out


## Where a card stands in the slot: a card (FlightQueue.CARD_SIZE) fitted
## in it, face up; unshown when the slot is not.
func pose_at() -> FlightPose:
	return fitted_pose(slot_rect())


## Where a card of a flight held here (`held`, a leg of this place's)
## stands: the slot's pose (`pose_at`). MonsterPlace reads the zone the
## leg names.
func pose_for(_held: FlightLeg) -> FlightPose:
	return pose_at()


## A card (FlightQueue.CARD_SIZE) fitted in global `rect`, face up;
## unshown for a rect with no area.
static func fitted_pose(rect: Rect2) -> FlightPose:
	var out := FlightPose.new()
	if not rect.has_area():
		return out
	out.size = FlightQueue.CARD_SIZE
	out.xf = fitted_xf(rect, out.size)
	out.shown = true
	return out


## The card control on top of the slot (a zone's top battle card, a
## strategy card), or null: none, the monster's card (it stands in a zone
## slot but is the monster's place: MonsterPlace's `slot_card`), or index
## -1. The one read of a field slot's card (PlayerBoard's
## `_render_field_holds`, a Showcase's landing pose).
func slot_card() -> Control:
	if not is_instance_valid(slot) or not slot.has_card():
		return null
	var card := slot.get_card()
	return null if is_instance_valid(board) and card == board.monster_card else card


## `card_ids` are flying here (FieldHolds.hold at this place): the card on
## top hides until each lands (`land_id`); `show_under`, it shows the card
## under it meanwhile.
func hold_ids(card_ids: Array, show_under: bool) -> void:
	holds.hold(area, index, card_ids, show_under)


## Card `card_id` held here landed: it shows again (FieldHolds.land).
func land_id(card_id: String) -> void:
	holds.land(area, index, card_id)


## Card `k` of `held` (a leg held here) landed: it shows again; a stack
## (`FlightLeg.is_stack`) lands whole, every card as one.
func land_card(held: FlightLeg, k: int) -> void:
	var ids := held.ids()
	var landing: Array = ids if held.is_stack else ids.slice(k, k + 1)
	for id: Variant in landing:
		land_id(str(id))


## How far down a new stand-in here is drawn: under every stand-in here
## or over here that stands or flies from here still (not freed yet),
## across the area (FieldHolds.depth).
func depth() -> int:
	return holds.depth(area, index)


## Card `card_id` of `leg` stood in for at the slot (`stood`), under the
## stand-ins already here by `below`, on top of its stage: kept until it
## takes off.
func _stand_in(leg: FlightLeg, card_id: String, stood: FlightPose, below: int) -> Control:
	var fly := FlightQueue.stand_in(leg, card_id, {}, false, stood)
	fly.z_index = FlightQueue.FLY_Z - below
	_waiting.append(fly)
	holds.add_stand_in(area, index, fly, below)
	return fly


## Hand stand-in `fly` over as it takes off: no longer this place's to free.
## Freed instead at speed Off (`stage_gone`: no pose is asked, so it does
## not fly).
func _hand_over(fly: Control, stage_gone: bool) -> Control:
	_waiting.erase(fly)
	if stage_gone:
		fly.queue_free()
		return null
	return fly


## A leaving end: each card stood in for at the slot when the hold starts,
## handed over as it takes off.
class Leaving:
	extends LeavingHold

	## Each card's stand-in until it takes off, or null (as
	## FieldPlace._waiting: an element may be freed).
	var _stand_ins: Array[Control] = []

	## The FieldPlace this hold is on.
	func _field() -> FieldPlace:
		return place as FieldPlace

	func start() -> void:
		if leg.comes_back() or leg.taken_on or leg.stage == null:
			return
		var field := _field()
		var stood := field.pose_for(leg)
		if not stood.shown:
			return
		var below := field.depth()
		_stand_ins.resize(1 if leg.is_stack else leg.ids().size())
		for k in range(_stand_ins.size()):
			_stand_ins[k] = field._stand_in(leg, leg.id_at(k), stood, below + k)

	func pose(_k: int) -> FlightPose:
		return _field().pose_for(leg)

	## Its stand-in (an activation's card: none, and the card hides at its
	## slot until it comes back).
	func _take_off(k: int) -> Control:
		var field := _field()
		if leg.comes_back():
			if leg.is_showcase():
				field.hold_ids([leg.id_at(k)], false)
			return null
		if k < 0 or k >= _stand_ins.size() or not is_instance_valid(_stand_ins[k]):
			return null
		var fly := _stand_ins[k]
		_stand_ins[k] = null
		return field._hand_over(fly, leg.stage == null)


## An arriving end: the slot's top card hides while held, until it lands.
class Arriving:
	extends ArrivingHold

	## The FieldPlace this hold is on.
	func _field() -> FieldPlace:
		return place as FieldPlace

	func start() -> void:
		if not leg.comes_back():
			var field := _field()
			var show_under := leg.is_showcase()
			field.hold_ids(leg.ids(), show_under)

	## The slot's pose; a Showcase's follows the slot's card, with the card
	## it stands for.
	func pose(_k: int) -> FlightPose:
		var field := _field()
		var out := field.pose_for(leg)
		if leg.is_showcase():
			out.follow = field.slot_card()
			out.card_data = field.holds.top_card(field.area, field.index)
		return out

	## The slot shows card `k` again (a stack: every card, as one).
	func _land(k: int) -> void:
		_field().land_card(leg, k)
