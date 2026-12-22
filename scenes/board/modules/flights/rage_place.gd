class_name RagePlace
extends PilePlace

## PlayerBoard's rage stack as a flight place (`PlayerBoard.flight_place`
## of LogPlace.AREA_RAGE; docs/architecture/maintainability-patterns.md
## § T4, hunterdurbin/godzilla-sim-issue-tracker#266): its leaving and
## arriving rage cards, their stand-ins and how many cards the stack shows
## (`shown_count`; the board draws its faces and badge on `changed`). A
## PilePlace: the holds, the incoming cards and `changed` are the base's,
## the leaving count, the slots and the stand-ins this pile's. The supply
## the cards fly from and to is its RageSupplyPlace.
##
## Leaving (a decrease, the start-phase reset): the stack keeps counting
## each card until it takes off, then hands FlightQueue its stand-in, a
## rage-card face (GLOSSARY Rage card) on the slot it left.
##
## Arriving (an increase): the stack leaves each card out of its count until
## it lands. Each card lands on its own slot up the stack, read live from
## its order among the incoming cards (`_slot_of`): above the cards shown
## and those flying in before it, wherever they are, so the cards of a group
## land one above another and a later group above them. Rage cards share
## one id (CardFlight.RAGE_CARD_ID), so each incoming card is keyed by its
## hold and its index (`_incoming_key`).
##
## Not shown (the stack is not visible in the tree): every pose is unshown
## and nothing is stood in for, so a rage card lands with no flight.

## How many cards flights will take off the stack and have not yet.
var _leaving_count: int = 0
## The arriving holds with a card still to land, oldest first: the supply
## finds a card's slot through them (`landing_slot`).
var _arrivals: Array[ArrivingHold] = []


func _reset() -> void:
	_leaving_count = 0
	_arrivals.clear()
	super()


## `synced` (the rage in the last synced state) as the stack shows it now:
## with the cards still to take off it that it no longer holds, and
## without the ones still flying to it.
func shown_count(synced: int) -> int:
	return maxi(0, synced + _leaving_count - _incoming.size())


## Where stack slot `slot` is (0 = the bottom card), face up; unshown, with
## no rect, when the stack is not shown.
func slot_pose(slot: int) -> FlightPose:
	return FlightPose.at_rect(board.rage_card_rect(maxi(0, slot)) if is_instance_valid(board)
			else Rect2())


## The slot just above the cards the stack shows now
## (`PlayerBoard.rage_stack_count`).
func next_slot() -> int:
	return board.rage_stack_count() if is_instance_valid(board) else 0


## The slot card `k` of `flight` lands on (a flight it holds an arriving
## end of); for a flight it does not hold, the slot above the cards shown.
func landing_slot(flight: Dictionary, k: int) -> int:
	for held in _arrivals:
		if is_same(held.leg.flight, flight):
			return _slot_of(held, k)
	return next_slot()


## A rage-card face standing where `pose` says, its opacity, on top of
## `stage` (a stand-in FlightQueue flies on and frees). For the rage places.
static func stand_in_face(stage: Node, pose: FlightPose) -> Control:
	var face := PlayerBoardScript.make_rage_face()
	face.top_level = true
	face.z_index = FlightQueue.FLY_Z
	face.size = pose.size
	face.modulate.a = pose.alpha
	stage.add_child(face)
	FlightQueue.put_card(face, pose.xf)
	return face


## The slot card `k` of arriving end `held` lands on: above the cards shown
## and the ones incoming before it.
func _slot_of(held: ArrivingHold, k: int) -> int:
	return next_slot() + maxi(0, _incoming.find(_incoming_key(held, k)))


## The stack counts the cards of `leg` until each takes off.
func _note_leaving(leg: FlightLeg) -> void:
	_leaving_count += leg.ids().size()
	changed.emit()


## The stack stops counting card `k` and stands it in on the slot it left.
## No stand-in without a stage (speed Off) or for a stack not shown.
func _took_off(held: LeavingHold, k: int) -> Control:
	_leaving_count = maxi(0, _leaving_count - 1)
	changed.emit()
	if held.leg.stage == null:
		return null
	var stood := held.pose(k)
	return stand_in_face(held.leg.stage, stood) if stood.shown else null


## The top card of the stack; once it took off, the slot it left (the one
## just above what the stack shows).
func _leaving_pose(held: LeavingHold, k: int) -> FlightPose:
	return slot_pose(next_slot() - (0 if held.has_taken_off(k) else 1))


## Its own slot up the stack (`_slot_of`).
func _arriving_pose(held: ArrivingHold, k: int) -> FlightPose:
	return slot_pose(_slot_of(held, k))


## Card `k` of arriving end `held`, as only it is keyed.
func _incoming_key(held: ArrivingHold, k: int) -> String:
	return "%d:%d" % [held.get_instance_id(), k]


func _note_arriving(held: ArrivingHold) -> void:
	_arrivals.append(held)
	super(held)


## Card `k` of arriving end `held` landed; the hold's last card drops it
## from `_arrivals`.
func _note_arrived(held: ArrivingHold, k: int) -> void:
	super(held, k)
	for i in range(held.leg.ids().size()):
		if not held.has_landed(i):
			return
	_arrivals.erase(held)
