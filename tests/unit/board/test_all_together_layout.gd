extends GdUnitTestSuite

## The All Together board's opponent row (hunterdurbin/godzilla-sim-issue-tracker#231,
## hunterdurbin/godzilla-sim-issue-tracker#211 row 27): seat order, the turn player's board growing in place, the
## others shrinking, and equal boards on your own turn, at 3 and 4 seats.

const ROW := Vector2(1280.0, 300.0)
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")


func _usable_width() -> float:
	return ROW.x - AllTogetherLayout.GAP - AllTogetherLayout.RIGHT_INSET


func test_opponent_order_runs_next_player_to_previous_player() -> void:
	assert_array(AllTogetherLayout.opponent_order(0, 4)).is_equal([1, 2, 3])
	assert_array(AllTogetherLayout.opponent_order(0, 3)).is_equal([1, 2])
	assert_array(AllTogetherLayout.opponent_order(2, 4)).is_equal([3, 0, 1])


func test_your_turn_opponents_share_the_row_equally_at_four_seats() -> void:
	var rects := AllTogetherLayout.row_rects([1, 2, 3] as Array[int], 0, ROW)
	assert_int(rects.size()).is_equal(3)
	var w := (_usable_width() - 2 * AllTogetherLayout.GAP) / 3.0
	for seat in [1, 2, 3]:
		assert_float(rects[seat].size.x).is_equal_approx(w, 0.01)
		assert_float(rects[seat].position.y).is_equal(0.0)
		# Width-limited: no taller than the board draws at that width.
		assert_float(rects[seat].size.y).is_equal_approx(
				minf(ROW.y, w / PlayerBoardScript.VISIBLE_ASPECT), 0.01)
	# Seat order left to right, no overlap, clear of the system buttons.
	assert_bool(rects[1].end.x <= rects[2].position.x).is_true()
	assert_bool(rects[2].end.x <= rects[3].position.x).is_true()
	assert_bool(rects[3].end.x <= ROW.x - AllTogetherLayout.RIGHT_INSET + 0.01).is_true()


func test_opponents_turn_grows_that_board_to_half_the_row_at_four_seats() -> void:
	var rects := AllTogetherLayout.row_rects([1, 2, 3] as Array[int], 2, ROW)
	assert_float(rects[2].size.x).is_equal_approx(_usable_width() * 0.5, 0.01)
	for seat in [1, 3]:
		assert_float(rects[seat].size.x).is_less(rects[2].size.x)
		assert_float(rects[seat].size.y).is_less_equal(ROW.y * AllTogetherLayout.SHRUNK_HEIGHT + 0.01)
		assert_float(rects[seat].size.y).is_less(rects[2].size.y)
	assert_bool(rects[1].end.x <= rects[2].position.x).is_true()
	assert_bool(rects[2].end.x <= rects[3].position.x).is_true()


func test_opponents_turn_grows_that_board_to_sixty_percent_at_three_seats() -> void:
	var rects := AllTogetherLayout.row_rects([1, 2] as Array[int], 1, ROW)
	assert_float(rects[1].size.x).is_equal_approx(_usable_width() * 0.6, 0.01)
	assert_float(rects[1].size.y).is_equal_approx(
			minf(ROW.y, rects[1].size.x / PlayerBoardScript.VISIBLE_ASPECT), 0.01)
	assert_float(rects[2].size.x).is_equal_approx(_usable_width() * 0.4 - AllTogetherLayout.GAP, 0.01)
	assert_float(rects[2].size.y).is_less(rects[1].size.y)


func test_the_row_fills_its_width_on_every_turn() -> void:
	for turn in [0, 1, 2, 3]:
		var rects := AllTogetherLayout.row_rects([1, 2, 3] as Array[int], turn, ROW)
		assert_float(rects[3].end.x).is_equal_approx(ROW.x - AllTogetherLayout.RIGHT_INSET, 0.01)
		assert_float(rects[1].position.x).is_equal_approx(AllTogetherLayout.GAP, 0.01)
