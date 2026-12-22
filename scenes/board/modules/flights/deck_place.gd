class_name DeckPlace
extends FlightPlace

## PlayerBoard's main deck as a flight place (`PlayerBoard.flight_place` of
## LogPlace.AREA_DECK; docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): its leaving and arriving
## cards, what its count shows (`shown_count`; the board draws it on
## `changed`) and a shuffle's jostle
## (hunterdurbin/godzilla-sim-issue-tracker#266).
##
## Leaving: the deck keeps counting each card until it takes off
## (hunterdurbin/godzilla-sim-issue-tracker#239 row 11), whether the state
## took it away already (a host or solo board) or not yet (a client).
##
## Arriving: the deck leaves each card out of its count until it lands (a
## card put on it, shuffled in, a destroy's redirect to its bottom).
##
## A card that comes back (an activation of a card on the deck) never
## leaves: it is left out only from its take-off until it lands. A reveal
## and a shuffle (KIND_FLIP, KIND_JOSTLE) hold nothing either.
##
## A shuffle jostles the deck in place (CardFlight.CAUSE_DECK_SHUFFLE,
## hunterdurbin/godzilla-sim-issue-tracker#248): its leaving pose's
## `animate` is `jostle`, which FlightQueue plays for as long as it says;
## `reset` settles a jostle playing.
##
## Stand-ins: none. The deck shows no card, only backs and a count, so
## nothing of it stands where a leaving card was: FlightQueue draws the
## flying card itself at take-off, at the deck's pose, face down unless the
## flight is revealed, as it did before the seam.
##
## Not shown (the deck is not visible in the tree): every pose is unshown,
## so a flight to or from it lands with no flight, a reveal on it flips
## nothing, a shuffle jostles nothing, and a Showcase from it takes the
## queue's own path for a card with no start (a token's: it grows into view
## mid-board).

## The deck's count changed: the board redraws it (`shown_count`).
signal changed
## The jostle playing ended or was cut short (by a new jostle, by `reset`):
## every card back is back in place. What `jostle` returns.
signal settled

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")
## A jostle: how far each card back slides (over the deck's width), and
## how many of the top ones slide.
const JOSTLE_SHIFT := 0.12
const JOSTLE_LAYERS := 8

## The board whose deck this is.
var board: PlayerBoardScript
## How many cards flights will take off the deck and have not yet.
var _leaving_count: int = 0
## The ids flying to the deck (or away and coming back) that have not
## landed yet ("" for a card this viewer may not see).
var _incoming: Array[String] = []
## The jostle playing, or null.
var _jostle: Tween = null


func _init(on_board: PlayerBoardScript) -> void:
	board = on_board


func _leaving_hold(leg: FlightLeg) -> LeavingHold:
	return Leaving.new(self, leg)


func _arriving_hold(leg: FlightLeg) -> ArrivingHold:
	return Arriving.new(self, leg)


func _reset() -> void:
	_leaving_count = 0
	_incoming.clear()
	changed.emit()
	_settle()


## `deck_size` (the main deck in the last synced state) as the deck counts
## it now: with the cards still to take off it that it no longer holds, and
## without the ones still flying to it.
func shown_count(deck_size: int) -> int:
	return maxi(0, deck_size + _leaving_count - _incoming.size())


## Where a card stands on the deck: the deck's rect, face down; unshown,
## with no rect, when the deck is not shown.
func pose_at() -> FlightPose:
	var display: Control = board.deck_display() if is_instance_valid(board) else null
	if display == null or not display.is_visible_in_tree():
		return FlightPose.new()
	var out := FlightPose.at_rect(display.get_global_rect())
	out.face_down = true
	return out


## Jostle the deck for `duration` seconds (a shuffle; a FlightPose's
## `animate`): its shown card backs slide apart, every other one the other
## way, twice, and settle back. Returns `settled`, emitted when it ends; an
## empty Signal when the deck is not shown or `duration` is not positive
## (nothing plays: the card lands at once).
func jostle(duration: float) -> Signal:
	var display: Control = board.deck_display() if is_instance_valid(board) else null
	if display == null or not display.is_visible_in_tree() or duration <= 0.0:
		return Signal()
	_settle()
	var visible_backs: Array[Control] = []
	for back in board.deck_backs():
		if back.visible:
			visible_backs.append(back)
	visible_backs = visible_backs.slice(maxi(0, visible_backs.size() - JOSTLE_LAYERS))
	var amp := display.size.x * JOSTLE_SHIFT
	_jostle = board.create_tween()
	var step := duration / 5.0
	for swing: float in [1.0, -1.0, 0.6, -0.6, 0.0]:
		for j in range(visible_backs.size()):
			var shift := amp * swing * (1.0 if j % 2 == 0 else -1.0)
			var back := visible_backs[j]
			var slide := _jostle.parallel() if j > 0 else _jostle
			slide.tween_method(_shift_back.bind(back), back.offset_left, shift, step)
	_jostle.tween_callback(_settle)
	return settled


static func _shift_back(x: float, back: Control) -> void:
	back.offset_left = x
	back.offset_right = x


## Put every card back of the deck back in place (a jostle ended or cut
## short) and say so (`settled`); nothing when no jostle plays.
func _settle() -> void:
	if _jostle == null:
		return
	if _jostle.is_valid():
		_jostle.kill()
	_jostle = null
	if is_instance_valid(board):
		for back in board.deck_backs():
			_shift_back(0.0, back)
	settled.emit()


## Flights will take `count` cards off the deck: it counts them until each
## takes off (`_took_off`).
func _note_leaving(count: int) -> void:
	_leaving_count += count
	changed.emit()


## A card took off the deck: it no longer counts it.
func _took_off() -> void:
	_leaving_count = maxi(0, _leaving_count - 1)
	changed.emit()


## Each of `card_ids` is flying to the deck (or away, coming back): the
## deck leaves it out until it lands (`_note_landed`).
func _note_incoming(card_ids: Array) -> void:
	for id: Variant in card_ids:
		_incoming.append(str(id))
	changed.emit()


## Card `id`, flying to the deck, landed: the deck counts it again.
func _note_landed(id: String) -> void:
	_incoming.erase(id)
	changed.emit()


## A leaving end: the deck counts its cards until each takes off.
class Leaving:
	extends LeavingHold

	## The DeckPlace this hold is on.
	func _place() -> DeckPlace:
		return place as DeckPlace

	func start() -> void:
		if not leg.comes_back():
			_place()._note_leaving(leg.ids().size())

	## The deck's rect, face down; a shuffle's jostles the deck in place
	## (`animate`).
	func pose(_k: int) -> FlightPose:
		var out := _place().pose_at()
		if out.shown and leg.kind == FlightQueue.KIND_JOSTLE:
			out.animate = _place().jostle
		return out

	## The deck stops counting card `k` (an activation's card: the deck only
	## leaves it out until it comes back). No stand-in (the deck shows no
	## card).
	func _take_off(k: int) -> Control:
		if leg.comes_back():
			if leg.kind == FlightQueue.KIND_SHOWCASE:
				_place()._note_incoming([leg.id_at(k)])
			return null
		_place()._took_off()
		return null


## An arriving end: the deck leaves its cards out until each lands.
class Arriving:
	extends ArrivingHold

	## The DeckPlace this hold is on.
	func _place() -> DeckPlace:
		return place as DeckPlace

	func start() -> void:
		if not leg.comes_back():
			_place()._note_incoming(leg.ids())

	## The deck's rect, face down (a hidden area).
	func pose(_k: int) -> FlightPose:
		return _place().pose_at()

	func _land(k: int) -> void:
		if k >= 0 and k < leg.ids().size():
			_place()._note_landed(leg.id_at(k))
