class_name MonsterDeckPlace
extends FlightPlace

## PlayerBoard's monster deck as a flight place (`PlayerBoard.flight_place`
## of LogPlace.AREA_MONSTER_DECK; docs/architecture/maintainability-patterns.md
## § T4, hunterdurbin/godzilla-sim-issue-tracker#266 decision 6). It holds
## nothing: the monster deck shows backs and a count read from the state,
## and no card a flight could hide, so nothing waits for a take-off or a
## landing and nothing is stood in (FlightQueue draws the flying card at
## its pose, as it did before the seam).
##
## Poses: the monster deck's rect (PlayerBoard.monster_info_display), face
## down (a hidden area).
##
## Not shown (the monster deck is not visible in the tree): every pose is
## unshown, so a flight to it lands with no flight, and a Showcase from it
## (a monster's play) takes the queue's path for a card with no start (a
## token's: it grows into view mid-board), as from a hidden deck.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The board whose monster deck this is.
var board: PlayerBoardScript


func _init(on_board: PlayerBoardScript) -> void:
	board = on_board


## On its board's side: the board's `is_viewers_board`.
func is_viewers_side() -> bool:
	return board.is_viewers_board()


func _leaving_hold(leg: FlightLeg) -> LeavingHold:
	return Leaving.new(self, leg)


func _arriving_hold(leg: FlightLeg) -> ArrivingHold:
	return Arriving.new(self, leg)


## Where a card stands on the monster deck: its rect, face down; unshown,
## with no rect, when it is not shown.
func pose_at() -> FlightPose:
	var display: Control = board.monster_info_display if is_instance_valid(board) else null
	if display == null or not display.is_visible_in_tree():
		return FlightPose.new()
	var out := FlightPose.at_rect(display.get_global_rect())
	out.face_down = true
	return out


## A leaving end: the monster deck's pose; nothing is stood in.
class Leaving:
	extends LeavingHold

	func pose(_k: int) -> FlightPose:
		return (place as MonsterDeckPlace).pose_at()


## An arriving end: the monster deck's pose; nothing is held.
class Arriving:
	extends ArrivingHold

	func pose(_k: int) -> FlightPose:
		return (place as MonsterDeckPlace).pose_at()
