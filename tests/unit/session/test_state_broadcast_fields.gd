extends GdUnitTestSuite

## The host's state broadcast takes the sub-phase from the engine and the
## first player and think-time clock from GameSession — no board fields
## (hunterdurbin/godzilla-sim-issue-tracker#44 rows 4, 5, 7).


## A NetContext whose mode the test flips, like NetworkManager's mode
## changing under a live board (lobby-bot exit).
class FlipNet extends NetContext:
	var multi: bool = false

	func is_multiplayer() -> bool:
		return multi

	func is_host() -> bool:
		return true


var _session: GameSession
var _sync: MultiplayerSync


func before_test() -> void:
	_session = auto_free(GameSession.new())
	_session._turn_manager = TurnManager.new()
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



## An unchanged state serializes to an empty delta, so the broadcast skips
## the peer: nothing per-send (like the stats clock's sender time, which rides
## on the envelope, #50) may live in the state.
func test_unchanged_state_gives_an_empty_delta() -> void:
	_session.match_clock.turn_started(0, 1000)

	var first := _sync._serialize_game_state(0)
	var second := _sync._serialize_game_state(0)

	assert_dict(StateCodec.compute_delta(first, second)).is_empty()


func test_rematch_reset_clears_the_match_facts() -> void:
	_session.first_player_id = 1
	_session.match_clock.turn_started(0, 1000)

	_session.reset_match_facts()

	assert_int(_session.first_player_id).is_equal(0)
	assert_int(_session.match_clock.game_start_ms).is_equal(0)


## A lobby-bot board stays a solo match after NetworkManager switches back
## to online mode: it never broadcasts to the peer that just joined.
func test_match_type_is_fixed_when_sync_is_ready() -> void:
	var sync: MultiplayerSync = auto_free(MultiplayerSync.new())
	var net := FlipNet.new()
	sync.net = net
	sync._ready()

	net.multi = true

	assert_bool(sync.is_multiplayer_match).is_false()
	sync.broadcast_state() # would reach the (absent) session if not gated
