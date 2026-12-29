extends GdUnitTestSuite

## The dedicated server takes a rematch-with-deck request only once the match
## is over: mid-match it neither swaps the seat deck nor marks a want
## (hunterdurbin/godzilla-sim-issue-tracker#51). The negotiation is
## MatchHost's (hunterdurbin/godzilla-sim-issue-tracker#275): it validates the
## deck against the match's format, hands it to the board
## (`rematch_deck_changed`, which HeadlessBoard stores on the room) and
## announces `rematch_agreed` once every player has asked.


const SessionTree := preload("res://tests/fixtures/session_tree.gd")
const Decks := preload("res://tests/fixtures/deck_payloads.gd")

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


## The same check as before a first match (DeckCheck;
## hunterdurbin/godzilla-sim-issue-tracker#383).
func test_a_malformed_or_miscounted_deck_is_refused() -> void:
	_host.concede(0)

	for payload: Dictionary in [{}, {"monster": 3, "main": "x"}, {"monster": [1], "main": [null]},
			Decks.with_quantity("4"), Decks.with_quantity(0), Decks.split(10, -6),
			Decks.with_entries("main", DeckCheck.MAX_ENTRIES + 1, 1),
			Decks.with_entries("main", 2, DeckCheck.MAX_QUANTITY)]:
		_host.rematch_with_deck(1, payload)

	assert_array(_deck_changes).is_empty()
	_host.rematch_requested(0)
	assert_int(_agreed).is_equal(0)


## The deck as JSON sends it (4.0 for 4) reaches the board in whole numbers.
func test_a_deck_from_the_wire_is_taken_in_whole_numbers() -> void:
	_host.concede(0)
	var taken: Array = []
	_host.rematch_deck_changed.connect(func(_seat: int, _deck_name: String, _monster: Array, main: Array) -> void:
		taken.append_array(main))

	_host.rematch_with_deck(1, Decks.over_the_wire(_legal_deck_payload()))

	assert_array(taken).is_equal(_legal_deck_payload()["main"])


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


## A legal deck, as the rematch RPC carries it.
func _legal_deck_payload() -> Dictionary:
	return Decks.legal("Blue Mech")
