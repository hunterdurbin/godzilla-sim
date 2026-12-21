class_name LegacyPlace
extends FlightPlace

## Migration only (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): a board place behind the
## place seam that still calls PlayerBoard's twelve flight methods
## (`hold_count`, `hold_arrivals`, `hold_departures`, `release_departure`,
## `land_arrival`, `release_flight_holds`, `claim_hand_departures`,
## `claim_hand_arrivals`, `land_hand_card`, `flight_rect`, `flight_target`,
## `field_card`) exactly as FlightQueue called them before the seam, so the
## board looks the same. Each place kind moves into its own adapter in turn
## (T4a: hand, discard, deck; T4b: zones, strategy zones, monster, rage),
## and then this class and the twelve methods go.
##
## Until then the queue still makes the stand-ins (a card leaving a hand or
## the field) and fits a card in a pose's rect: these poses are the board's
## raw geometry (`FlightPose.at_rect` of `flight_rect`), and `take_off`
## returns no stand-in.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The board this place is on.
var board: PlayerBoardScript
## The LogPlace area and index (zone 0-7, strategy zone 0-2, the zone a
## monster flight names; -1 for a pile or the hand).
var area: String
var index: int
## Replay viewer: finds the hand cards a flight lands as,
## `(seat: int, card_ids: Array) -> Array[Control]` (null for a card not
## shown), each hidden with `PlayerBoard.hide_for_flight`. Unset on a game
## board (`PlayerBoard.claim_hand_arrivals`).
var claim_hand: Callable
## Replay viewer: where the cards leaving a hand take off from,
## `(seat: int, card_ids: Array) -> Array[Dictionary]` in the form of
## `PlayerBoard.claim_hand_departures`. Unset on a game board.
var claim_hand_departures: Callable
## Whether a hand card missing when its flight is queued is looked for
## again later that frame (a client's cards appear when the broadcast's
## state applies). The replay viewer's hand panels are already built.
var late_claim: bool = true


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


func is_hand() -> bool:
	return area == LogPlace.AREA_HAND


## A leaving end: the pile keeps counting its cards until each takes off
## (`hold_count`), the discard pile keeps showing them (`hold_departures`),
## and a hand gives where each card stood (`claim_hand_departures`).
class Leaving:
	extends LeavingHold

	## For a hand: where each card stood ({} for one not found), claimed
	## when the hold starts. Empty for any other place.
	var _departures: Array = []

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
		if legacy.is_hand():
			_departures = legacy.claim_hand_departures.call(legacy.board.player_id, leg.ids()) \
					if legacy.claim_hand_departures.is_valid() \
					else legacy.board.claim_hand_departures(leg.ids())

	## Before it takes off, a hand card stands where it stood (not shown when
	## the hand had no such card); anything else is the place's rect.
	func pose(k: int) -> FlightPose:
		if not _departures.is_empty() and not has_taken_off(k):
			var departure: Dictionary = _departures[k] if k >= 0 and k < _departures.size() else {}
			var out := FlightPose.new()
			if departure.is_empty():
				return out
			out.xf = departure["xf"]
			out.size = departure["size"]
			out.card_data = departure["card_data"]
			out.face_down = departure["face_down"]
			out.shown = true
			return out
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
## lands (`hold_arrivals`), and a hand hides the cards it lands as
## (`claim_hand_arrivals`) until then.
class Arriving:
	extends ArrivingHold

	## For a hand: the hand card each card lands as, null until claimed.
	var _cards: Array[Control] = []

	func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
		super(at, of_leg)
		_cards.resize(of_leg.ids().size())

	## The LegacyPlace this hold is on.
	func _legacy() -> LegacyPlace:
		return place as LegacyPlace

	func start() -> void:
		var legacy := _legacy()
		if not is_instance_valid(legacy.board):
			return
		if not leg.comes_back():
			legacy.board.hold_arrivals(legacy.area, leg.ids(), leg.kind == FlightQueue.KIND_SHOWCASE,
					legacy.index)
		if not legacy.is_hand():
			return
		_claim()
		if legacy.late_claim and _cards.has(null):
			# A client's destination cards appear when the broadcast's state
			# applies, later this frame. (A lambda holds this hold until then.)
			(func() -> void: _claim_late()).call_deferred()

	## Claim the hand cards not claimed yet (PlayerBoard.claim_hand_arrivals
	## hides each one it finds).
	func _claim() -> void:
		var legacy := _legacy()
		if not is_instance_valid(legacy.board):
			return
		var ids := leg.ids()
		for i in range(ids.size()):
			if _cards[i] == null:
				var claimed: Array = legacy.claim_hand.call(legacy.board.player_id, [ids[i]]) \
						if legacy.claim_hand.is_valid() else legacy.board.claim_hand_arrivals([ids[i]])
				_cards[i] = claimed[0]

	## The retry once this frame's state has applied. A card still missing
	## lands with no flight: say so, since the board then never hid it
	## (PlayerBoard.claim_hand_arrivals only finds cards made this frame).
	func _claim_late() -> void:
		_claim()
		var missing := _cards.count(null)
		if missing > 0:
			push_warning("[FlightQueue] %d %s card(s) flying to seat %d's hand found no new hand card; they land unanimated." % [
					missing, leg.cause(), leg.side()])

	## The hand card card `k` lands as, or null: none claimed, or the card
	## has left the hand and been freed since (a draw still queued when its
	## card is played; hunterdurbin/godzilla-sim-issue-tracker#251).
	func card(k: int) -> Control:
		if k < 0 or k >= _cards.size():
			return null
		return _cards[k] if is_instance_valid(_cards[k]) and not _cards[k].is_queued_for_deletion() else null

	## A hand: its card, followed as the fan settles (shown while visible).
	## A Showcase's field place: its rect, the field card it lands on and the
	## card that card stands for. Anything else: its rect.
	func pose(k: int) -> FlightPose:
		var legacy := _legacy()
		if legacy.is_hand():
			var on_hand := FlightPose.new()
			var target := card(k)
			on_hand.follow = target
			on_hand.shown = target != null and target.is_visible_in_tree()
			on_hand.card_data = target.card_data if target and "card_data" in target else {}
			on_hand.face_down = target.is_face_down if target and "is_face_down" in target \
					else LogPlace.is_hidden_area(leg.location)
			return on_hand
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
		# Only a card that flew straight to its hand card shows it; the queue
		# never flew a flip or a Showcase there.
		var target := card(k) if leg.kind == FlightQueue.KIND_DIRECT else null
		if target:
			legacy.board.land_hand_card(target)
