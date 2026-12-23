extends GdUnitTestSuite

## Rage cards on the board (GLOSSARY Rage card;
## hunterdurbin/godzilla-sim-issue-tracker#247; hunterdurbin/godzilla-sim-issue-tracker#239 rows 5, 10, 11): each
## PlayerBoard's Rage slot shows one rage card per point of rage, built from
## the synced state (a reconnect or resync shows the right height), with
## the number as a badge on the stack. A Rage increase flies cards onto the
## stack, a decrease or the start-phase reset flies them off; the badge
## counts the cards on the stack as they land or leave, whichever order the
## state and the flight arrive in (host: state first; client: flight first).

const States := preload("res://tests/fixtures/states.gd")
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
		pb.is_mirrored = pid == 1 # the opponent's board, flipped on both axes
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


func _state(seat: int, rage: int) -> PlayerState:
	return States.make_state({"p%d" % seat: {"rage": rage}}).players[seat]


func _rage(seat: int, amount: int, cause: String) -> Dictionary:
	var ids: Array = []
	for i in range(amount):
		ids.append(CardFlight.RAGE_CARD_ID)
	var stack := LogPlace.location(seat, LogPlace.AREA_RAGE)
	var supply := LogPlace.location(seat, LogPlace.AREA_RAGE_SUPPLY)
	if cause == CardFlight.CAUSE_RAGE_INCREASE:
		return CardFlight.make(ids, supply, stack, cause, 1)
	return CardFlight.make(ids, stack, supply, cause, 1)


func _badge(seat: int) -> String:
	return _seats[seat].rage_label.text


func _shown(seat: int) -> int:
	return _seats[seat].rage_stack_count()


func test_the_stack_is_built_from_state_for_both_seats() -> void:
	_seats[0].sync_to_state(_state(0, 3))
	_seats[1].sync_to_state(_state(1, 5))

	assert_int(_shown(0)).is_equal(3)
	assert_str(_badge(0)).is_equal("3")
	assert_str(_seats[0].rage_threat_label.text).is_equal("(+15,000)")
	assert_int(_shown(1)).is_equal(5)
	assert_str(_badge(1)).is_equal("5")


func test_a_resync_rebuilds_the_stack_with_no_flight() -> void:
	_seats[0].sync_to_state(_state(0, 4))
	_seats[0].sync_to_state(_state(0, 1))
	assert_int(_shown(0)).is_equal(1)
	_seats[0].sync_to_state(_state(0, 0))
	assert_int(_shown(0)).is_equal(0)
	assert_str(_badge(0)).is_equal("0")


func test_stack_cards_sit_inside_the_rage_slot_each_offset_from_the_last() -> void:
	for seat in range(2):
		_seats[seat].sync_to_state(_state(seat, 3))
	await get_tree().process_frame
	for seat in range(2):
		var slot: Rect2 = _seats[seat].rage_display.get_global_rect()
		var rects: Array[Rect2] = []
		for i in range(3):
			rects.append(_seats[seat].rage_card_rect(i))
		for r in rects:
			assert_bool(r.has_area()).is_true()
			assert_bool(slot.grow(1.0).encloses(r)).override_failure_message(
					"seat %d card %s outside slot %s" % [seat, r, slot]).is_true()
		assert_vector(rects[1].position).is_not_equal(rects[0].position)
		assert_vector(rects[2].position - rects[1].position).is_equal_approx(
				rects[1].position - rects[0].position, Vector2(0.01, 0.01))


func test_a_host_increase_holds_the_badge_until_the_card_lands() -> void:
	_seats[0].sync_to_state(_state(0, 2))
	# Host order: the engine's mutation syncs the board, then it emits.
	_seats[0].sync_to_state(_state(0, 3))
	_queue.enqueue(_rage(0, 1, CardFlight.CAUSE_RAGE_INCREASE))

	assert_bool(_queue.is_busy()).is_true()
	assert_str(_badge(0)).is_equal("2")
	assert_int(_shown(0)).is_equal(2)
	# Every other number, the threat bonus included, is not held (row 11).
	assert_str(_seats[0].rage_threat_label.text).is_equal("(+15,000)")
	await _drained()
	assert_str(_badge(0)).is_equal("3")
	assert_int(_shown(0)).is_equal(3)


func test_a_client_increase_whose_state_applies_after_the_flight() -> void:
	_seats[1].sync_to_state(_state(1, 1))
	_queue.enqueue_all([_rage(1, 2, CardFlight.CAUSE_RAGE_INCREASE)] as Array[Dictionary])
	_seats[1].sync_to_state(_state(1, 3))

	assert_str(_badge(1)).is_equal("1")
	await _drained()
	assert_str(_badge(1)).is_equal("3")


func test_an_increase_of_n_lands_one_card_at_a_time() -> void:
	_queue.speed_override = 0.5 # a stagger many frames long, so each landing is seen
	_seats[0].sync_to_state(_state(0, 0))
	_seats[0].sync_to_state(_state(0, 3))
	_queue.enqueue(_rage(0, 3, CardFlight.CAUSE_RAGE_INCREASE))

	assert_array(await _badges_until_drained(0)).contains_exactly(["0", "1", "2", "3"])


func test_the_cards_of_one_increase_land_on_different_stack_places() -> void:
	_seats[0].sync_to_state(_state(0, 1))
	await get_tree().process_frame
	_seats[0].sync_to_state(_state(0, 4))
	_queue.speed_override = 0.5
	var landings: Array[Rect2] = []
	_queue.rage_card_launched.connect(func(to: Rect2) -> void: landings.append(to))
	_queue.enqueue(_rage(0, 3, CardFlight.CAUSE_RAGE_INCREASE))
	await _drained()

	assert_array(landings).contains_exactly(
			[_seats[0].rage_card_rect(1), _seats[0].rage_card_rect(2), _seats[0].rage_card_rect(3)])


func test_a_decrease_takes_cards_off_as_each_leaves() -> void:
	_queue.speed_override = 0.5
	_seats[0].sync_to_state(_state(0, 4))
	_seats[0].sync_to_state(_state(0, 1))
	_queue.enqueue(_rage(0, 3, CardFlight.CAUSE_RAGE_DECREASE))

	assert_str(_badge(0)).is_equal("4")
	assert_array(await _badges_until_drained(0)).contains_exactly(["4", "3", "2", "1"])


func test_the_reset_clears_the_stack_for_a_client_too() -> void:
	_seats[1].sync_to_state(_state(1, 3))
	_queue.enqueue_all([_rage(1, 3, CardFlight.CAUSE_RAGE_RESET)] as Array[Dictionary])
	_seats[1].sync_to_state(_state(1, 0))

	assert_str(_badge(1)).is_equal("3")
	assert_int(_shown(1)).is_equal(3)
	await _drained()
	assert_str(_badge(1)).is_equal("0")
	assert_int(_shown(1)).is_equal(0)


func test_a_client_decrease_whose_state_applies_after_the_flight() -> void:
	_seats[1].sync_to_state(_state(1, 4))
	_queue.enqueue_all([_rage(1, 1, CardFlight.CAUSE_RAGE_DECREASE)] as Array[Dictionary])
	_seats[1].sync_to_state(_state(1, 3))

	assert_str(_badge(1)).is_equal("4")
	await _drained()
	assert_str(_badge(1)).is_equal("3")


func test_an_increase_then_a_reset_queued_together_play_in_order() -> void:
	_queue.speed_override = 0.5 # a stagger many frames long, so each step is seen
	_seats[0].sync_to_state(_state(0, 1))
	_seats[0].sync_to_state(_state(0, 0))
	var increase := _rage(0, 2, CardFlight.CAUSE_RAGE_INCREASE)
	var clearing := _rage(0, 3, CardFlight.CAUSE_RAGE_RESET)
	clearing[CardFlight.KEY_GROUP] = 2
	_queue.enqueue_all([increase, clearing] as Array[Dictionary])

	assert_str(_badge(0)).is_equal("1")
	# The increase counts up, then the reset down: its first card takes off
	# in the frame the increase's last one lands, so "3" may never draw.
	var seen := await _badges_until_drained(0)
	assert_array(seen.slice(0, 2)).contains_exactly(["1", "2"])
	assert_array(seen.slice(-2)).contains_exactly(["1", "0"])


func test_a_stack_taller_than_its_drawn_layers_keeps_counting() -> void:
	var tall: int = _seats[0].RAGE_STACK_LAYERS + 3
	_seats[0].sync_to_state(_state(0, tall))
	await get_tree().process_frame

	assert_str(_badge(0)).is_equal(str(tall))
	assert_int(BoardReads.rage_faces_shown(_seats[0])).is_equal(_seats[0].RAGE_STACK_LAYERS)
	assert_bool(_seats[0].rage_card_rect(tall).has_area()).is_true()


func test_clearing_mid_flight_lets_the_next_increase_land_on_the_stack_top() -> void:
	_seats[0].sync_to_state(_state(0, 0))
	await get_tree().process_frame
	_seats[0].sync_to_state(_state(0, 3))
	_queue.speed_override = 0.5
	_queue.enqueue(_rage(0, 3, CardFlight.CAUSE_RAGE_INCREASE))
	for _i in range(10):
		await get_tree().process_frame
	_queue.clear() # a seek or rematch while cards are in the air
	assert_str(_badge(0)).is_equal("3")

	_seats[0].sync_to_state(_state(0, 4))
	var landings: Array[Rect2] = []
	_queue.rage_card_launched.connect(func(to: Rect2) -> void: landings.append(to))
	_queue.enqueue(_rage(0, 1, CardFlight.CAUSE_RAGE_INCREASE))
	await _drained()
	assert_array(landings).contains_exactly([_seats[0].rage_card_rect(3)])


func test_flights_off_shows_the_new_rage_at_once() -> void:
	_queue.speed_override = 0.0
	_seats[0].sync_to_state(_state(0, 0))
	_seats[0].sync_to_state(_state(0, 2))
	_queue.enqueue(_rage(0, 2, CardFlight.CAUSE_RAGE_INCREASE))

	assert_bool(_queue.is_busy()).is_false()
	assert_str(_badge(0)).is_equal("2")


func test_speed_dropping_to_off_mid_queue_lands_the_cards_with_no_face_made() -> void:
	_seats[0].sync_to_state(_state(0, 4))
	_seats[1].sync_to_state(_state(1, 0))
	_seats[1].sync_to_state(_state(1, 2))
	_queue.enqueue(_rage(0, 2, CardFlight.CAUSE_RAGE_DECREASE))
	_queue.enqueue(_rage(1, 2, CardFlight.CAUSE_RAGE_INCREASE))
	_seats[0].sync_to_state(_state(0, 2))
	assert_str(_badge(0)).is_equal("4")
	assert_str(_badge(1)).is_equal("0")
	# Off before the group plays: its places' legs lose their stage.
	var faces := {"n": 0}
	var count_face := func(node: Node) -> void:
		if node is TextureRect:
			faces["n"] += 1
	_root.child_entered_tree.connect(count_face)
	_queue.speed_override = 0.0
	await _drained()
	_root.child_entered_tree.disconnect(count_face)

	assert_str(_badge(0)).is_equal("2")
	assert_str(_badge(1)).is_equal("2")
	assert_int(faces["n"]).override_failure_message("no face stood in at Off").is_equal(0)


func test_clearing_the_queue_shows_the_state_rage() -> void:
	_seats[0].sync_to_state(_state(0, 0))
	_seats[0].sync_to_state(_state(0, 2))
	_queue.enqueue(_rage(0, 2, CardFlight.CAUSE_RAGE_INCREASE))
	_queue.clear()

	assert_str(_badge(0)).is_equal("2")
	assert_int(_shown(0)).is_equal(2)


func _badges_until_drained(seat: int) -> Array[String]:
	var seen: Array[String] = [_badge(seat)]
	for _i in range(240):
		if not _queue.is_busy():
			break
		await get_tree().process_frame
		if seen.back() != _badge(seat):
			seen.append(_badge(seat))
	return seen


func _drained() -> void:
	for _i in range(240):
		if not _queue.is_busy():
			return
		await get_tree().process_frame
	fail("the flight queue never drained")
