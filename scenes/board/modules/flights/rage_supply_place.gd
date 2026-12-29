class_name RageSupplyPlace
extends FlightPlace

## A seat's rage supply (off the field, 6.2) as a flight place
## (`PlayerBoard.flight_place` of LogPlace.AREA_RAGE_SUPPLY;
## docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#266): where rage cards fly onto
## the stack from (fading in) and off it to (fading out). It holds nothing:
## the board draws no supply.
##
## Its pose is its stack's supply pose (`RagePlace.supply_pose`: toward the
## seat, unseen) for the card's slot: for a card flying on, the slot it
## lands on (`RagePlace.landing_slot`); for one flying off, read as it takes
## off, the slot it left. Taking off, it hands FlightQueue its stand-in, a
## rage-card face there, unseen.
##
## Not shown (its stack is not shown): every pose is unshown and nothing is
## stood in for.

## The stack the supply's cards fly onto and off.
var stack: RagePlace


func _init(of_stack: RagePlace) -> void:
	stack = of_stack


## On its stack's side.
func is_viewers_side() -> bool:
	return stack.is_viewers_side()


func _leaving_hold(leg: FlightLeg) -> LeavingHold:
	return Leaving.new(self, leg)


func _arriving_hold(leg: FlightLeg) -> ArrivingHold:
	return Arriving.new(self, leg)


## A leaving end: the cards fly onto the stack, each from the supply of its
## slot.
class Leaving:
	extends LeavingHold

	## The RageSupplyPlace this hold is on.
	func _supply() -> RageSupplyPlace:
		return place as RageSupplyPlace

	func pose(k: int) -> FlightPose:
		var rage_stack := _supply().stack
		return rage_stack.supply_pose(rage_stack.landing_slot(leg.flight, k))

	## Card `k`'s face, unseen where it starts (none at speed Off or for a
	## stack not shown).
	func _take_off(k: int) -> Control:
		return FlightPlace.stand_in_if_shown(self, k, RagePlace.stand_in_face)


## An arriving end: the cards fly off the stack, each fading out at the
## supply of the slot it left.
class Arriving:
	extends ArrivingHold

	## The RageSupplyPlace this hold is on.
	func _supply() -> RageSupplyPlace:
		return place as RageSupplyPlace

	func pose(_k: int) -> FlightPose:
		var rage_stack := _supply().stack
		return rage_stack.supply_pose(rage_stack.next_slot())
