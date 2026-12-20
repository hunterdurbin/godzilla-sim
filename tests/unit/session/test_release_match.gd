extends GdUnitTestSuite

## GameSession.release_match tears the match's TurnManager down before it
## drops it: the engine graph is cyclic, so an owner that only nulls the field
## leaks it (CLAUDE.md: "Every TurnManager owner must call `teardown()`").
## GameBoard's local / listen-server rematch drops the old match this way
## before it starts the next (hunterdurbin/godzilla-sim-issue-tracker#281).


## The one board field the session layer reads.
class StubBoard extends Node:
	var local_player_id: int = 0


var _board: StubBoard
var _session: GameSession


func before_test() -> void:
	_board = StubBoard.new()
	_board.name = "GameBoard"
	_session = GameSession.new()
	_session.name = "GameSession"
	var sync := MultiplayerSync.new()
	sync.name = "MultiplayerSync"
	_session.add_child(sync)
	_board.add_child(_session)
	add_child(_board)


func after_test() -> void:
	_board.free()


func _start() -> TurnManager:
	return _session.start_host_session(CardData, 0, {"turn_number": 3}, SessionConfig.new())


func test_release_match_tears_the_turn_manager_down_and_drops_it() -> void:
	var old_tm := _start()

	_session.release_match()

	assert_bool(old_tm.is_game_over).is_true()
	assert_object(old_tm.action_handler).is_null()
	assert_object(_session.turn_manager).is_null()


func test_release_match_without_a_match_is_a_no_op() -> void:
	_session.release_match()

	assert_object(_session.turn_manager).is_null()


func test_a_released_match_restarts_on_a_fresh_turn_manager() -> void:
	var old_tm := _start()
	_session.release_match()

	var new_tm := _start()

	assert_object(new_tm).is_not_same(old_tm)
	assert_object(_session.turn_manager).is_same(new_tm)
	assert_object(new_tm.action_handler).is_not_null()


func test_starting_over_a_live_match_tears_the_old_one_down() -> void:
	var old_tm := _start()

	_start()

	assert_object(old_tm.action_handler).is_null()
