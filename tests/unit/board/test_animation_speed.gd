extends GdUnitTestSuite

## The Animation speed option (hunterdurbin/godzilla-sim-issue-tracker#242,
## track hunterdurbin/godzilla-sim-issue-tracker#239 rows 6 and 12): Off / Fast / Normal maps to the flight queue's speed
## and Showcase hold, is read live (a change applies to the next flight
## group), and a forced mode (tests, harness) wins over the user's setting.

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
