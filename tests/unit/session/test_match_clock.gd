extends GdUnitTestSuite

## MatchClock: each player's think time, kept by the host for the stats report
## (hunterdurbin/godzilla-sim-issue-tracker#44 row 5).


var _clock: MatchClock


func before_test() -> void:
	_clock = MatchClock.new()


func test_first_turn_starts_the_game_without_charging_anyone() -> void:
	_clock.turn_started(0, 1000)

	assert_int(_clock.game_start_ms).is_equal(1000)
	assert_array(_clock.elapsed_ms).contains_exactly([0, 0])


func test_next_turn_charges_the_previous_player() -> void:
	_clock.turn_started(0, 1000)
	_clock.turn_started(1, 4000)
	_clock.turn_started(0, 9000)

	assert_array(_clock.elapsed_ms).contains_exactly([3000, 5000])


func test_close_turn_charges_the_running_turn_once() -> void:
	_clock.turn_started(0, 1000)
	_clock.turn_started(1, 4000)

	_clock.close_turn(1, 6500)
	_clock.close_turn(1, 9000)

	assert_array(_clock.elapsed_ms).contains_exactly([3000, 2500])


func test_total_is_zero_before_the_game_starts() -> void:
	assert_int(_clock.total_ms(5000)).is_equal(0)
	_clock.turn_started(0, 1000)
	assert_int(_clock.total_ms(5000)).is_equal(4000)


func test_reset_clears_everything() -> void:
	_clock.turn_started(0, 1000)
	_clock.turn_started(1, 4000)
	_clock.reset()

	assert_array(_clock.elapsed_ms).contains_exactly([0, 0])
	assert_int(_clock.game_start_ms).is_equal(0)
	assert_int(_clock.turn_start_ms).is_equal(0)
