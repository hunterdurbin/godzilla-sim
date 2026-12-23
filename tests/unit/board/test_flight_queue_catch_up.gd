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
	_queue.speed_override = 1.0


func after_test() -> void:
	_queue.clear()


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


## The factor the queue's running tweens play at (Tween has no speed_scale
## getter: `_retime` sets each to `_factor`), checked to have a tween to set.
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
	assert_int(_queue._groups.size()).is_equal(2)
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
		if _queue._groups.is_empty() and not _queue._flying.is_empty():
			break
		await get_tree().process_frame
	assert_bool(_queue._groups.is_empty()).is_true()
	assert_float(_queue.catch_up_factor()).is_equal(1.0)
	await get_tree().process_frame
	assert_float(_running_factor()).is_equal(1.0)
	await _drained()
	assert_bool(_queue._catching_up).override_failure_message(
			"the catch-up outlived the queue").is_false()
	for id: String in ["N1", "N2", "N3"]:
		assert_float(_shown(id)).override_failure_message("%s never landed" % id).is_equal(1.0)


func test_catching_up_cuts_a_showcase_short() -> void:
	_queue.speed_override = -1.0
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.NORMAL
	var play := CardFlight.make(["P1"], LogPlace.location(0, LogPlace.AREA_HAND),
			LogPlace.location(0, LogPlace.AREA_ZONE, 0), CardFlight.CAUSE_PLAY_BATTLE, 1)
	_queue.enqueue(play)
	_queue.enqueue(_draw("N1", 2))
	await _until_flying()
	var started := Time.get_ticks_msec()
	_queue.catch_up()
	await _drained()
	var took := Time.get_ticks_msec() - started
	FlightQueue.forced_mode = -1
	# At Normal the Showcase alone is 2 × 0.35 s + 0.7 s; at top speed its
	# rest, plus the draw at the user's speed, ends well inside that.
	assert_int(took).override_failure_message("the catch-up took %d ms" % took).is_less(1200)


func test_catching_up_when_idle_does_nothing() -> void:
	_queue.catch_up()
	assert_bool(_queue._catching_up).is_false()
	assert_float(_queue.catch_up_factor()).is_equal(1.0)


func test_a_clear_drops_the_catch_up() -> void:
	await _queue_three_draws()
	_queue.catch_up()
	_queue.clear()
	assert_bool(_queue._catching_up).is_false()
	assert_float(_queue.catch_up_factor()).is_equal(1.0)
	assert_array(_queue._tweens).is_empty()
