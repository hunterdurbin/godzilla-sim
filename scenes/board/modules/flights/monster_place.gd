class_name MonsterPlace
extends FieldPlace

## The invading monster of PlayerBoard's as a flight place
## (`PlayerBoard.flight_place` of LogPlace.AREA_MONSTER, whatever zone the
## flight names; docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#266). A FieldPlace — its
## stand-ins, their depth, its holds in the board's FieldHolds, the fit of
## a card in a slot — with three differences:
##
## - One place, whatever zone a flight names (FieldHolds' single monster
##   key, index -1): the monster stands in one zone at a time.
## - Its poses stand in the zone a flight names (CardFlight: the zone the
##   monster left or reached, 0-7; `pose_for`), not where the monster
##   stands now (with no zone, where it stands now).
## - Its card is the board's monster card (`slot_card`), wherever it
##   stands.
##
## A step onto the other seat's board (the victory step into the
## opponent's zone 8): that board's zone holds the card it lands on, and
## this place hides the monster too, from the hold's start until the card
## lands at the other end (`LeavingHold.landed`; decision 7 of
## hunterdurbin/godzilla-sim-issue-tracker#266, replacing FlightQueue's
## `Entry.source_hold`) — the board's own state may already draw it in its
## own zone 8.
##
## Not shown (the board is not visible in the tree): every pose is unshown
## and nothing is stood in, so a card lands with no flight.


func _init(on_board: PlayerBoardScript, shared: FieldHolds) -> void:
	super(on_board, shared, LogPlace.AREA_MONSTER, -1, null)


func _leaving_hold(leg: FlightLeg) -> LeavingHold:
	return MonsterLeaving.new(self, leg)


## The zone `held` names (its location's index, the zone the monster left
## or reached), the monster fitted in it; with no zone, in the zone the
## monster stands in now. Unshown when the board is not shown.
func pose_for(held: FlightLeg) -> FlightPose:
	return fitted_pose(zone_rect(held.index()))


## Zone `zone`'s global rect (0-7), or, for -1, that of the zone the
## monster stands in now; empty when the board is not shown or has no such
## zone.
func zone_rect(zone: int) -> Rect2:
	if not is_instance_valid(board) or not board.is_visible_in_tree():
		return Rect2()
	var rects: Array[Rect2] = board.log_location_rects(LogPlace.AREA_ZONE, zone, false) \
			if zone >= 0 else board.log_location_rects(LogPlace.AREA_MONSTER, -1, false)
	return rects[0] if not rects.is_empty() else Rect2()


## The board's monster card, or null when it has none.
func slot_card() -> Control:
	if not is_instance_valid(board) or not is_instance_valid(board.monster_card):
		return null
	return board.monster_card


## A leaving end: a FieldPlace's, and a step onto the other seat's board
## hides the monster here until it lands there.
class MonsterLeaving:
	extends FieldPlace.Leaving

	func start() -> void:
		super()
		if _crosses_seats():
			var monster := _field()
			monster.holds.hold(monster.area, monster.index, leg.ids(), false)

	## The monster shows here again (a stack: every card, as one).
	func _on_landed(k: int) -> void:
		if not _crosses_seats():
			return
		var monster := _field()
		var ids := leg.ids()
		var landing: Array = ids if leg.is_stack else ids.slice(k, k + 1)
		for id: Variant in landing:
			monster.holds.land(monster.area, monster.index, str(id))

	## Whether the flight lands on the other seat's board.
	func _crosses_seats() -> bool:
		return not leg.comes_back() and LogPlace.side_of(leg.from()) != LogPlace.side_of(leg.to())
