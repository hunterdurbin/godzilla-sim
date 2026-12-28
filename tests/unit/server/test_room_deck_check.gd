extends GdUnitTestSuite

## A dedicated-server room checks both decks before the match starts
## (GameRoom.set_deck, DeckCheck; hunterdurbin/godzilla-sim-issue-tracker#383):
## a refused deck leaves its seat with none, and the other player hears only
## that it isn't legal.

const Decks := preload("res://tests/fixtures/deck_payloads.gd")
const CONNS: Array[int] = [11, 12]


## Records the control messages instead of sending them.
class RecordingConnections extends ServerConnectionManager:
	var sent: Array = [] # [conn_id, message]

	func send_control(conn_id: int, msg: Dictionary) -> void:
		sent.append([conn_id, msg])


var _room: GameRoom
var _conns: RecordingConnections


func before_test() -> void:
	_conns = auto_free(RecordingConnections.new())
	_room = auto_free(GameRoom.new())
	_room.conn_mgr = _conns
	_room.virtual_peer = RoomVirtualPeer.new()
	for conn in CONNS:
		_room.seat_player(conn, "P%d" % conn)
	_conns.sent.clear()


func test_two_legal_decks_start_the_match() -> void:
	_room.set_deck(CONNS[0], Decks.over_the_wire(Decks.legal()))
	assert_array(_starts()).is_empty()

	_room.set_deck(CONNS[1], Decks.over_the_wire(Decks.legal()))

	assert_array(_starts()).contains_exactly(CONNS)
	assert_int(_last_lobby(CONNS[0])["you_deck"]).is_equal(DeckCheck.State.LEGAL)
	assert_int(_last_lobby(CONNS[0])["opponent_deck"]).is_equal(DeckCheck.State.LEGAL)


func test_a_refused_deck_starts_nothing_and_both_hear_it() -> void:
	_room.set_deck(CONNS[0], Decks.legal())
	_room.set_deck(CONNS[1], Decks.over_the_wire(Decks.too_small()))

	assert_array(_starts()).is_empty()
	assert_int(_last_lobby(CONNS[1])["you_deck"]).is_equal(DeckCheck.State.NOT_LEGAL)
	assert_int(_last_lobby(CONNS[0])["opponent_deck"]).is_equal(DeckCheck.State.NOT_LEGAL)


func test_malformed_decks_are_refused() -> void:
	_room.set_deck(CONNS[0], Decks.legal())
	for payload: Dictionary in [{}, {"monster": 3, "main": "x"}, {"monster": [1], "main": [null]},
			Decks.with_quantity("4"), Decks.with_quantity(1.5),
			Decks.with_entries("main", DeckCheck.MAX_ENTRIES + 1, 1),
			Decks.with_entries("main", 2, DeckCheck.MAX_QUANTITY)]:
		_room.set_deck(CONNS[1], payload)

		assert_array(_starts()).is_empty()
		assert_int(_last_lobby(CONNS[1])["you_deck"]).is_equal(DeckCheck.State.UNREADABLE)
		assert_int(_last_lobby(CONNS[0])["opponent_deck"]).is_equal(DeckCheck.State.NOT_LEGAL)


func test_a_refused_deck_replaces_the_accepted_one() -> void:
	_room.set_deck(CONNS[1], Decks.legal())
	_room.set_deck(CONNS[1], Decks.split(10, -6))
	_room.set_deck(CONNS[0], Decks.legal())

	assert_array(_starts()).is_empty()
	assert_dict(_room.seats[1]["deck"]).is_empty()


func test_a_corrected_deck_is_accepted_in_the_same_room() -> void:
	_room.set_deck(CONNS[0], Decks.legal())
	_room.set_deck(CONNS[1], Decks.too_small())
	_room.set_deck(CONNS[1], Decks.legal("Fixed"))

	assert_array(_starts()).contains_exactly(CONNS)
	assert_str(_room.seats[1]["deck_name"]).is_equal("Fixed")


func test_the_rooms_format_decides() -> void:
	_room.format = "bulkzilla"

	_room.set_deck(CONNS[0], Decks.legal())

	assert_int(_last_lobby(CONNS[0])["you_deck"]).is_equal(DeckCheck.State.NOT_LEGAL)


## Nothing about the refused deck but its state goes to the other player.
func test_the_other_player_is_told_no_reason() -> void:
	_room.set_deck(CONNS[1], Decks.too_small("Secret plan"))

	var lobby := _last_lobby(CONNS[0])
	assert_array(lobby.keys()).contains_exactly_in_any_order(
			["type", "you_deck", "opponent_connected", "opponent_name", "opponent_deck"])


## Once the boards are loading, a late deck can't take the match's deck away.
func test_a_deck_after_the_start_is_ignored() -> void:
	_room.set_deck(CONNS[0], Decks.legal())
	_room.set_deck(CONNS[1], Decks.legal())

	_room.set_deck(CONNS[1], Decks.too_small())

	assert_dict(_room.seats[1]["deck"]).is_not_empty()


func _starts() -> Array:
	return _conns.sent.filter(func(m: Array) -> bool: return m[1]["type"] == "START") \
			.map(func(m: Array) -> int: return m[0])


func _last_lobby(conn_id: int) -> Dictionary:
	var found := {}
	for m: Array in _conns.sent:
		if m[0] == conn_id and m[1]["type"] == "LOBBY":
			found = m[1]
	return found
