class_name LegacyPlace
extends FlightPlace

## Migration only (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): a board place behind the
## place seam that still calls one of the twelve PlayerBoard flight methods
## the ratchet bans (check_flight_place_methods.py), `flight_rect`. Every
## place kind has its own adapter now (T4a: the hand — HandPlace —, the
## discard pile — DiscardPlace — and the deck — DeckPlace; T4b: the rage
## stack and its supply — RagePlace, RageSupplyPlace —, zones and strategy
## zones — FieldPlace —, the monster — MonsterPlace — and the monster deck
## — MonsterDeckPlace), so `PlayerBoard.flight_place` makes one only for an
## area no flight names today; this class and `flight_rect` go with
## hunterdurbin/godzilla-sim-issue-tracker#266 step 5.
##
## It holds nothing and stands nothing in: both ends pose the board's raw
## geometry (`FlightPose.at_rect` of `flight_rect`), which FlightQueue fits
## a card in.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The board this place is on.
var board: PlayerBoardScript
## The LogPlace area and index.
var area: String
var index: int


func _init(on_board: PlayerBoardScript, at_area: String, at_index: int) -> void:
	board = on_board
	area = at_area
	index = at_index


func _leaving_hold(leg: FlightLeg) -> LeavingHold:
	return Leaving.new(self, leg)


func _arriving_hold(leg: FlightLeg) -> ArrivingHold:
	return Arriving.new(self, leg)


## The board's raw geometry of this place.
func rect_pose() -> FlightPose:
	return FlightPose.at_rect(board.flight_rect(area, index) if is_instance_valid(board) else Rect2())


## A leaving end: the place's rect.
class Leaving:
	extends LeavingHold

	func pose(_k: int) -> FlightPose:
		return (place as LegacyPlace).rect_pose()


## An arriving end: the place's rect, face down in a hidden area.
class Arriving:
	extends ArrivingHold

	func pose(_k: int) -> FlightPose:
		var out := (place as LegacyPlace).rect_pose()
		out.face_down = LogPlace.is_hidden_area(leg.location)
		return out
