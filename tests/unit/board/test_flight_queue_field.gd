extends GdUnitTestSuite

## FlightQueue on real PlayerBoards: field → discard flights (Overload,
## Crush, destroys and their redirects, the strategy clear, the Burst
## discard; hunterdurbin/godzilla-sim-issue-tracker#245). A card leaving the
## field is stood in for at its slot until it takes off — the board's state
## may already have taken it away — and the pile it lands on (the discard
## pile, or the deck for a redirect to its bottom) holds its count until it
## lands (hunterdurbin/godzilla-sim-issue-tracker#239 row 11).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

const BOARD_SOURCE := """extends Control
var player1_board: Control
var player2_board: Control
func acting_seat() -> int:
	return 0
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
		_root.set("player%d_board" % (pid + 1), pb)
		_seats.append(pb)
	_queue = FlightQueue.new()
	_queue.name = "FlightQueue"
	_root.add_child(_queue)
	add_child(_root)
	_queue.speed_override = 4.0


func after_test() -> void:
	_queue.clear()


func _state(seat: int, opts: Dictionary, discard_ids: Array = [], deck_ids: Array = []) -> PlayerState:
	var player: PlayerState = States.make_state({"allow_illegal": true, "p%d" % seat: opts}).players[seat]
	for id: String in discard_ids:
		player.discard_pile.append(Cards.battle(1, 1000, id))
	for id: String in deck_ids:
		player.main_deck.append(Cards.battle(1, 1000, id))
	return player


func _flight(seat: int, ids: Array, from: Dictionary, to_area: String, cause: String) -> Dictionary:
	return CardFlight.make(ids, from, LogPlace.location(seat, to_area), cause, 1)


func _discard_count(seat: int) -> String:
	return _seats[seat]._discard_count_badge.text


func _deck_count(seat: int) -> String:
	return _seats[seat]._deck_count_badge.text


func _slot_center(seat: int, area: String, index: int) -> Vector2:
	return _seats[seat].flight_rect(area, index).get_center()


func _drawn_center(card: Control) -> Vector2:
	return PlayerBoardScript.drawn_rect(card).get_center()


func test_a_destroyed_stack_stands_at_its_zone_and_lands_on_the_held_discard_pile() -> void:
	_seats[1].sync_to_state(_state(1, {"zone_cards": {2: Cards.battle(1, 1000, "TOP")}}))
	await get_tree().process_frame

	# Host order: the engine's mutation syncs the board, then it emits.
	_seats[1].sync_to_state(_state(1, {}, ["UNDER", "TOP"]))
	_queue.enqueue(_flight(1, ["TOP", "UNDER"], LogPlace.location(1, LogPlace.AREA_ZONE, 2),
			LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY))

	assert_int(_queue._flying.size()).override_failure_message("one stand-in per card").is_equal(2)
	var stand_ins: Array[Control] = _queue._groups.back().entries[0].stand_ins
	assert_int(stand_ins[0].z_index).override_failure_message("the top card stands on top") \
			.is_greater(stand_ins[1].z_index)
	for fly: Control in _queue._flying:
		assert_vector(_drawn_center(fly)).is_equal_approx(
				_slot_center(1, LogPlace.AREA_ZONE, 2), Vector2(1, 1))
		assert_bool(fly.is_face_down).is_false()
	assert_str(_discard_count(1)).is_equal("0")
	await _drained()
	assert_str(_discard_count(1)).is_equal("2")
	assert_int(_queue._flying.size()).is_equal(0)


func test_a_redirect_to_the_deck_bottom_holds_the_decks_count_until_it_lands() -> void:
	_seats[0].sync_to_state(_state(0, {"zone_cards": {4: Cards.battle(1, 1000, "R")}}, [], ["D0"]))
	await get_tree().process_frame

	_seats[0].sync_to_state(_state(0, {}, [], ["D0", "R"]))
	_queue.enqueue(_flight(0, ["R"], LogPlace.location(0, LogPlace.AREA_ZONE, 4),
			LogPlace.AREA_DECK, CardFlight.CAUSE_CRUSH))

	assert_str(_deck_count(0)).is_equal("1")
	await _drained()
	assert_str(_deck_count(0)).is_equal("2")


func test_a_client_stands_in_before_its_state_applies() -> void:
	# Envelope order on a client: flights first, then the state. The zone
	# card is still on the board when the stand-in covers it.
	_seats[0].sync_to_state(_state(0, {"zone_cards": {5: Cards.battle(1, 1000, "OLD")}}))
	await get_tree().process_frame

	_queue.enqueue_all([_flight(0, ["OLD"], LogPlace.location(0, LogPlace.AREA_ZONE, 5),
			LogPlace.AREA_DISCARD, CardFlight.CAUSE_OVERLOAD)] as Array[Dictionary])
	_seats[0].sync_to_state(_state(0, {"zone_cards": {5: Cards.battle(1, 1000, "NEW")}}, ["OLD"]))

	assert_int(_queue._flying.size()).is_equal(1)
	assert_str(_discard_count(0)).is_equal("0")
	await _drained()
	assert_str(_discard_count(0)).is_equal("1")


func test_a_strategy_card_stands_turned_in_its_slot_as_the_slot_shows_it() -> void:
	_seats[0].sync_to_state(_state(0, {"strategy_zones": [Cards.strategy(1, "S1")]}))
	await get_tree().process_frame
	_seats[0].sync_to_state(_state(0, {}, ["S1"]))

	_queue.enqueue(_flight(0, ["S1"], LogPlace.location(0, LogPlace.AREA_STRATEGY, 0),
			LogPlace.AREA_DISCARD, CardFlight.CAUSE_STRATEGY_CLEAR))

	assert_int(_queue._flying.size()).is_equal(1)
	if _queue._flying.is_empty():
		return
	var fly: Control = _queue._flying[0]
	var slot: Rect2 = _seats[0].flight_rect(LogPlace.AREA_STRATEGY, 0)
	assert_vector(_drawn_center(fly)).is_equal_approx(slot.get_center(), Vector2(1, 1))
	var drawn: Rect2 = PlayerBoardScript.drawn_rect(fly)
	assert_bool(slot.grow(1.0).encloses(drawn)).override_failure_message(
			"%s does not fit in the slot %s" % [drawn, slot]).is_true()
	await _drained()
	assert_str(_discard_count(0)).is_equal("1")


func test_the_burst_card_leaves_from_the_monster() -> void:
	_seats[0].sync_to_state(_state(0, {"monster_zone": 2}))
	await get_tree().process_frame

	_queue.enqueue(_flight(0, ["BURST"], LogPlace.location(0, LogPlace.AREA_MONSTER),
			LogPlace.AREA_DISCARD, CardFlight.CAUSE_BURST_DISCARD))

	assert_bool(_queue.is_busy()).is_true()
	await _drained()


func test_flights_off_stands_in_nothing() -> void:
	_queue.speed_override = 0.0
	_seats[1].sync_to_state(_state(1, {}, ["X"]))
	_queue.enqueue(_flight(1, ["X"], LogPlace.location(1, LogPlace.AREA_ZONE, 0),
			LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY))

	assert_int(_queue._flying.size()).is_equal(0)
	assert_str(_discard_count(1)).is_equal("1")


func _drained() -> void:
	for _i in range(240):
		if not _queue.is_busy():
			return
		await get_tree().process_frame
	fail("the flight queue never drained")


func test_a_redirected_stack_keeps_its_top_card_on_top_while_it_stands() -> void:
	# One group, two flights from zone 3: the top card to the deck, the card
	# under it to the discard pile. The top card is drawn over the other
	# (z_index: a top_level card's draw order ignores the tree order).
	var from := LogPlace.location(0, LogPlace.AREA_ZONE, 3)
	_seats[0].sync_to_state(_state(0, {}, ["UNDER"], ["R"]))
	_queue.enqueue(_flight(0, ["R"], from, LogPlace.AREA_DECK, CardFlight.CAUSE_DESTROY))
	_queue.enqueue(_flight(0, ["UNDER"], from, LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY))

	assert_int(_queue._flying.size()).is_equal(2)
	if _queue._flying.size() != 2:
		return
	var top: Control = _queue._groups.back().entries[0].stand_ins[0]
	var under: Control = _queue._groups.back().entries[1].stand_ins[0]
	assert_int(top.z_index).is_greater(under.z_index)
	await _drained()
