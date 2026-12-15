extends GdUnitTestSuite

## Card flights ride the state envelope blanked per seat, reach the client's
## ClientBoard port decoded, and stay whole in the host's replay
## (ADR 0012; hunterdurbin/godzilla-sim-issue-tracker#239 rows 2, 9, 14).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


class RecordingPort extends ClientBoard:
	var flights: Array[Dictionary] = []
	## The port calls in order: "flights", "state".
	var calls: Array[String] = []

	func play_flights(received: Array[Dictionary]) -> void:
		flights.append_array(received)
		calls.append("flights")

	func apply_state(_current_player_id: int, _phase: CardEnums.GamePhase, _sub_phase: int) -> void:
		calls.append("state")


const BOARD_SOURCE := """extends Node
var local_player_id: int = 1
"""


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


## A client MultiplayerSync under a GameSession and a board (seat 1), its
## port recording; freed with the test.
func _client_sync(port: RecordingPort) -> MultiplayerSync:
	var script := GDScript.new()
	script.source_code = BOARD_SOURCE
	script.reload()
	var board: Node = auto_free(Node.new())
	board.set_script(script)
	var game_session := GameSession.new()
	var sync := MultiplayerSync.new()
	game_session.add_child(sync)
	board.add_child(game_session)
	add_child(board)
	game_session.client_players = [PlayerState.new(0), PlayerState.new(1)]
	game_session.client_gradients_applied = true
	sync.client_board = port
	return sync


## A full client state (StateCodec) of an empty table.
func _full_state() -> Dictionary:
	var state := States.make_state({})
	return {"current_player_id": 0, "current_phase": 0, "turn_number": 1,
			"players": [StateCodec.serialize_player_state(state.players[0]),
					StateCodec.serialize_player_state(state.players[1])]}


func _receive(sync: MultiplayerSync, envelope: Dictionary) -> void:
	sync._rpc_receive_state(StateCodec.wrap_state_payload(var_to_bytes(envelope)))


func test_the_client_port_gets_the_envelope_flights_decoded_before_the_state() -> void:
	var port := RecordingPort.new()
	var sync := _client_sync(port)
	var wire: Variant = JSON.parse_string(JSON.stringify(CardFlight.for_viewer(_draw(0), 1)))

	_receive(sync, {"v": 1, "bv": -1, "d": _full_state(), "fl": [wire, "junk"]})

	assert_int(port.flights.size()).is_equal(1)
	assert_array(port.calls).contains_exactly(["flights", "state"])
	if port.flights.size() != 1:
		return
	var got := port.flights[0]
	assert_int(typeof(got[CardFlight.KEY_GROUP])).is_equal(TYPE_INT)
	assert_array(got[CardFlight.KEY_CARD_IDS]).contains_exactly(["", ""])


func test_a_delta_on_a_stale_base_plays_no_flights() -> void:
	# The state never applies (a resync is requested instead), so its
	# flights must not play either (hunterdurbin/godzilla-sim#373 review).
	var port := RecordingPort.new()
	var sync := _client_sync(port)
	sync._last_resync_request_ms = Time.get_ticks_msec() # keep the resync request throttled
	var wire: Variant = JSON.parse_string(JSON.stringify(CardFlight.for_viewer(_draw(0), 1)))

	_receive(sync, {"v": 7, "bv": 6, "d": {}, "fl": [wire]})

	assert_array(port.flights).is_empty()
	assert_array(port.calls).is_empty()


func test_an_envelope_without_a_state_plays_no_flights() -> void:
	var port := RecordingPort.new()
	var sync := _client_sync(port)
	sync._last_resync_request_ms = Time.get_ticks_msec()
	var wire: Variant = JSON.parse_string(JSON.stringify(CardFlight.for_viewer(_draw(0), 1)))

	_receive(sync, {"v": 1, "bv": -1, "d": {}, "fl": [wire]})

	assert_array(port.flights).is_empty()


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
