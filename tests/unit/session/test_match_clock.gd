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
	other.read_wire(data, 5000, 5000)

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
	_clock.read_wire({"stats_elapsed_ms": [1.0, 2.0]}, 5000, 5000)

	assert_array(_clock.elapsed_ms).contains_exactly([1, 2])
	assert_int(_clock.game_start_ms).is_equal(1000)


func test_reset_clears_everything() -> void:
	_clock.turn_started(0, 1000)
	_clock.turn_started(1, 4000)
	_clock.reset()

	assert_array(_clock.elapsed_ms).contains_exactly([0, 0])
	assert_int(_clock.game_start_ms).is_equal(0)
	assert_int(_clock.turn_start_ms).is_equal(0)


## A client reads the host's clock onto its own tick base
## (hunterdurbin/godzilla-sim-issue-tracker#50): the host's process has been up
## ~1,000 s, the client's 5 s.
func test_read_wire_moves_host_times_onto_the_local_clock() -> void:
	_clock.turn_started(0, 1_000_000)
	_clock.turn_started(1, 1_004_000)
	var data := {}
	_clock.write_wire(data) # sent at host 1,010,000: p1's turn has run 6,000 ms

	var client := MatchClock.new()
	client.read_wire(data, 5_000, 1_010_000)
	client.close_turn(1, 8_000) # 3,000 ms later on the client

	assert_array(client.elapsed_ms).contains_exactly([4_000, 9_000])
	assert_int(client.total_ms(8_000)).is_equal(13_000)


## An older host's packet carries no sender time: its times are read as they are.
func test_read_wire_without_sender_time_copies_times() -> void:
	var client := MatchClock.new()
	client.read_wire({"stats_elapsed_ms": [0, 0], "stats_game_start_ms": 1000, "stats_turn_start_ms": 4000},
			5_000, MatchClock.NO_SENDER_TIME)

	assert_int(client.game_start_ms).is_equal(1000)
	assert_int(client.turn_start_ms).is_equal(4000)


## 0 means "not started" / "none running" and survives the offset.
func test_read_wire_keeps_zero_times_zero() -> void:
	var data := {}
	_clock.write_wire(data) # nothing started

	var client := MatchClock.new()
	client.read_wire(data, 5_000, 1_010_000)

	assert_int(client.game_start_ms).is_equal(0)
	assert_int(client.turn_start_ms).is_equal(0)
	assert_int(client.total_ms(8_000)).is_equal(0)


## A started time the offset lands on 0 must not read as "not started".
func test_read_wire_keeps_a_started_time_started_when_shifted_onto_zero() -> void:
	_clock.turn_started(0, 1_000_000)
	var data := {}
	_clock.write_wire(data)

	var client := MatchClock.new()
	client.read_wire(data, 5_000, 1_005_000) # 1,000,000 + (5,000 - 1,005,000) = 0

	assert_int(client.game_start_ms).is_not_equal(0)
	assert_int(client.total_ms(6_000)).is_equal(6_001)
