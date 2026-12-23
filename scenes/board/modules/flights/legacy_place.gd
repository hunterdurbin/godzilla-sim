class_name LegacyPlace
extends FlightPlace

## Migration only (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): a board place behind the
## place seam that still calls PlayerBoard's flight methods — the six of
## the twelve the ratchet bans (check_flight_place_methods.py) that still
## exist (`hold_arrivals`, `land_arrival`, `release_flight_holds`,
## `flight_rect`, `flight_target`, `field_card`) exactly as FlightQueue
## called them before the seam, so the board looks the same. Each place
## kind moves into its own adapter in turn (T4a, done: the hand —
## HandPlace —, the discard pile — DiscardPlace — and the deck —
## DeckPlace; T4b: the rage stack and its supply — RagePlace,
## RageSupplyPlace —, zones and strategy zones — FieldPlace —, done; the
## monster and the monster deck left), and then this class and the methods
## go.
##
## Until then the queue still makes the monster's stand-ins and fits a card
## in a pose's rect: these poses are the board's raw geometry
## (`FlightPose.at_rect` of `flight_rect`), and `take_off` returns no
## stand-in. Only the monster holds its arriving cards (`holds_cards`):
## the monster deck shows no card a flight could hide.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The board this place is on.
var board: PlayerBoardScript
## The LogPlace area and index (the monster: the zone a flight names; -1
## for the monster deck).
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


## Whether this place hides its arriving cards on the board: the
## monster's (PlayerBoard.hold_arrivals is the monster's only).
func holds_cards() -> bool:
	return area == LogPlace.AREA_MONSTER and is_instance_valid(board)


## The board's raw geometry of this place.
func rect_pose() -> FlightPose:
	return FlightPose.at_rect(board.flight_rect(area, index) if is_instance_valid(board) else Rect2())


## A leaving end: the place keeps showing its cards (the queue stands in
## the monster's).
class Leaving:
	extends LeavingHold

	## The LegacyPlace this hold is on.
	func _legacy() -> LegacyPlace:
		return place as LegacyPlace

	## The place's rect.
	func pose(_k: int) -> FlightPose:
		return _legacy().rect_pose()

	func _take_off(k: int) -> Control:
		var legacy := _legacy()
		if leg.is_stack or not is_instance_valid(legacy.board):
			return null
		var id := leg.id_at(k)
		if leg.kind == FlightQueue.KIND_SHOWCASE and leg.comes_back() and legacy.holds_cards():
			# An activation's card hides at its place only once it takes off.
			legacy.board.hold_arrivals(legacy.area, [id], false, legacy.index)
		return null

## An arriving end: the monster leaves its cards out until each lands
## (`hold_arrivals`).
class Arriving:
	extends ArrivingHold

	## The LegacyPlace this hold is on.
	func _legacy() -> LegacyPlace:
		return place as LegacyPlace

	func start() -> void:
		var legacy := _legacy()
		if legacy.holds_cards() and not leg.comes_back():
			legacy.board.hold_arrivals(legacy.area, leg.ids(), leg.kind == FlightQueue.KIND_SHOWCASE,
					legacy.index)

	## A Showcase's monster: its rect, the monster card it lands on and the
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
		if not legacy.holds_cards():
			return
		var ids := leg.ids()
		var landing: Array = ids if leg.is_stack else ids.slice(k, k + 1)
		for id: Variant in landing:
			legacy.board.land_arrival(legacy.area, str(id), legacy.index)
