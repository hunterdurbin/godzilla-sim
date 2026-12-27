extends GdUnitTestSuite

## FlightQueue on real PlayerBoards: a client queues a broadcast's flights
## before that broadcast's state applies (MultiplayerSync._rpc_receive_state),
## and the drawn hand cards must still stay hidden until they land, with the
## deck count held (hunterdurbin/godzilla-sim-issue-tracker#239 row 11,
## #241 review Q6). Also: a flight whose first card is not in the hand never
## leaves a later card hidden for good.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const PlayerBoardScriptRef := preload("res://scenes/board/player_board.gd")

const BOARD_SOURCE := """extends Control
var player_boards: Array[Control] = []
"""

var _root: Control
var _queue: FlightQueue
var _seat0: Control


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
	_seat0 = _root.player_boards[0]
	_queue = FlightQueue.new()
	_queue.name = "FlightQueue"
	_root.add_child(_queue)
	add_child(_root)
	_queue.speed_override = 4.0


func after_test() -> void:
	_queue.clear()


## Stop the flights where they are: the queue's and the cards' tweens are
## bound to nodes under `_root`, so no frame, however long, moves them on, while
## the queue's deferred calls (take-offs, a hand's late claim) still run. For
## what must be read before a card lands; `_release_flights` before `_drained`.
func _hold_flights() -> void:
	_root.process_mode = Node.PROCESS_MODE_DISABLED


func _release_flights() -> void:
	_root.process_mode = Node.PROCESS_MODE_INHERIT


func _state(hand_ids: Array, deck_size: int) -> PlayerState:
	var hand: Array = []
	for id: String in hand_ids:
		hand.append(Cards.battle(1, 1000, id))
	var deck: Array = []
	for i in range(deck_size):
		deck.append(Cards.battle(1, 1000, "DECK_%d" % i))
	return States.make_state({"p0": {"hand": hand, "main_deck": deck}}).players[0]


func _draw(ids: Array) -> Dictionary:
	return CardFlight.make(ids, LogPlace.location(0, LogPlace.AREA_DECK),
			LogPlace.location(0, LogPlace.AREA_HAND), CardFlight.CAUSE_DRAW, 1)


func _shown(id: String) -> float:
	for card: Control in _seat0.hand_manager.get_cards():
		if card.card_data.get("id", "") == id:
			return card.modulate.a
	return -1.0


func test_a_client_hides_cards_whose_state_applies_after_the_flight() -> void:
	_seat0.sync_to_state(_state(["OLD"], 10))
	await get_tree().process_frame

	_hold_flights()
	# Envelope order on a client: flights first, then the state.
	_queue.enqueue_all([_draw(["NEW_1", "NEW_2"])] as Array[Dictionary])
	_seat0.sync_to_state(_state(["OLD", "NEW_1", "NEW_2"], 8))
	await get_tree().process_frame

	assert_bool(_queue.is_busy()).is_true()
	assert_float(_shown("NEW_1")).is_equal(0.0)
	assert_float(_shown("NEW_2")).is_equal(0.0)
	assert_float(_shown("OLD")).is_equal(1.0)
	assert_bool(PlayerBoardScriptRef.is_in_flight(_card("NEW_1"))).is_true()

	_release_flights()
	await _drained()
	assert_float(_shown("NEW_1")).is_equal(1.0)
	assert_float(_shown("NEW_2")).is_equal(1.0)
	assert_str(_seat0._deck_count_badge.text).is_equal("8")


func test_a_draw_cleared_before_its_late_claim_hides_nothing() -> void:
	# A client's draw is cleared in the frame it is queued (a rematch): its
	# hold is stale (FlightPlace epoch), so its late claim no longer hides
	# the card when the state applies, and no flight is left to land it.
	_seat0.sync_to_state(_state([], 10))
	await get_tree().process_frame
	_queue.enqueue_all([_draw(["NEW_1"])] as Array[Dictionary])
	_queue.clear()
	_seat0.sync_to_state(_state(["NEW_1"], 9))
	await get_tree().process_frame
	assert_float(_shown("NEW_1")).override_failure_message("the stale late claim hid it").is_equal(1.0)


func test_the_deck_count_is_held_until_the_cards_take_off() -> void:
	_seat0.sync_to_state(_state([], 10))
	await get_tree().process_frame
	_queue.enqueue_all([_draw(["N1", "N2", "N3"])] as Array[Dictionary])
	_seat0.sync_to_state(_state(["N1", "N2", "N3"], 7))

	assert_str(_seat0._deck_count_badge.text).is_equal("10")
	await _drained()
	assert_str(_seat0._deck_count_badge.text).is_equal("7")


func test_a_missing_first_card_does_not_strand_a_later_one() -> void:
	_seat0.sync_to_state(_state([], 10))
	await get_tree().process_frame
	_hold_flights()
	# "GONE" never reaches the hand; "HERE" does.
	_queue.enqueue_all([_draw(["GONE", "HERE"])] as Array[Dictionary])
	_seat0.sync_to_state(_state(["HERE"], 9))
	await get_tree().process_frame
	assert_float(_shown("HERE")).is_equal(0.0)

	_release_flights()
	await _drained()
	assert_float(_shown("HERE")).is_equal(1.0)


func test_switching_to_off_lands_what_is_queued_at_once() -> void:
	_seat0.sync_to_state(_state([], 10))
	await get_tree().process_frame
	_queue.enqueue_all([_draw(["N1"])] as Array[Dictionary])
	_seat0.sync_to_state(_state(["N1"], 9))
	_queue.speed_override = 0.0 # the Animation speed option set to Off mid-match
	await _drained()
	assert_float(_shown("N1")).is_equal(1.0)
	assert_int(_queue._flying.size()).is_equal(0)
	assert_str(_seat0._deck_count_badge.text).is_equal("9")


func test_a_group_keeps_its_speed_when_the_setting_changes() -> void:
	_seat0.sync_to_state(_state([], 10))
	await get_tree().process_frame
	_queue.enqueue_all([_draw(["N1"])] as Array[Dictionary])
	_seat0.sync_to_state(_state(["N1"], 9))
	await get_tree().process_frame
	await get_tree().process_frame
	var started := _queue._group_speed
	_queue.speed_override = 0.5 # changed while the group plays
	assert_float(_queue._group_speed).is_equal(started)
	assert_float(_queue.speed).is_equal(0.5)
	await _drained()


## hunterdurbin/godzilla-sim-issue-tracker#251: a drawn card that leaves the
## hand (played, discarded) while its draw flight still waits in the queue is
## freed before it takes off; the queue must still drain.
func test_a_hand_card_freed_before_its_take_off_does_not_stall_the_queue() -> void:
	_queue.speed_override = 0.5
	_seat0.sync_to_state(_state([], 10))
	await get_tree().process_frame
	_hold_flights() # N2's stagger never runs out: it has not taken off
	_queue.enqueue_all([_draw(["N1", "N2"])] as Array[Dictionary])
	_seat0.sync_to_state(_state(["N1", "N2"], 8))
	await get_tree().process_frame
	assert_bool(_queue.is_busy()).is_true()

	_seat0.sync_to_state(_state(["N1"], 8)) # N2 leaves the hand before it flies
	await get_tree().process_frame
	_release_flights()
	await _drained()
	assert_float(_shown("N1")).is_equal(1.0)
	assert_int(_queue._flying.size()).is_equal(0)


## #251: the same card freed mid-flight: it flies on to where its hand card
## last stood and lands.
func test_a_hand_card_freed_mid_flight_does_not_stall_the_queue() -> void:
	_queue.speed_override = 0.5
	_seat0.sync_to_state(_state([], 10))
	await get_tree().process_frame
	_queue.enqueue_all([_draw(["N1"])] as Array[Dictionary])
	_seat0.sync_to_state(_state(["N1"], 9))
	for _i in range(60):
		if not _queue._flying.is_empty():
			break
		await get_tree().process_frame
	assert_int(_queue._flying.size()).is_equal(1)

	var fly: Control = _queue._flying[0]
	_seat0.sync_to_state(_state([], 9))
	await get_tree().process_frame
	await get_tree().process_frame
	var frozen_at := fly.position
	await get_tree().process_frame
	await get_tree().process_frame
	assert_bool(is_instance_valid(fly)).is_true() # still flying: the check below must run
	assert_vector(fly.position).is_not_equal(frozen_at)
	await _drained()
	assert_int(_queue._flying.size()).is_equal(0)


func _card(id: String) -> Control:
	for card: Control in _seat0.hand_manager.get_cards():
		if card.card_data.get("id", "") == id:
			return card
	return null


func _drained() -> void:
	for _i in range(240):
		if not _queue.is_busy():
			return
		await get_tree().process_frame
	fail("the flight queue never drained")
