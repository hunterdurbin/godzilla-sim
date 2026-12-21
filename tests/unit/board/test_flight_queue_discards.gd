extends GdUnitTestSuite

## FlightQueue on real PlayerBoards: hand → discard flights (rage, invade and
## effect discards; hunterdurbin/godzilla-sim-issue-tracker#243). The
## discard pile's count and top card wait for each card to land
## (hunterdurbin/godzilla-sim-issue-tracker#239 row 11), whether the state applies before the flight (a host or solo board:
## the engine syncs the board as it mutates, then emits) or after it (a
## client: the envelope's flights first). Cards of one operation land one
## by one (row 10).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const BOARD_SOURCE := """extends Control
var player_boards: Array[Control] = []
"""

var _root: Control
var _queue: FlightQueue
var _seats: Array[Control] = []


func before_test() -> void:
	var script := GDScript.new()
	script.source_code = BOARD_SOURCE
	script.reload()
	_root = auto_free(Control.new())
	_root.set_script(script)
	_root.name = "GameBoard"
	_root.size = Vector2(1600, 1200)
	var session := GameSession.new()
	session.name = "GameSession"
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	session.add_child(sync)
	_root.add_child(session)
	_seats.clear()
	for pid in range(2):
		var pb: Control = load("res://scenes/board/PlayerBoard.tscn").instantiate()
		pb.player_id = pid
		pb.size = Vector2(1200, 400)
		pb.position = Vector2(0, 420 * pid)
		var hand: CardManager = load("res://scenes/cards/CardManager.tscn").instantiate()
		_root.add_child(hand)
		pb.hand_manager = hand
		_root.add_child(pb)
		_root.player_boards.append(pb)
		_seats.append(pb)
	_queue = FlightQueue.new()
	_queue.name = "FlightQueue"
	_root.add_child(_queue)
	add_child(_root)
	_queue.speed_override = 4.0


func after_test() -> void:
	_queue.clear()


func _state(seat: int, hand_ids: Array, discard_ids: Array) -> PlayerState:
	var hand: Array = []
	for id: String in hand_ids:
		hand.append(Cards.battle(1, 1000, id))
	var player: PlayerState = States.make_state({"p%d" % seat: {"hand": hand}}).players[seat]
	for id: String in discard_ids:
		player.discard_pile.append(Cards.battle(1, 1000, id))
	return player


func _discard(seat: int, ids: Array, cause: String = CardFlight.CAUSE_EFFECT_DISCARD) -> Dictionary:
	return CardFlight.make(ids, LogPlace.location(seat, LogPlace.AREA_HAND),
			LogPlace.location(seat, LogPlace.AREA_DISCARD), cause, 1)


func _count(seat: int) -> String:
	return _seats[seat]._discard_count_badge.text


func _top(seat: int) -> String:
	var top: Control = _seats[seat]._discard_card
	return str(top.card_data.get("id", "")) if top.visible else ""


func test_a_host_holds_the_discard_until_the_card_lands() -> void:
	_seats[0].sync_to_state(_state(0, ["KEEP", "R"], ["OLD"]))
	await get_tree().process_frame

	# Host order: the engine's mutation syncs the board, then it emits.
	_seats[0].sync_to_state(_state(0, ["KEEP"], ["OLD", "R"]))
	_queue.enqueue(_discard(0, ["R"], CardFlight.CAUSE_RAGE_DISCARD))

	assert_bool(_queue.is_busy()).is_true()
	assert_str(_count(0)).is_equal("1")
	assert_str(_top(0)).is_equal("OLD")
	await _drained()
	assert_str(_count(0)).is_equal("2")
	assert_str(_top(0)).is_equal("R")


func test_a_client_holds_the_discard_whose_state_applies_after_the_flight() -> void:
	_seats[1].sync_to_state(_state(1, ["KEEP", "C"], []))
	await get_tree().process_frame

	# Envelope order on a client: flights first, then the state.
	_queue.enqueue_all([_discard(1, ["C"], CardFlight.CAUSE_INVADE_DISCARD)] as Array[Dictionary])
	_seats[1].sync_to_state(_state(1, ["KEEP"], ["C"]))

	assert_str(_count(1)).is_equal("0")
	assert_str(_top(1)).is_equal("")
	await _drained()
	assert_str(_count(1)).is_equal("1")
	assert_str(_top(1)).is_equal("C")


func test_a_multi_card_discard_counts_up_as_each_card_lands() -> void:
	_queue.speed_override = 0.5 # a stagger many frames long, so each landing is seen
	_seats[0].sync_to_state(_state(0, ["A", "B", "C"], []))
	await get_tree().process_frame
	_seats[0].sync_to_state(_state(0, [], ["A", "B", "C"]))
	_queue.enqueue(_discard(0, ["A", "B", "C"]))

	var seen: Array[String] = [_count(0)]
	for _i in range(240):
		if not _queue.is_busy():
			break
		await get_tree().process_frame
		if seen.back() != _count(0):
			seen.append(_count(0))
	assert_array(seen).contains_exactly(["0", "1", "2", "3"])


func test_a_card_landing_unanimated_on_top_shows_while_the_flight_plays() -> void:
	# An invade discard, then a card lands on top with no flight (one with
	# no known origin): the pile shows that card, not the cost card still in
	# the air.
	_seats[0].sync_to_state(_state(0, ["COST"], ["OLD"]))
	await get_tree().process_frame
	_seats[0].sync_to_state(_state(0, [], ["OLD", "COST", "VICTIM"]))
	_queue.enqueue(_discard(0, ["COST"], CardFlight.CAUSE_INVADE_DISCARD))

	assert_str(_count(0)).is_equal("2")
	assert_str(_top(0)).is_equal("VICTIM")
	await _drained()
	assert_str(_count(0)).is_equal("3")
	assert_str(_top(0)).is_equal("VICTIM")


func test_a_card_played_from_the_discard_pile_leaves_it_as_it_takes_off() -> void:
	# A play from the discard pile (EnterZone.Source.DISCARD) is a Showcase:
	# the pile keeps the card until it takes off, then no longer shows it
	# (hunterdurbin/godzilla-sim#373 review).
	_seats[0].sync_to_state(_state(0, [], ["OLD", "PLAYED"]))
	await get_tree().process_frame
	var played: PlayerState = _state(0, [], ["OLD"])
	played.push_zone_card(2, Cards.battle(1, 1000, "PLAYED"))
	_seats[0].sync_to_state(played)
	_queue.enqueue(CardFlight.make(["PLAYED"], LogPlace.location(0, LogPlace.AREA_DISCARD),
			LogPlace.location(0, LogPlace.AREA_ZONE, 2), CardFlight.CAUSE_PLAY_BATTLE, 1))

	assert_str(_count(0)).is_equal("2")
	assert_str(_top(0)).is_equal("PLAYED")
	for _i in range(600):
		if not _queue.is_busy():
			break
		await get_tree().process_frame
	assert_bool(_queue.is_busy()).is_false()
	assert_str(_count(0)).is_equal("1")
	assert_str(_top(0)).is_equal("OLD")


func test_a_client_starts_an_opponents_discard_from_its_face_down_hand() -> void:
	# A client holds placeholders for the opponent's hand, so the flight's
	# real id matches none: it takes off from the hand all the same (the
	# last face-down card, the one the shrinking hand drops), face down,
	# and turns face up on the way.
	var hidden: Array = []
	for i in range(3):
		hidden.append({"face_down": true, "id": "opponent_%d" % i})
	var opp: PlayerState = States.make_state({"p1": {"hand": hidden}}).players[1]
	_seats[1].sync_to_state(opp)
	_seats[1].set_hand_face_down(true)
	await get_tree().process_frame
	var last: Control = _seats[1].hand_manager.get_cards().back()

	_queue.enqueue_all([_discard(1, ["REAL"])] as Array[Dictionary])

	# The hand's place stands it in on the stage (the board) until it takes off.
	var standing := _stand_ins(_root)
	var stand_in: Control = standing.back() if not standing.is_empty() else null
	assert_object(stand_in).is_not_null()
	if stand_in == null:
		return
	assert_bool(stand_in.is_face_down).is_true()
	assert_vector(stand_in.global_position).is_equal_approx(last.global_position, Vector2(1, 1))
	await _drained()
	assert_str(_count(1)).is_equal("0") # the state never applied in this test


func test_flights_off_shows_the_discard_at_once() -> void:
	_queue.speed_override = 0.0
	_seats[0].sync_to_state(_state(0, ["R"], []))
	await get_tree().process_frame
	_seats[0].sync_to_state(_state(0, [], ["R"]))
	_queue.enqueue(_discard(0, ["R"]))

	assert_bool(_queue.is_busy()).is_false()
	assert_str(_count(0)).is_equal("1")


func _drained() -> void:
	for _i in range(240):
		if not _queue.is_busy():
			return
		await get_tree().process_frame
	fail("the flight queue never drained")


## The flying cards drawn on `stage` (top_level, not freed): a hand place's
## stand-ins before take-off, and the queue's flights.
static func _stand_ins(stage: Node) -> Array[Control]:
	var out: Array[Control] = []
	for child in stage.get_children():
		if child is Control and (child as Control).top_level and not child.is_queued_for_deletion():
			out.append(child as Control)
	return out
