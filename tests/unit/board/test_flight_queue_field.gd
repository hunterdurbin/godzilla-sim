extends GdUnitTestSuite

## FlightQueue on real PlayerBoards: field → discard flights (Overload,
## Crush, destroys and their redirects, the strategy clear, the Burst
## discard; hunterdurbin/godzilla-sim-issue-tracker#245). A card leaving the
## field is stood in for at its slot until it takes off — the board's state
## may already have taken it away — and the pile it lands on (the discard
## pile, or the deck for a redirect to its bottom) holds its count until it
## lands (hunterdurbin/godzilla-sim-issue-tracker#239 row 11). The stand-ins
## are read on the stage (`BoardReads.stand_ins`): a zone's place makes them
## and hands each over as it takes off.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")
const BoardReads := preload("res://tests/fixtures/board_reads.gd")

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


func _slot_rect(seat: int, area: String, index: int) -> Rect2:
	var slots: Array[Slot] = _seats[seat].zone_slots if area == LogPlace.AREA_ZONE \
			else _seats[seat].strategy_slots
	return slots[index].get_global_rect()


## The flying cards on the stage, in the order they were made.
func _standing() -> Array[Control]:
	return BoardReads.stand_ins(_root)


func _drawn_center(card: Control) -> Vector2:
	return PlayerBoardScript.drawn_rect(card).get_center()


func test_a_destroyed_stack_stands_at_its_zone_and_lands_on_the_held_discard_pile() -> void:
	_seats[1].sync_to_state(_state(1, {"zone_cards": {2: Cards.battle(1, 1000, "TOP")}}))
	await get_tree().process_frame

	# Host order: the engine's mutation syncs the board, then it emits.
	_seats[1].sync_to_state(_state(1, {}, ["UNDER", "TOP"]))
	_queue.enqueue(_flight(1, ["TOP", "UNDER"], LogPlace.location(1, LogPlace.AREA_ZONE, 2),
			LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY))

	var standing := _standing()
	assert_int(standing.size()).override_failure_message("one stand-in per card").is_equal(2)
	if standing.size() != 2:
		return
	# TOP's stand-in is made first.
	assert_int(standing[0].z_index).override_failure_message("the top card stands on top") \
			.is_greater(standing[1].z_index)
	for fly: Control in standing:
		assert_vector(_drawn_center(fly)).is_equal_approx(
				_slot_rect(1, LogPlace.AREA_ZONE, 2).get_center(), Vector2(1, 1))
		assert_bool(fly.is_face_down).is_false()
	assert_str(_discard_count(1)).is_equal("0")
	await _drained()
	assert_str(_discard_count(1)).is_equal("2")
	assert_int(_standing().size()).is_equal(0)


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

	assert_int(_standing().size()).is_equal(1)
	assert_str(_discard_count(0)).is_equal("0")
	await _drained()
	assert_str(_discard_count(0)).is_equal("1")


func test_a_strategy_card_stands_turned_in_its_slot_as_the_slot_shows_it() -> void:
	_seats[0].sync_to_state(_state(0, {"strategy_zones": [Cards.strategy(1, "S1")]}))
	await get_tree().process_frame
	_seats[0].sync_to_state(_state(0, {}, ["S1"]))

	_queue.enqueue(_flight(0, ["S1"], LogPlace.location(0, LogPlace.AREA_STRATEGY, 0),
			LogPlace.AREA_DISCARD, CardFlight.CAUSE_STRATEGY_CLEAR))

	var standing := _standing()
	assert_int(standing.size()).is_equal(1)
	if standing.is_empty():
		return
	var fly: Control = standing[0]
	var slot := _slot_rect(0, LogPlace.AREA_STRATEGY, 0)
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


## hunterdurbin/godzilla-sim-issue-tracker#335: an All Together turn change
## moves and shrinks a board while a stand-in at its zone waits behind an
## earlier group; the stand-in follows its slot.
func test_a_waiting_field_stand_in_follows_its_slot_as_the_board_moves() -> void:
	_queue.speed_override = 0.25 # the first group plays for many frames
	_seats[1].sync_to_state(_state(1, {"zone_cards": {0: Cards.battle(1, 1000, "A"),
			2: Cards.battle(1, 1000, "B")}}))
	await get_tree().process_frame
	_seats[1].sync_to_state(_state(1, {}, ["A", "B"]))
	_queue.enqueue(CardFlight.make(["A"], LogPlace.location(1, LogPlace.AREA_ZONE, 0),
			LogPlace.location(1, LogPlace.AREA_DISCARD), CardFlight.CAUSE_DESTROY, 1))
	_queue.enqueue(CardFlight.make(["B"], LogPlace.location(1, LogPlace.AREA_ZONE, 2),
			LogPlace.location(1, LogPlace.AREA_DISCARD), CardFlight.CAUSE_DESTROY, 2))
	var standing := _standing()
	assert_int(standing.size()).is_equal(2)
	if standing.size() != 2:
		return
	var waiting := standing[1]
	assert_array(_seats[1].flight_place(LogPlace.AREA_ZONE, 2).waiting_stand_ins()) \
			.override_failure_message("zone 2's place keeps it waiting").contains_exactly([waiting])
	var was := _slot_rect(1, LogPlace.AREA_ZONE, 2)

	_seats[1].position += Vector2(200, 60)
	_seats[1].size = Vector2(700, 240)
	for _i in range(3):
		await get_tree().process_frame

	var now := _slot_rect(1, LogPlace.AREA_ZONE, 2)
	assert_bool(now.get_center().distance_to(was.get_center()) > 20.0) \
			.override_failure_message("the slot moved").is_true()
	assert_bool(is_instance_valid(waiting) and _queue.is_busy()) \
			.override_failure_message("still waiting behind the first group").is_true()
	var drawn := PlayerBoardScript.drawn_rect(waiting)
	assert_vector(drawn.get_center()).is_equal_approx(now.get_center(), Vector2(1, 1))
	assert_bool(now.grow(1.0).encloses(drawn)) \
			.override_failure_message("fits its slot as drawn now: %s in %s" % [drawn, now]).is_true()
	_queue.speed_override = 4.0 # the next group plays fast
	await _drained()


## hunterdurbin/godzilla-sim-issue-tracker#335: an opponent's hand follows
## its board across the All Together row; a stand-in where its card stood
## waits behind an earlier group and moves with the hand.
func test_a_waiting_hand_stand_in_moves_with_its_hand() -> void:
	_queue.speed_override = 0.25
	_seats[1].sync_to_state(_state(1, {"hand": [Cards.battle(1, 1000, "H1"), Cards.battle(1, 1000, "H2")]}))
	await get_tree().process_frame
	_seats[1].sync_to_state(_state(1, {}, ["H1", "H2"]))
	_queue.enqueue(CardFlight.make(["H1"], LogPlace.location(1, LogPlace.AREA_HAND),
			LogPlace.location(1, LogPlace.AREA_DISCARD), CardFlight.CAUSE_EFFECT_DISCARD, 1))
	_queue.enqueue(CardFlight.make(["H2"], LogPlace.location(1, LogPlace.AREA_HAND),
			LogPlace.location(1, LogPlace.AREA_DISCARD), CardFlight.CAUSE_EFFECT_DISCARD, 2))
	var standing := _standing()
	assert_int(standing.size()).is_equal(2)
	if standing.size() != 2:
		return
	var waiting := standing[1]
	var stood := waiting.position

	var hand: CardManager = _seats[1].hand_manager
	hand.position += Vector2(300, 40)
	for _i in range(3):
		await get_tree().process_frame

	assert_bool(is_instance_valid(waiting) and _queue.is_busy()) \
			.override_failure_message("still waiting behind the first group").is_true()
	assert_vector(waiting.position).is_equal_approx(stood + Vector2(300, 40), Vector2(0.5, 0.5))
	_queue.speed_override = 4.0 # the next group plays fast
	await _drained()


func test_flights_off_stands_in_nothing() -> void:
	_queue.speed_override = 0.0
	_seats[1].sync_to_state(_state(1, {}, ["X"]))
	_queue.enqueue(_flight(1, ["X"], LogPlace.location(1, LogPlace.AREA_ZONE, 0),
			LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY))

	assert_int(_standing().size()).is_equal(0)
	assert_str(_discard_count(1)).is_equal("1")


func test_switching_to_off_mid_queue_frees_a_field_stand_in_made_at_enqueue() -> void:
	_seats[1].sync_to_state(_state(1, {}, ["X"]))
	_queue.enqueue(_flight(1, ["X"], LogPlace.location(1, LogPlace.AREA_ZONE, 0),
			LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY))
	var standing := _standing()
	assert_int(standing.size()).override_failure_message("stood in at enqueue").is_equal(1)
	# Off before the group starts: it lands with no flight (§ T4's Off rule).
	_queue.speed_override = 0.0
	await _drained()
	await get_tree().process_frame

	assert_int(_standing().size()).is_equal(0)
	for fly in standing:
		assert_bool(is_instance_valid(fly)).override_failure_message("the stand-in is freed") \
				.is_false()
	assert_str(_discard_count(1)).is_equal("1")


func test_a_hidden_zone_lands_its_card_with_no_flight() -> void:
	_seats[1].visible = false
	_seats[1].sync_to_state(_state(1, {}, ["X"]))
	_queue.enqueue(_flight(1, ["X"], LogPlace.location(1, LogPlace.AREA_ZONE, 0),
			LogPlace.AREA_DISCARD, CardFlight.CAUSE_DESTROY))

	assert_int(_standing().size()).override_failure_message("nothing stands in").is_equal(0)
	var flew := false
	for _i in range(240):
		flew = flew or not _standing().is_empty()
		if not _queue.is_busy():
			break
		await get_tree().process_frame
	assert_bool(_queue.is_busy()).is_false()
	assert_bool(flew).override_failure_message("nothing flies").is_false()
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

	var standing := _standing()
	assert_int(standing.size()).is_equal(2)
	if standing.size() != 2:
		return
	# The top card's (R's flight is queued first) over the one under it.
	assert_int(standing[0].z_index).is_greater(standing[1].z_index)
	await _drained()
