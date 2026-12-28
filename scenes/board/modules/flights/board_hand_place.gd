class_name BoardHandPlace
extends HandPlace

## PlayerBoard's hand as a flight place (`PlayerBoard.flight_place` of
## LogPlace.AREA_HAND; docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265). The board tells it which
## hand cards each sync removes and makes (`note_departed`, `note_fresh`):
## the frame's lists a flight held in that frame takes off from and lands
## as.
##
## Leaving: by id, a hand card still shown (a client: its flights arrive
## before their state), else one removed this frame (a host: the engine
## syncs the board before it emits; unshown when it was still flying in); an id the hand does not show (an
## opponent's face-down hand on a client holds placeholders) takes a
## removed card, else the last face-down one — the card the state's
## shrinking hand will drop — shown face down, its data unknown.
##
## Arriving: only a card made this frame is claimed: by id, a blank id ("",
## a card this viewer may not see) by the oldest unclaimed one, and a
## revealed id the hand shows face down (a placeholder) by the oldest
## face-down one. A card not made yet is looked for once more later that
## frame (a client's cards appear when the broadcast's state applies).

## The board whose hand this is.
var board: PlayerBoardScript
## Hand cards removed this frame, where each stood (`_departed_now`).
var _departed: Array[FlightPose] = []
var _departed_now := FrameList.new(_departed)
## Hand cards made this frame that no flight has claimed yet (`_fresh_now`;
## an element may be freed: read it only after `is_instance_valid`).
var _fresh: Array[Control] = []
var _fresh_now := FrameList.new(_fresh)


func _init(on_board: PlayerBoardScript) -> void:
	board = on_board


## On its board's side: the board's `is_viewers_board`.
func is_viewers_side() -> bool:
	return board.is_viewers_board()


## A sync removes `card` from the hand (before it is freed). A card still
## flying in (hidden for its flight: a person answered a prompt with it
## before it landed, hunterdurbin/godzilla-sim-issue-tracker#338) is not
## shown where it stood — its own flight draws it — so nothing stands in for
## it there: it is drawn once, as on a client, whose flights come before the
## state and find no shown card.
func note_departed(card: Control) -> void:
	_departed_now.renew()
	var stood := FlightPose.of_card(card)
	if PlayerBoardScript.is_in_flight(card):
		stood.shown = false
	_departed.append(stood)


## A sync makes `card` in the hand.
func note_fresh(card: Control) -> void:
	_fresh_now.renew()
	_fresh.append(card)


func _find_departures(card_ids: Array) -> Array[FlightPose]:
	_departed_now.renew()
	var live: Array[Control] = []
	if is_instance_valid(board) and board.hand_manager:
		for card: Control in board.hand_manager.get_cards():
			if is_instance_valid(card) and not PlayerBoardScript.is_in_flight(card):
				live.append(card)
	var out: Array[FlightPose] = []
	var unmatched: Array[int] = []
	for raw_id: Variant in card_ids:
		var id := str(raw_id)
		var found: FlightPose = null
		if not id.is_empty():
			for card in live:
				if _id_of(card) == id:
					live.erase(card)
					found = FlightPose.of_card(card)
					break
		if found == null and not id.is_empty():
			for gone in _departed:
				if str(gone.card_data.get("id", "")) == id:
					_departed.erase(gone)
					found = gone
					break
		if found == null:
			unmatched.append(out.size())
			found = FlightPose.new()
		out.append(found)
	for i in unmatched:
		var stood: FlightPose = null
		if not _departed.is_empty():
			stood = _departed.pop_front()
		else:
			for k in range(live.size() - 1, -1, -1):
				if FlightPose.shows_face_down(live[k]):
					stood = FlightPose.of_card(live[k])
					live.remove_at(k)
					break
		if stood:
			stood.card_data = {}
			out[i] = stood
	return out


func _find_arrival(card_id: String) -> Control:
	_fresh_now.renew()
	var found: Control = null
	for i in range(_fresh.size()):
		if is_instance_valid(_fresh[i]) and (card_id.is_empty() or _id_of(_fresh[i]) == card_id):
			found = _fresh[i]
			break
	if found == null:
		# A revealed card into a face-down hand (a client's placeholders
		# for the opponent's hand): the oldest face-down one.
		for i in range(_fresh.size()):
			if is_instance_valid(_fresh[i]) and FlightPose.shows_face_down(_fresh[i]):
				found = _fresh[i]
				break
	if found:
		_fresh.erase(found)
	return found


## The bounds of the hand cards shown.
func _bounds() -> Rect2:
	if not is_instance_valid(board):
		return Rect2()
	var rects := board.log_location_rects(LogPlace.AREA_HAND, -1, false)
	if rects.is_empty():
		return Rect2()
	var out := rects[0]
	for r: Rect2 in rects:
		out = out.merge(r)
	return out


func _claims_late() -> bool:
	return true


## The board's hand (its CardManager): a stand-in made where a hand card
## stood moves with it (an opponent's hand follows its board across the All
## Together row).
func _anchor() -> CanvasItem:
	return board.hand_manager if is_instance_valid(board) and is_instance_valid(board.hand_manager) else null


## Also shows every hand card still hidden for a flight, claimed or not.
func _reset() -> void:
	super()
	if is_instance_valid(board) and board.hand_manager:
		for card: Control in board.hand_manager.get_cards():
			PlayerBoardScript.show_after_flight(card)


## A list that holds only what was added in the current frame (the frame's
## removed or new hand cards): `renew` empties it first when it was filled
## in an earlier frame. It wraps the owner's typed Array (by reference).
class FrameList:
	var _items: Array
	var _frame: int = -1

	func _init(items: Array) -> void:
		_items = items

	func renew() -> void:
		var frame := int(Engine.get_process_frames())
		if frame != _frame:
			_items.clear()
			_frame = frame
