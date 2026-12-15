extends GdUnitTestSuite

## The Animation speed option (hunterdurbin/godzilla-sim-issue-tracker#242,
## track hunterdurbin/godzilla-sim-issue-tracker#239 rows 6 and 12): Off / Fast / Normal maps to the flight queue's speed
## and Showcase hold, is read live (a change applies to the next flight
## group), and a forced mode (tests, harness) wins over the user's setting.

const BOARD_SOURCE := """extends Control
var player1_board: Control
var player2_board: Control
func acting_seat() -> int:
	return 0
"""


## Records each card's launch delay instead of launching it.
class DelayRecordingQueue extends FlightQueue:
	var delays: Array[float] = []

	func _launch(_entry: FlightQueue.Entry, _k: int, delay: float, _at_epoch: int) -> void:
		delays.append(delay)


var _saved_mode: int
var _saved_forced: int


func before_test() -> void:
	_saved_mode = GameSettings.animation_speed
	_saved_forced = FlightQueue.forced_mode


func after_test() -> void:
	GameSettings.animation_speed = _saved_mode
	FlightQueue.forced_mode = _saved_forced


func _queue() -> FlightQueue:
	return auto_free(FlightQueue.new())


func _draw() -> Dictionary:
	return CardFlight.make(["A"], LogPlace.location(0, LogPlace.AREA_DECK),
			LogPlace.location(0, LogPlace.AREA_HAND), CardFlight.CAUSE_DRAW, 1)


func test_the_default_is_normal() -> void:
	assert_int(GameSettings.AnimationSpeed.NORMAL).is_equal(2)
	var fresh: Node = auto_free(load("res://scripts/settings/game_settings.gd").new())
	assert_int(fresh.animation_speed).is_equal(GameSettings.AnimationSpeed.NORMAL)


func test_each_mode_has_a_speed() -> void:
	assert_float(FlightQueue.speed_for(GameSettings.AnimationSpeed.OFF)).is_equal(0.0)
	assert_float(FlightQueue.speed_for(GameSettings.AnimationSpeed.NORMAL)).is_equal(1.0)
	assert_float(FlightQueue.speed_for(GameSettings.AnimationSpeed.FAST)).is_greater(1.0)


func test_an_unknown_mode_is_normal() -> void:
	assert_float(FlightQueue.speed_for(99)).is_equal(1.0)
	assert_float(FlightQueue.speed_for(-5)).is_equal(1.0)


func test_the_showcase_hold_per_mode() -> void:
	assert_float(FlightQueue.showcase_hold_for(GameSettings.AnimationSpeed.NORMAL)).is_equal(0.7)
	assert_float(FlightQueue.showcase_hold_for(GameSettings.AnimationSpeed.FAST)).is_equal(0.3)
	assert_float(FlightQueue.showcase_hold_for(GameSettings.AnimationSpeed.OFF)).is_equal(0.0)


func test_the_queue_follows_the_setting_live() -> void:
	FlightQueue.forced_mode = -1
	var q := _queue()
	GameSettings.animation_speed = GameSettings.AnimationSpeed.NORMAL
	assert_float(q.speed).is_equal(1.0)
	GameSettings.animation_speed = GameSettings.AnimationSpeed.OFF
	assert_float(q.speed).is_equal(0.0)
	GameSettings.animation_speed = GameSettings.AnimationSpeed.FAST
	assert_float(q.speed).is_greater(1.0)


func test_a_forced_mode_beats_the_setting() -> void:
	GameSettings.animation_speed = GameSettings.AnimationSpeed.NORMAL
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	assert_float(_queue().speed).is_equal(0.0)


func test_an_instance_override_beats_both() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	var q := _queue()
	q.speed_override = 4.0
	assert_float(q.speed).is_equal(4.0)


func test_off_queues_nothing_and_never_holds_input() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	var q := _queue()
	q.enqueue(_draw())
	assert_bool(q.is_busy()).is_false()


func test_each_card_waits_for_the_cards_before_it_by_their_own_step() -> void:
	# Three direct cards stagger, then a Showcase in the same group waits
	# only for them, not three Showcases' time (hunterdurbin/godzilla-sim#373
	# review); a card after a Showcase waits for that Showcase.
	var script := GDScript.new()
	script.source_code = BOARD_SOURCE
	script.reload()
	var board: Control = auto_free(Control.new())
	board.set_script(script)
	var q := DelayRecordingQueue.new()
	q.claim_hand = func(_seat: int, _ids: Array) -> Array: return [] # no GameSession needed
	board.add_child(q)
	add_child(board)
	q.speed_override = 2.0
	var zone := LogPlace.location(0, LogPlace.AREA_ZONE, 2)
	var discard := LogPlace.location(0, LogPlace.AREA_DISCARD)
	q.enqueue(CardFlight.make(["A", "B", "C"], zone, discard, CardFlight.CAUSE_DESTROY, 1))
	q.enqueue(CardFlight.make(["S"], LogPlace.location(0, LogPlace.AREA_HAND), zone,
			CardFlight.CAUSE_PLAY_BATTLE, 1))
	q.enqueue(CardFlight.make(["E"], LogPlace.location(0, LogPlace.AREA_HAND), discard,
			CardFlight.CAUSE_EFFECT_DISCARD, 1))
	await get_tree().process_frame
	await get_tree().process_frame

	var stagger := FlightQueue.STAGGER / 2.0
	var showcase := 2.0 * FlightQueue.FLIGHT_TIME / 2.0 + FlightQueue.showcase_hold_for(GameSettings.AnimationSpeed.NORMAL) / 2.0
	assert_int(q.delays.size()).is_equal(5)
	if q.delays.size() == 5:
		var expected: Array[float] = [0.0, stagger, 2.0 * stagger, 3.0 * stagger, 3.0 * stagger + showcase]
		for i in range(5):
			assert_float(q.delays[i]).is_equal_approx(expected[i], 0.0001)
	q.clear()
