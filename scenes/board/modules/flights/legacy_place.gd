class_name LegacyPlace
extends FlightPlace

## Migration only (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): a board place behind the
## place seam that still calls PlayerBoard's flight methods — the nine of
## the twelve the ratchet bans (check_flight_place_methods.py) that still
## exist (`hold_count`, `hold_arrivals`, `hold_departures`, `release_departure`,
## `land_arrival`, `release_flight_holds`, `flight_rect`, `flight_target`,
## `field_card`) exactly as FlightQueue called them before the seam, so the
## board looks the same. Each place kind moves into its own adapter in turn
## (T4a: the hand — HandPlace, done — discard, deck; T4b: zones, strategy
## zones, monster, rage), and then this class and the methods go.
##
## Until then the queue still makes the stand-ins (a card leaving the
## field) and fits a card in a pose's rect: these poses are the board's raw
## geometry (`FlightPose.at_rect` of `flight_rect`), and `take_off` returns
## no stand-in.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The board this place is on.
var board: PlayerBoardScript
## The LogPlace area and index (zone 0-7, strategy zone 0-2, the zone a
## monster flight names; -1 for a pile).
var area: String
var index: int


func _init(on_board: PlayerBoardScript, at_area: String, at_index: int) -> void:
	board = on_board
	area = at_area
	index = at_index


func hold(leg: FlightLeg) -> FlightHold:
	if leg.leaving:
		var leaving := Leaving.new(self, leg)
		leaving.start()
		return leaving
	var arriving := Arriving.new(self, leg)
	arriving.start()
	return arriving


func _reset() -> void:
	if is_instance_valid(board):
		board.release_flight_holds()


## The board's raw geometry of this place.
func rect_pose() -> FlightPose:
	return FlightPose.at_rect(board.flight_rect(area, index) if is_instance_valid(board) else Rect2())


## A leaving end: the pile keeps counting its cards until each takes off
## (`hold_count`) and the discard pile keeps showing them (`hold_departures`).
class Leaving:
	extends LeavingHold

	func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
		super(at, of_leg)

	## The LegacyPlace this hold is on.
	func _legacy() -> LegacyPlace:
		return place as LegacyPlace

	func start() -> void:
		var legacy := _legacy()
		if leg.comes_back() or not is_instance_valid(legacy.board):
			return
		if not leg.is_stack:
			legacy.board.hold_count(legacy.area, leg.ids().size())
			legacy.board.hold_departures(legacy.area, leg.ids())

	## The place's rect.
	func pose(_k: int) -> FlightPose:
		return _legacy().rect_pose()

	func _take_off(k: int) -> Control:
		var legacy := _legacy()
		if leg.is_stack or not is_instance_valid(legacy.board):
			return null
		var id := _id(k)
		if leg.kind == FlightQueue.KIND_SHOWCASE and leg.comes_back():
			# An activation's card hides at its place only once it takes off.
			legacy.board.hold_arrivals(legacy.area, [id], false, legacy.index)
			return null
		legacy.board.hold_count(legacy.area, -1)
		# A card off the discard pile: the pile stops showing it now.
		legacy.board.release_departure(legacy.area, id)
		return null

	func _id(k: int) -> String:
		var ids := leg.ids()
		return str(ids[k]) if k >= 0 and k < ids.size() else ""


## An arriving end: the pile or field place leaves its cards out until each
## lands (`hold_arrivals`).
class Arriving:
	extends ArrivingHold

	func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
		super(at, of_leg)

	## The LegacyPlace this hold is on.
	func _legacy() -> LegacyPlace:
		return place as LegacyPlace

	func start() -> void:
		var legacy := _legacy()
		if is_instance_valid(legacy.board) and not leg.comes_back():
			legacy.board.hold_arrivals(legacy.area, leg.ids(), leg.kind == FlightQueue.KIND_SHOWCASE,
					legacy.index)

	## A Showcase's field place: its rect, the field card it lands on and the
	## card that card stands for. Anything else: its rect.
	func pose(_k: int) -> FlightPose:
		var legacy := _legacy()
		var out := legacy.rect_pose()
		out.face_down = LogPlace.is_hidden_area(leg.location)
		if leg.kind == FlightQueue.KIND_SHOWCASE and is_instance_valid(legacy.board):
			out.follow = legacy.board.flight_target(legacy.area, legacy.index)
			out.card_data = legacy.board.field_card(legacy.area, legacy.index)
		return out

	func _land(k: int) -> void:
		var legacy := _legacy()
		if not is_instance_valid(legacy.board):
			return
		var ids := leg.ids()
		var landing: Array = ids if leg.is_stack else ids.slice(k, k + 1)
		for id: Variant in landing:
			legacy.board.land_arrival(legacy.area, str(id), legacy.index)
