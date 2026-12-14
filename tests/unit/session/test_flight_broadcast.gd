extends GdUnitTestSuite

## Card flights ride the state envelope blanked per seat, reach the client's
## ClientBoard port decoded, and stay whole in the host's replay
## (ADR 0012; hunterdurbin/godzilla-sim-issue-tracker#239 rows 2, 9, 14).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


class RecordingPort extends ClientBoard:
	var flights: Array[Dictionary] = []

	func play_flights(received: Array[Dictionary]) -> void:
		flights.append_array(received)


func _draw(seat: int) -> Dictionary:
	return CardFlight.make(["SECRET_1", "SECRET_2"], LogPlace.location(seat, LogPlace.AREA_DECK),
			LogPlace.location(seat, LogPlace.AREA_HAND), CardFlight.CAUSE_DRAW, 3)


func test_each_seat_gets_the_flight_blanked_for_it() -> void:
	var sync: MultiplayerSync = auto_free(MultiplayerSync.new())
	sync.pending_flights.append(_draw(0))

	assert_array(sync.flights_for(0)[0][CardFlight.KEY_CARD_IDS]).contains_exactly(["SECRET_1", "SECRET_2"])
	var theirs := sync.flights_for(1)
	assert_array(theirs[0][CardFlight.KEY_CARD_IDS]).contains_exactly(["", ""])
	assert_str(var_to_str(theirs)).not_contains("SECRET")


func test_the_client_port_gets_the_envelope_flights_decoded() -> void:
	var sync: MultiplayerSync = auto_free(MultiplayerSync.new())
	var port := RecordingPort.new()
	sync.client_board = port
	# The envelope below has no state: keep its resync request throttled.
	sync._last_resync_request_ms = Time.get_ticks_msec()
	var wire: Variant = JSON.parse_string(JSON.stringify(CardFlight.for_viewer(_draw(0), 1)))
	var envelope := {"v": 1, "bv": -1, "d": {}, "fl": [wire, "junk"]}

	sync._rpc_receive_state(StateCodec.wrap_state_payload(var_to_bytes(envelope)))

	assert_int(port.flights.size()).is_equal(1)
	var got := port.flights[0]
	assert_int(typeof(got[CardFlight.KEY_GROUP])).is_equal(TYPE_INT)
	assert_array(got[CardFlight.KEY_CARD_IDS]).contains_exactly(["", ""])


func test_the_replay_keeps_every_flight_with_its_ids() -> void:
	var deck: Array = [Cards.battle(1, 1000, "D0"), Cards.battle(1, 1000, "D1")]
	var state := States.make_state({"p1": {"main_deck": deck}})
	var tm := States.make_turn_manager(state)
	var board: Node = auto_free(Node.new())
	board.name = "GameBoard"
	var game_session := GameSession.new()
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	game_session.add_child(sync)
	board.add_child(game_session)
	add_child(board)
	game_session.turn_manager = tm
	game_session.events = tm.events
	var recorder := game_session.setup_replay_recorder(false)

	tm.effect_handler.draw_cards(1, 2)
	var replay := recorder.finish(-1, "", 0)

	var recorded: Array = []
	for snap: Dictionary in replay.snapshots:
		recorded.append_array(snap.get("flights", []))
	assert_int(recorded.size()).is_equal(1)
	assert_array(recorded[0][CardFlight.KEY_CARD_IDS]).contains_exactly(["D0", "D1"])
	game_session.turn_manager = null
	tm.teardown()
