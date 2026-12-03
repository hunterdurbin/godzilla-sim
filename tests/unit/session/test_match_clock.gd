extends GdUnitTestSuite

## MatchClock: each player's think time, shared by the host boards and read
## back on clients from the state broadcast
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


func test_wire_round_trip() -> void:
	_clock.turn_started(0, 1000)
	_clock.turn_started(1, 4000)
	var data := {}
	_clock.write_wire(data)

	var other := MatchClock.new()
	other.read_wire(data)

	assert_array(other.elapsed_ms).contains_exactly([3000, 0])
	assert_int(other.game_start_ms).is_equal(1000)
	assert_int(other.turn_start_ms).is_equal(4000)


## The state broadcast already used these keys; older peers keep decoding.
func test_wire_keys_are_the_broadcast_stats_keys() -> void:
	_clock.turn_started(0, 1000)
	var data := {}
	_clock.write_wire(data)

	assert_dict(data).contains_keys(["stats_elapsed_ms", "stats_game_start_ms", "stats_turn_start_ms"])


func test_read_wire_restores_ints_and_ignores_missing_keys() -> void:
	_clock.turn_started(0, 1000)
	_clock.read_wire({"stats_elapsed_ms": [1.0, 2.0]})

	assert_array(_clock.elapsed_ms).contains_exactly([1, 2])
	assert_int(_clock.game_start_ms).is_equal(1000)


func test_reset_clears_everything() -> void:
	_clock.turn_started(0, 1000)
	_clock.turn_started(1, 4000)
	_clock.reset()

	assert_array(_clock.elapsed_ms).contains_exactly([0, 0])
	assert_int(_clock.game_start_ms).is_equal(0)
	assert_int(_clock.turn_start_ms).is_equal(0)
