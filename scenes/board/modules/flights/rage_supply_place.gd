class_name RageSupplyPlace
extends FlightPlace

## A seat's rage supply (off the field, 6.2) as a flight place
## (`PlayerBoard.flight_place` of LogPlace.AREA_RAGE_SUPPLY;
## docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#266): where rage cards fly onto
## the stack from (fading in) and off it to (fading out). It holds nothing:
## the board draws no supply.
##
## Its pose is its stack's slot for the card (RagePlace), a short way toward
## the seat's side of the table (down the screen for the near board, up it
## for the mirrored one), at alpha 0: for a card flying on, the slot it
## lands on (`RagePlace.landing_slot`); for one flying off, read as it takes
## off, the slot it left. Taking off, it hands FlightQueue its stand-in, a
## rage-card face there, unseen.
##
## Not shown (its stack is not shown): every pose is unshown and nothing is
## stood in for.

## How far toward the seat the supply sits from the stack, over a stack
## card's height.
const TOWARD_SEAT := 0.8

## The stack the supply's cards fly onto and off.
var stack: RagePlace


func _init(of_stack: RagePlace) -> void:
	stack = of_stack


func _leaving_hold(leg: FlightLeg) -> LeavingHold:
	return Leaving.new(self, leg)


func _arriving_hold(leg: FlightLeg) -> ArrivingHold:
	return Arriving.new(self, leg)


## Stack slot `slot`, toward the seat, unseen.
func pose_at(slot: int) -> FlightPose:
	var out := stack.slot_pose(slot)
	var mirrored := is_instance_valid(stack.board) and stack.board.is_mirrored
	var toward_seat := out.size.y * (-TOWARD_SEAT if mirrored else TOWARD_SEAT)
	out.xf = out.xf.translated(Vector2(0.0, toward_seat))
	out.alpha = 0.0
	return out


## A leaving end: the cards fly onto the stack, each from below its slot.
class Leaving:
	extends LeavingHold

	## The RageSupplyPlace this hold is on.
	func _supply() -> RageSupplyPlace:
		return place as RageSupplyPlace

	func pose(k: int) -> FlightPose:
		return _supply().pose_at(_supply().stack.landing_slot(leg.flight, k))

	## Card `k`'s face, unseen where it starts. None without a stage (speed
	## Off) or for a stack not shown.
	func _take_off(k: int) -> Control:
		if leg.stage == null:
			return null
		var stood := pose(k)
		return RagePlace.stand_in_face(leg.stage, stood) if stood.shown else null


## An arriving end: the cards fly off the stack, each fading out below the
## slot it left.
class Arriving:
	extends ArrivingHold

	## The RageSupplyPlace this hold is on.
	func _supply() -> RageSupplyPlace:
		return place as RageSupplyPlace

	func pose(_k: int) -> FlightPose:
		return _supply().pose_at(_supply().stack.next_slot())
