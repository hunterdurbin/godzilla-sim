extends GdUnitTestSuite

## The flight queue catches up instead of holding a person's actions
## (hunterdurbin/godzilla-sim-issue-tracker#338, decisions Q178–Q181;
## ADR 0012 as amended): every group plays faster by the backlog waiting
## behind it (`backlog_factor`), everything queued jumps to the top speed
## once a person acts while busy (`catch_up`), and the group playing with
## nothing behind it plays at the user's speed, so the last card visibly
## lands.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const BOARD_SOURCE := """extends Control
var player_boards: Array[Control] = []
"""

var _root: Control
var _queue: FlightQueue
var _seat0: Control
var _saved_forced: int = -1


func before_test() -> void:
	# The speed is the queue's own (`speed_override`), whatever the mode.
	_saved_forced = FlightQueue.forced_mode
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
	_queue.speed_override = 1.0


func after_test() -> void:
	_queue.clear()
	FlightQueue.forced_mode = _saved_forced


func _state(hand_ids: Array, deck_size: int) -> PlayerState:
	var hand: Array = []
	for id: String in hand_ids:
		hand.append(Cards.battle(1, 1000, id))
	var deck: Array = []
	for i in range(deck_size):
		deck.append(Cards.battle(1, 1000, "DECK_%d" % i))
	return States.make_state({"p0": {"hand": hand, "main_deck": deck}}).players[0]


## A draw of `id`, its own group `group`.
func _draw(id: String, group: int) -> Dictionary:
	return CardFlight.make([id], LogPlace.location(0, LogPlace.AREA_DECK),
			LogPlace.location(0, LogPlace.AREA_HAND), CardFlight.CAUSE_DRAW, group)


## Three draws, three groups, queued as a client queues them (then the state).
func _queue_three_draws() -> void:
	_seat0.sync_to_state(_state([], 10))
	await get_tree().process_frame
	_queue.enqueue_all([_draw("N1", 1), _draw("N2", 2), _draw("N3", 3)] as Array[Dictionary])
	_seat0.sync_to_state(_state(["N1", "N2", "N3"], 7))
	await _until_flying()


func _until_flying() -> void:
	for _i in range(60):
		if not _queue._flying.is_empty():
			return
		await get_tree().process_frame
	fail("no card took off")


func _drained() -> void:
	for _i in range(600):
		if not _queue.is_busy():
			return
		await get_tree().process_frame
	fail("the flight queue never drained")


## The catch-up factor the queue last set on its running tweens (`_factor`,
## cached: Tween has no speed_scale getter), once it has a tween running to
## set it on. What a tween does with it, test_catching_up_cuts_a_showcase_short
## steps through.
func _running_factor() -> float:
	var running := false
	for tween: Tween in _queue._tweens:
		running = running or tween.is_valid()
	assert_bool(running).override_failure_message("no tween is running").is_true()
	return _queue._factor


func _shown(id: String) -> float:
	for card: Control in _seat0.hand_manager.get_cards():
		if card.card_data.get("id", "") == id:
			return card.modulate.a
	return -1.0


# --- The curve ---

func test_the_backlog_factor_grows_by_half_per_waiting_group_to_the_cap() -> void:
	assert_float(FlightQueue.backlog_factor(0)).is_equal(1.0)
	assert_float(FlightQueue.backlog_factor(1)).is_equal(1.5)
	assert_float(FlightQueue.backlog_factor(2)).is_equal(2.0)
	assert_float(FlightQueue.backlog_factor(4)).is_equal(3.0)
	assert_float(FlightQueue.backlog_factor(6)).is_equal(FlightQueue.CATCH_UP_FACTOR)
	assert_float(FlightQueue.backlog_factor(40)).is_equal(FlightQueue.CATCH_UP_FACTOR)
	assert_float(FlightQueue.backlog_factor(-1)).is_equal(1.0)


func test_one_group_at_a_time_plays_at_the_users_speed() -> void:
	_seat0.sync_to_state(_state([], 10))
	await get_tree().process_frame
	_queue.enqueue(_draw("N1", 1))
	_seat0.sync_to_state(_state(["N1"], 9))
	await _until_flying()
	assert_float(_queue.catch_up_factor()).is_equal(1.0)
	assert_float(_running_factor()).is_equal(1.0)
	await _drained()


# --- The backlog ---

func test_the_group_playing_speeds_up_by_the_groups_waiting_behind_it() -> void:
	await _queue_three_draws()
	# N1 plays; N2 and N3 wait.
	assert_int(_queue.waiting()).is_equal(2)
	assert_float(_queue.catch_up_factor()).is_equal(2.0)
	await get_tree().process_frame
	assert_float(_running_factor()).is_equal(2.0)
	await _drained()
	for id: String in ["N1", "N2", "N3"]:
		assert_float(_shown(id)).override_failure_message("%s never landed" % id).is_equal(1.0)


func test_a_group_queued_mid_flight_speeds_up_the_one_playing() -> void:
	_seat0.sync_to_state(_state([], 10))
	await get_tree().process_frame
	_queue.enqueue(_draw("N1", 1))
	_seat0.sync_to_state(_state(["N1"], 9))
	await _until_flying()
	assert_float(_running_factor()).is_equal(1.0)

	_queue.enqueue(_draw("N2", 2))
	_seat0.sync_to_state(_state(["N1", "N2"], 8))
	assert_float(_running_factor()).is_equal(1.5)
	await _drained()


# --- A person acts ---

func test_a_person_acting_while_busy_jumps_everything_queued_to_top_speed() -> void:
	await _queue_three_draws()
	_queue.catch_up()
	assert_float(_queue.catch_up_factor()).is_equal(FlightQueue.CATCH_UP_FACTOR)
	assert_float(_running_factor()).is_equal(FlightQueue.CATCH_UP_FACTOR)

	# The last group, with nothing behind it, plays at the user's speed.
	for _i in range(600):
		if _queue.waiting() == 0 and not _queue._flying.is_empty():
			break
		await get_tree().process_frame
	assert_bool(_queue.waiting() == 0).is_true()
	assert_float(_queue.catch_up_factor()).is_equal(1.0)
	await get_tree().process_frame
	assert_float(_running_factor()).is_equal(1.0)
	await _drained()
	assert_float(_queue.catch_up_factor()).is_equal(1.0)
	for id: String in ["N1", "N2", "N3"]:
		assert_float(_shown(id)).override_failure_message("%s never landed" % id).is_equal(1.0)


func test_catching_up_cuts_a_showcase_short() -> void:
	# A play's Showcase (2 × 0.35 s travel + the 0.7 s hold at speed 1) with
	# a draw waiting behind it: 1.5× by the backlog, 4× once a person acts.
	var play := CardFlight.make(["P1"], LogPlace.location(0, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_ZONE, 0), CardFlight.CAUSE_PLAY_BATTLE, 1)
	_queue.enqueue(play)
	_queue.enqueue(_draw("N1", 2))
	await _until_flying()
	var showcase: Variant = _queue._current
	var running: Array[Tween] = []
	for tween: Tween in _queue._tweens:
		if tween.is_valid():
			running.append(tween)
	assert_int(running.size()).override_failure_message("one tween: the Showcase's").is_equal(1)
	var whole := 2.0 * FlightQueue.FLIGHT_TIME + FlightQueue.showcase_hold_for(
			GameSettings.AnimationSpeed.NORMAL)
	_queue.catch_up()
	# A quarter of the Showcase plus a little, stepped by hand: at 4× it ends
	# (at the backlog's 1.5× it would still be mid-board).
	running[0].custom_step(whole / FlightQueue.CATCH_UP_FACTOR + 0.01)
	assert_bool(_queue._current != showcase).override_failure_message(
			"the Showcase did not land when stepped a quarter of its time at 4x").is_true()
	await _drained()


func test_catching_up_when_idle_does_nothing() -> void:
	_queue.catch_up()
	assert_float(_queue.catch_up_factor()).is_equal(1.0)
	# Nothing was kept for later: a backlog queued now is not caught up.
	_queue.enqueue(_draw("N1", 1))
	_queue.enqueue(_draw("N2", 2))
	assert_float(_queue.catch_up_factor()).is_equal(FlightQueue.backlog_factor(2))


func test_a_clear_drops_the_catch_up() -> void:
	await _queue_three_draws()
	_queue.catch_up()
	_queue.clear()
	assert_float(_queue.catch_up_factor()).is_equal(1.0)
	assert_array(_queue._tweens).is_empty()


# --- A hand card answered before it lands (Q197) ---
# A person may now answer a prompt that offers a card still flying into the
# hand (a draw, then a discard prompt): the card leaves the hand before its
# draw lands. It must be drawn once at a time (never a stand-in beside the
# flying card), and nothing may be left behind once the queue drains.

func _discard(id: String, group: int) -> Dictionary:
	return CardFlight.make([id], LogPlace.location(0, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_DISCARD), CardFlight.CAUSE_EFFECT_DISCARD, group)


## The visible Controls under the board showing card `id`: hand cards, stand-ins
## and flying cards alike.
func _visuals_of(id: String) -> int:
	var n := 0
	for node: Node in _root.find_children("*", "Control", true, false):
		var card := node as Control
		if card == null or not "card_data" in card or card.is_queued_for_deletion():
			continue
		if str(card.card_data.get("id", "")) != id or not card.is_visible_in_tree():
			continue
		if card.modulate.a > 0.01 and card.self_modulate.a > 0.01:
			n += 1
	return n


func _flight_cards_left() -> int:
	var n := 0
	for node: Node in get_tree().get_nodes_in_group(FlightQueue.FLIGHT_CARD_GROUP):
		if not node.is_queued_for_deletion() and _root.is_ancestor_of(node):
			n += 1
	return n


## Watches every frame until the queue drains: the most visuals of `id`
## seen at once.
func _most_visuals_until_drained(id: String) -> int:
	var most := 0
	for _i in range(600):
		most = maxi(most, _visuals_of(id))
		if not _queue.is_busy():
			break
		await get_tree().process_frame
	assert_bool(_queue.is_busy()).override_failure_message("the queue never drained").is_false()
	await get_tree().process_frame
	await get_tree().process_frame
	return most


func test_a_drawn_card_discarded_before_it_lands_on_a_host_is_drawn_once() -> void:
	var loose: Array[String] = []
	_queue.loose_card_freed.connect(func(origin: String) -> void: loose.append(origin))
	_seat0.sync_to_state(_state(["OLD"], 10))
	await get_tree().process_frame
	# Host order: the board syncs, then the engine emits.
	_seat0.sync_to_state(_state(["OLD", "N1"], 9))
	_queue.enqueue(_draw("N1", 1))
	await _until_flying()
	# The person answers the discard prompt at once, N1 still flying in.
	_seat0.sync_to_state(_state(["OLD"], 9))
	_queue.enqueue(_discard("N1", 2))
	_queue.catch_up()
	var most := await _most_visuals_until_drained("N1")
	assert_int(most).override_failure_message("N1 was drawn %d times at once" % most).is_less_equal(1)
	assert_int(_flight_cards_left()).is_equal(0)
	assert_array(loose).is_empty()
	assert_float(_shown("OLD")).is_equal(1.0)


func test_a_drawn_card_discarded_before_it_lands_on_a_client_is_drawn_once() -> void:
	var loose: Array[String] = []
	_queue.loose_card_freed.connect(func(origin: String) -> void: loose.append(origin))
	_seat0.sync_to_state(_state(["OLD"], 10))
	await get_tree().process_frame
	# Client order: a broadcast's flights, then its state.
	_queue.enqueue(_draw("N1", 1))
	_seat0.sync_to_state(_state(["OLD", "N1"], 9))
	await _until_flying()
	_queue.enqueue(_discard("N1", 2))
	_seat0.sync_to_state(_state(["OLD"], 9))
	_queue.catch_up()
	var most := await _most_visuals_until_drained("N1")
	assert_int(most).override_failure_message("N1 was drawn %d times at once" % most).is_less_equal(1)
	assert_int(_flight_cards_left()).is_equal(0)
	assert_array(loose).is_empty()
	assert_float(_shown("OLD")).is_equal(1.0)
