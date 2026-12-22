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
## hands FlightQueue its stand-in, a face-up card where the pile showed it,
## which the queue flies on: fitted to the pile for a direct flight,
## card-shaped for a Showcase (a play from the discard pile), as the queue
## drew them itself before the seam. None at speed Off (the leg has no
## stage then).
##
## Arriving: the pile leaves each card out of its count and top card until
## it lands, so a card that reaches it unanimated meanwhile still shows on
## top.
##
## A card that comes back (an activation of a card in the pile) never
## leaves: it is left out only from its take-off until it lands.
##
## Not shown (the pile is not visible in the tree): every pose is unshown
## and nothing is stood in for, so a direct flight lands with no flight. A
## Showcase from it takes the queue's own path for a card with no start (a
## token's: it grows into view mid-board), as one from a hidden hand does.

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
	return FlightPose.at_rect(FlightQueue.card_rect_in(rect) if as_card else rect)


## Flights will take `card_ids` off the pile: it shows them until each
## takes off (`_took_off`).
func _note_leaving(card_ids: Array) -> void:
	for raw_id: Variant in card_ids:
		var id := str(raw_id)
		var card := StateCodec.id_to_card(id)
		card["id"] = id
		_leaving.append(card)
	changed.emit()


## Card `id` took off the pile: it no longer shows it. Returns the card as
## the pile showed it ({} for none held).
func _took_off(id: String) -> Dictionary:
	var card: Dictionary = {}
	for i in range(_leaving.size()):
		if str(_leaving[i].get("id", "")) == id:
			card = _leaving[i]
			_leaving.remove_at(i)
			break
	changed.emit()
	return card


## Each of `card_ids` is flying to the pile (or away, coming back): the
## pile leaves it out until it lands (`_landed`).
func _note_incoming(card_ids: Array) -> void:
	for id: Variant in card_ids:
		_incoming.append(str(id))
	changed.emit()


## Card `id`, flying to the pile, landed: the pile shows it again.
func _landed(id: String) -> void:
	_incoming.erase(id)
	changed.emit()


## The index of the last card of `cards` with instance id `id`; for a blank
## id ("", a card this viewer may not see), the last card. -1 for none.
static func _last_index_of(cards: Array, id: String) -> int:
	if id.is_empty():
		return cards.size() - 1
	for i in range(cards.size() - 1, -1, -1):
		if str(cards[i].get("id", "")) == id:
			return i
	return -1


## A leaving end: the pile shows its cards until each takes off, then
## hands the queue a stand-in that flies on from there.
class Leaving:
	extends LeavingHold

	## The DiscardPlace this hold is on.
	func _place() -> DiscardPlace:
		return place as DiscardPlace

	func start() -> void:
		if not leg.comes_back():
			_place()._note_leaving(leg.ids())

	func pose(_k: int) -> FlightPose:
		return _place().pose_for(leg.kind == FlightQueue.KIND_SHOWCASE)

	## The pile stops showing card `k` and stands it in where it showed (an
	## activation's card: the pile only leaves it out until it comes back).
	## No stand-in without a stage (speed Off) or for a pile not shown.
	func _take_off(k: int) -> Control:
		var id := leg.id_at(k)
		if leg.comes_back():
			if leg.kind == FlightQueue.KIND_SHOWCASE:
				_place()._note_incoming([id])
			return null
		var card := _place()._took_off(id)
		if leg.stage == null:
			return null
		var stood := pose(k)
		if not stood.shown:
			return null
		return FlightQueue.stand_in(leg.stage, id, card, false, stood)


## An arriving end: the pile leaves its cards out until each lands.
class Arriving:
	extends ArrivingHold

	## The DiscardPlace this hold is on.
	func _place() -> DiscardPlace:
		return place as DiscardPlace

	func start() -> void:
		if not leg.comes_back():
			_place()._note_incoming(leg.ids())

	## The pile's rect, face up (a public pile).
	func pose(_k: int) -> FlightPose:
		var out := _place().pose_for(false)
		out.face_down = false
		return out

	func _land(k: int) -> void:
		if k >= 0 and k < leg.ids().size():
			_place()._landed(leg.id_at(k))
