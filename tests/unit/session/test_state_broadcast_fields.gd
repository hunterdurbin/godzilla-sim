extends GdUnitTestSuite

## The host's state broadcast takes the sub-phase from the engine and the
## first player and think-time clock from GameSession — no board fields
## (hunterdurbin/godzilla-sim-issue-tracker#44 rows 4, 5, 7).


var _session: GameSession
var _sync: MultiplayerSync


func before_test() -> void:
	_session = auto_free(GameSession.new())
	_session.turn_manager = TurnManager.new()
	MatchFactory.setup_from_save(_session.turn_manager, {})
	_sync = auto_free(MultiplayerSync.new())
	_sync._session = _session


func after_test() -> void:
	_session.turn_manager.teardown()


func test_sub_phase_comes_from_the_engine() -> void:
	_session.turn_manager.game_state.current_sub_phase = 2

	var data := _sync._serialize_game_state(0)

	assert_int(data["current_sub_phase"]).is_equal(2)


func test_first_player_comes_from_the_session() -> void:
	_session.first_player_id = 1

	var data := _sync._serialize_game_state(0)

	assert_int(data["first_player_id"]).is_equal(1)


func test_think_time_comes_from_the_session_clock() -> void:
	_session.match_clock.turn_started(0, 1000)
	_session.match_clock.turn_started(1, 4000)

	var data := _sync._serialize_game_state(0)

	assert_array(data["stats_elapsed_ms"]).contains_exactly([3000, 0])
	assert_int(data["stats_game_start_ms"]).is_equal(1000)
	assert_int(data["stats_turn_start_ms"]).is_equal(4000)
