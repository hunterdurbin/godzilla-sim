class_name DiscardPlace
extends FlightPlace

## PlayerBoard's discard pile as a flight place (`PlayerBoard.flight_place`
## of LogPlace.AREA_DISCARD; docs/architecture/maintainability-patterns.md
## § T4, hunterdurbin/godzilla-sim-issue-tracker#265): its leaving and
## arriving cards, its stand-ins and what its count and top card show
## (`shown_pile`; the board draws it on `changed`).
##
## Leaving: the pile keeps showing each card, counted and on top, until it
## takes off (hunterdurbin/godzilla-sim-issue-tracker#239 row 11, #248),
## whether the state took it away already (a host or solo board) or not yet
## (a client). The pile is public, so every id is known. At take-off it
## stands a face-up card in where the pile showed it, which the queue flies
## on: fitted to the pile for a direct flight, card-shaped for a Showcase (a
## play from the discard pile), as the queue drew them before the seam.
##
## Arriving: the pile leaves each card out of its count and top card until
## it lands, so a card that reaches it unanimated meanwhile still shows on
## top.
##
## A card that comes back (an activation of a card in the pile) never
## leaves: it is left out only from its take-off until it lands.
##
## Not shown (the pile is not visible in the tree): every pose is unshown,
## so the card lands with no flight, and nothing is stood in for.

## The pile's look changed: the board redraws it (`shown_pile`).
signal changed

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The board whose discard pile this is.
var board: PlayerBoardScript
## The cards flights will take off the pile and have not yet, in the order
## held (each with its "id").
var _leaving: Array[Dictionary] = []
## The ids flying to the pile (or away and coming back) that have not
## landed yet.
var _incoming: Array[String] = []


func _init(on_board: PlayerBoardScript) -> void:
	board = on_board


func hold(leg: FlightLeg) -> FlightHold:
	if leg.leaving:
		var leaving := Leaving.new(self, leg)
		leaving.start()
		return leaving
	var arriving := Arriving.new(self, leg)
	arriving.start()
	return arriving


func _reset() -> void:
	_leaving.clear()
	_incoming.clear()
	changed.emit()


## `pile` (the discard pile in the last synced state, bottom first) as the
## pile shows it now: with the cards still to take off it that it no longer
## holds, and without the ones still flying to it.
func shown_pile(pile: Array[Dictionary]) -> Array[Dictionary]:
	var shown := pile.duplicate()
	for card in _leaving:
		var id := str(card.get("id", ""))
		if id.is_empty() or _last_index_of(shown, id) < 0:
			shown.append(card)
	for id in _incoming:
		var i := _last_index_of(shown, id)
		if i >= 0:
			shown.remove_at(i)
	return shown


## Where a card stands on the pile: its rect, card-shaped for a Showcase
## (`as_card`); unshown, with no rect, when the pile is not shown.
func pose_for(as_card: bool) -> FlightPose:
	var display: Control = board.discard_display if is_instance_valid(board) else null
	if display == null or not display.is_visible_in_tree():
		return FlightPose.new()
	var rect := display.get_global_rect()
	if as_card and rect.has_area():
		var h := minf(rect.size.y, rect.size.x / FlightQueue.CARD_ASPECT)
		var card_size := Vector2(h * FlightQueue.CARD_ASPECT, h)
		rect = Rect2(rect.get_center() - card_size / 2.0, card_size)
	return FlightPose.at_rect(rect)


## The index of the last card of `cards` with instance id `id`; for a blank
## id ("", a card this viewer may not see), the last card. -1 for none.
static func _last_index_of(cards: Array, id: String) -> int:
	if id.is_empty():
		return cards.size() - 1
	for i in range(cards.size() - 1, -1, -1):
		if str(cards[i].get("id", "")) == id:
			return i
	return -1


## A leaving end: the pile shows its cards until each takes off, then a
## stand-in flies on from there.
class Leaving:
	extends LeavingHold

	func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
		super(at, of_leg)

	## The DiscardPlace this hold is on.
	func _pile() -> DiscardPlace:
		return place as DiscardPlace

	func start() -> void:
		if leg.comes_back():
			return
		var pile := _pile()
		for raw_id: Variant in leg.ids():
			var id := str(raw_id)
			var card := StateCodec.id_to_card(id)
			card["id"] = id
			pile._leaving.append(card)
		pile.changed.emit()

	func pose(_k: int) -> FlightPose:
		return _pile().pose_for(leg.kind == FlightQueue.KIND_SHOWCASE)

	## The pile stops showing card `k` and stands it in where it showed (an
	## activation's card: the pile only leaves it out until it comes back).
	func _take_off(k: int) -> Control:
		var pile := _pile()
		var id := _id(k)
		if leg.comes_back():
			if leg.kind == FlightQueue.KIND_SHOWCASE:
				pile._incoming.append(id)
				pile.changed.emit()
			return null
		var card: Dictionary = {}
		for i in range(pile._leaving.size()):
			if str(pile._leaving[i].get("id", "")) == id:
				card = pile._leaving[i]
				pile._leaving.remove_at(i)
				break
		pile.changed.emit()
		var stood := pose(k)
		if leg.stage == null or not stood.shown:
			return null
		var fly := FlightQueue.make_card(leg.stage, id, card, false)
		FlightQueue.put_card(fly, stood.xf * Transform2D(0.0, stood.size / fly.size, 0.0, Vector2.ZERO))
		return fly

	func _id(k: int) -> String:
		var ids := leg.ids()
		return str(ids[k]) if k >= 0 and k < ids.size() else ""


## An arriving end: the pile leaves its cards out until each lands.
class Arriving:
	extends ArrivingHold

	func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
		super(at, of_leg)

	## The DiscardPlace this hold is on.
	func _pile() -> DiscardPlace:
		return place as DiscardPlace

	func start() -> void:
		if leg.comes_back():
			return
		var pile := _pile()
		for id: Variant in leg.ids():
			pile._incoming.append(str(id))
		pile.changed.emit()

	## The pile's rect, face up (a public pile).
	func pose(_k: int) -> FlightPose:
		var out := _pile().pose_for(false)
		out.face_down = LogPlace.is_hidden_area(leg.location)
		return out

	func _land(k: int) -> void:
		var ids := leg.ids()
		if k < 0 or k >= ids.size():
			return
		var pile := _pile()
		pile._incoming.erase(str(ids[k]))
		pile.changed.emit()
