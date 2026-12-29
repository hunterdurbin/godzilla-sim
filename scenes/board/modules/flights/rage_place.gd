class_name RagePlace
extends PilePlace

## PlayerBoard's rage stack as a flight place (`PlayerBoard.flight_place`
## of LogPlace.AREA_RAGE; docs/architecture/maintainability-patterns.md
## § T4, hunterdurbin/godzilla-sim-issue-tracker#266): its leaving and
## arriving rage cards, their stand-ins and how many cards the stack shows
## (`shown_count`; the board draws its faces and badge on `changed`). A
## PilePlace: the holds, the incoming cards, the leaving count and
## `changed` are the base's, the slots, the supply's pose and the stand-ins
## this pile's. The supply the cards fly from and to is its
## RageSupplyPlace, which this place poses (`supply_pose`).
##
## Leaving (a decrease, the start-phase reset): the stack keeps counting
## each card until it takes off, then hands FlightQueue its stand-in, a
## rage-card face (GLOSSARY Rage card) on the slot it left.
##
## Arriving (an increase): the stack leaves each card out of its count until
## it lands. Each card lands on its own slot up the stack, read live from
## its order among the incoming cards (`landing_slot`): above the cards
## shown and those flying in before it, wherever they are, so the cards of
## a group land one above another and a later group above them.
##
## Not shown (the stack is not visible in the tree): every pose is unshown
## and nothing is stood in for, so a rage card lands with no flight.

## How far toward the seat the supply sits from the stack, over a stack
## card's height (`supply_pose`).
const SUPPLY_TOWARD_SEAT := 0.8


## Where stack slot `slot` is (0 = the bottom card), face up; unshown, with
## no rect, when the stack is not shown.
func slot_pose(slot: int) -> FlightPose:
	return FlightPose.at_rect(board.rage_card_rect(maxi(0, slot)) if is_instance_valid(board)
			else Rect2())


## Where the supply (off the field, 6.2) is for stack slot `slot`: a short
## way toward the seat's side of the table from it (down the screen for the
## near board, up it for the mirrored one), unseen (alpha 0).
func supply_pose(slot: int) -> FlightPose:
	var out := slot_pose(slot)
	var mirrored := is_instance_valid(board) and board.is_mirrored
	var toward_seat := out.size.y * (-SUPPLY_TOWARD_SEAT if mirrored else SUPPLY_TOWARD_SEAT)
	out.xf = out.xf.translated(Vector2(0.0, toward_seat))
	out.alpha = 0.0
	return out


## The slot just above the cards the stack shows now
## (`PlayerBoard.rage_stack_count`).
func next_slot() -> int:
	return board.rage_stack_count() if is_instance_valid(board) else 0


## The slot card `k` of `flight` lands on: above the cards shown and the
## ones incoming before it. For a card not incoming (landed, or a flight it
## does not hold), the slot above the cards shown.
func landing_slot(flight: Dictionary, k: int) -> int:
	return next_slot() + maxi(0, incoming_index(flight, k))


## A rage-card face standing where `pose` says, its opacity, on top of
## `stage` (a stand-in FlightQueue flies on and frees). For the rage places.
static func stand_in_face(stage: Node, pose: FlightPose) -> Control:
	var face := PlayerBoardScript.make_rage_face()
	face.top_level = true
	face.z_index = BoardZ.FLIGHT_STAND_IN
	face.add_to_group(FlightQueue.FLIGHT_CARD_GROUP)
	face.size = pose.size
	face.modulate.a = pose.alpha
	stage.add_child(face)
	FlightQueue.put_card(face, pose.xf)
	return face


## The stack stops counting card `k` and stands it in on the slot it left.
func _on_took_off(held: LeavingHold, k: int) -> Control:
	super(held, k)
	return stand_in_if_shown(held, k, stand_in_face)


## The top card of the stack; once it took off, the slot it left (the one
## just above what the stack shows).
func _leaving_pose(held: LeavingHold, k: int) -> FlightPose:
	return slot_pose(next_slot() - (0 if held.has_taken_off(k) else 1))


## Its own slot up the stack (`landing_slot`).
func _arriving_pose(held: ArrivingHold, k: int) -> FlightPose:
	return slot_pose(landing_slot(held.leg.flight, k))
