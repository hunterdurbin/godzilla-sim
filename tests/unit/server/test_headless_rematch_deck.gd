extends GdUnitTestSuite

## The dedicated server takes a rematch-with-deck request only once the match
## is over: mid-match it neither swaps the seat deck nor marks a want
## (hunterdurbin/godzilla-sim-issue-tracker#51). The negotiation is
## MatchHost's (hunterdurbin/godzilla-sim-issue-tracker#275): it validates the
## deck against the match's format, hands it to the board
## (`rematch_deck_changed`, which HeadlessBoard stores on the room) and
## announces `rematch_agreed` once every player has asked.


const SessionTree := preload("res://tests/fixtures/session_tree.gd")

var _tree: SessionTree
var _session: GameSession
var _host: MatchHost
var _deck_changes: Array[int] = []
var _agreed: int = 0


func before_test() -> void:
	_tree = SessionTree.new(self)
	_session = _tree.session
	_host = _session.host_match(LocalSeats.new(), func(_seat: int) -> bool: return false)
	_deck_changes = []
	_agreed = 0
	_host.rematch_deck_changed.connect(func(seat: int, _deck_name: String, _monster: Array, _main: Array) -> void:
		_deck_changes.append(seat))
	_host.rematch_agreed.connect(func() -> void: _agreed += 1)
	_session.bind_server_table(2)
	var config := SessionConfig.new()
	config.format = "unrestricted"
	_host.start(config)


func after_test() -> void:
	_session.discard_match()
	_tree.board.free()


func test_mid_match_request_changes_nothing() -> void:
	_host.rematch_with_deck(1, _legal_deck_payload())
	_host.rematch_requested(0)

	assert_array(_deck_changes).is_empty()
	assert_int(_agreed).is_equal(0)


func test_request_after_game_over_stores_deck_and_marks_want() -> void:
	var payload := _legal_deck_payload()
	# The fixture must stay a legal deck, or this test fails for the wrong reason.
	assert_array(FormatValidator.validate("unrestricted", payload["monster"], payload["main"])).is_empty()
	_host.concede(0)

	var asked: Array = []
	_host.rematch_asked.connect(func(seat: int, deck_changed: bool) -> void: asked.append([seat, deck_changed]))
	_host.rematch_with_deck(1, payload)
	assert_array(_deck_changes).is_equal([1])
	assert_array(asked).is_equal([[1, true]])
	assert_int(_agreed).is_equal(0)

	_host.rematch_requested(0)
	assert_int(_agreed).is_equal(1)


func test_an_illegal_deck_is_rejected_and_marks_no_want() -> void:
	_host.concede(0)

	_host.rematch_with_deck(1, {"deck_name": "Empty", "monster": [], "main": []})
	_host.rematch_requested(0)

	assert_array(_deck_changes).is_empty()
	assert_int(_agreed).is_equal(0)


func test_a_decline_resets_the_negotiation() -> void:
	_host.concede(0)
	_host.rematch_requested(1)

	_host.rematch_declined(1)
	_host.rematch_requested(0)

	assert_int(_agreed).is_equal(0)


func test_request_from_a_seatless_id_changes_nothing() -> void:
	_host.concede(0)

	_host.rematch_with_deck(2, _legal_deck_payload())

	assert_array(_deck_changes).is_empty()


func test_request_without_a_turn_manager_changes_nothing() -> void:
	_session.discard_match()

	_host.rematch_with_deck(1, _legal_deck_payload())
	_host.rematch_requested(0)

	assert_array(_deck_changes).is_empty()
	assert_int(_agreed).is_equal(0)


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
