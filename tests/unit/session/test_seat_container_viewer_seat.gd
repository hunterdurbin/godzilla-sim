extends GdUnitTestSuite

## The PlayerBoard a SeatContainer instantiates is drawn for the seat the
## bottom side shows (PlayerBoard.viewer_seat), and a side swap moves that
## viewer (maintainability-patterns.md § T3;
## hunterdurbin/godzilla-sim-issue-tracker#286).

var _saved_local_id: int = -1


func before_test() -> void:
	_saved_local_id = NetworkManager.local_player_id
	NetworkManager.local_player_id = 0


func after_test() -> void:
	NetworkManager.local_player_id = _saved_local_id


func _seat(role: SeatContainer.Role) -> SeatContainer:
	var seat: SeatContainer = auto_free(SeatContainer.new())
	seat.role = role
	add_child(seat)
	await get_tree().process_frame # the board is instantiated deferred
	return seat


func test_both_seats_boards_are_drawn_for_the_local_seat() -> void:
	var bottom := await _seat(SeatContainer.Role.LOCAL)
	var top := await _seat(SeatContainer.Role.OPPONENT)

	assert_int(bottom.player_board.player_id).is_equal(0)
	assert_int(bottom.player_board.viewer_seat).is_equal(0)
	assert_bool(bottom.player_board.is_viewers_board()).is_true()
	assert_int(top.player_board.player_id).is_equal(1)
	assert_int(top.player_board.viewer_seat).is_equal(0)
	assert_bool(top.player_board.is_viewers_board()).is_false()


func test_a_side_swap_moves_the_viewer_on_both_boards() -> void:
	var bottom := await _seat(SeatContainer.Role.LOCAL)
	var top := await _seat(SeatContainer.Role.OPPONENT)

	bottom.swap()
	top.swap()

	assert_int(bottom.player_board.viewer_seat).is_equal(1)
	assert_int(top.player_board.viewer_seat).is_equal(1)

	bottom.swap()
	top.swap()

	assert_int(bottom.player_board.viewer_seat).is_equal(0)
	assert_int(top.player_board.viewer_seat).is_equal(0)
