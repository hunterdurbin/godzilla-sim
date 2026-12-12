extends GdUnitTestSuite

## The dedicated server takes a rematch-with-deck request only once the match
## is over: mid-match it neither swaps the seat deck nor marks a want
## (hunterdurbin/godzilla-sim-issue-tracker#51).


class StubRoom extends Node:
	var game_mode: String = "unrestricted"
	var seat_deck_updates: Array[int] = []

	func update_seat_deck(pid: int, _deck_name: String, _monster_entries: Array, _main_entries: Array) -> void:
		seat_deck_updates.append(pid)


var _board: HeadlessBoard
var _room: StubRoom
var _tm: TurnManager


func before_test() -> void:
	_room = auto_free(StubRoom.new())
	_tm = TurnManager.new()
	var session: GameSession = auto_free(GameSession.new())
	session.turn_manager = _tm
	_board = auto_free(HeadlessBoard.new())
	_board.room = _room
	_board._session = session


func after_test() -> void:
	_tm.teardown()


func test_mid_match_request_changes_nothing() -> void:
	_board._rematch_with_deck(1, _legal_deck_payload())

	assert_array(_room.seat_deck_updates).is_empty()
	assert_array(_board._rematch_wants).is_equal([false, false])


func test_request_after_game_over_stores_deck_and_marks_want() -> void:
	var payload := _legal_deck_payload()
	# The fixture must stay a legal deck, or this test fails for the wrong reason.
	assert_array(GameModeValidator.validate(_room.game_mode, payload["monster"], payload["main"])).is_empty()
	_tm.is_game_over = true

	_board._rematch_with_deck(1, payload)

	assert_array(_room.seat_deck_updates).is_equal([1])
	assert_array(_board._rematch_wants).is_equal([false, true])


func test_request_from_a_seatless_id_changes_nothing() -> void:
	_tm.is_game_over = true

	_board._rematch_with_deck(2, _legal_deck_payload())

	assert_array(_room.seat_deck_updates).is_empty()


func test_request_without_a_turn_manager_changes_nothing() -> void:
	_board._session.turn_manager = null

	_board._rematch_with_deck(1, _legal_deck_payload())

	assert_array(_room.seat_deck_updates).is_empty()
	assert_array(_board._rematch_wants).is_equal([false, false])


## A legal deck (a 50-card sim deck), as the rematch RPC carries it.
func _legal_deck_payload() -> Dictionary:
	var payload := {"deck_name": "Blue Mech", "monster": [], "main": []}
	var section := ""
	for line in FileAccess.get_file_as_string("res://tests/sim/decks/blue_mech_03.deck").split("\n"):
		line = line.strip_edges()
		if line.begins_with("["):
			section = "monster" if line == "[monster deck]" else "main"
		elif not line.is_empty():
			payload[section].append({"card_number": line.get_slice(" ", 1), "quantity": int(line.get_slice(" ", 0))})
	return payload
