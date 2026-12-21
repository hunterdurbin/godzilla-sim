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
## syncs the board before it emits); an id the hand does not show (an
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
## Hand cards removed in frame `_departed_frame`, where each stood.
var _departed: Array[FlightPose] = []
var _departed_frame: int = -1
## Hand cards made in frame `_fresh_frame` that no flight has claimed yet
## (Controls).
var _fresh: Array = []
var _fresh_frame: int = -1


func _init(on_board: PlayerBoardScript) -> void:
	board = on_board


## A sync removes `card` from the hand (before it is freed).
func note_departed(card: Control) -> void:
	var frame := int(Engine.get_process_frames())
	if frame != _departed_frame:
		_departed.clear()
		_departed_frame = frame
	_departed.append(FlightPose.of_card(card))


## A sync makes `card` in the hand.
func note_fresh(card: Control) -> void:
	var frame := int(Engine.get_process_frames())
	if frame != _fresh_frame:
		_fresh.clear()
		_fresh_frame = frame
	_fresh.append(card)


func _find_departures(card_ids: Array) -> Array[FlightPose]:
	if int(Engine.get_process_frames()) != _departed_frame:
		_departed.clear()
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
	if int(Engine.get_process_frames()) != _fresh_frame:
		_fresh.clear()
	var found: Control = null
	for card: Variant in _fresh:
		if is_instance_valid(card) and (card_id.is_empty() or _id_of(card as Control) == card_id):
			found = card as Control
			break
	if found == null:
		# A revealed card into a face-down hand (a client's placeholders
		# for the opponent's hand): the oldest face-down one.
		for card: Variant in _fresh:
			if is_instance_valid(card) and FlightPose.shows_face_down(card as Control):
				found = card as Control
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


## Also shows every hand card still hidden for a flight, claimed or not.
func _reset() -> void:
	super()
	if is_instance_valid(board) and board.hand_manager:
		for card: Control in board.hand_manager.get_cards():
			PlayerBoardScript.show_after_flight(card)


static func _id_of(card: Control) -> String:
	return str(card.card_data.get("id", "")) if "card_data" in card else ""
