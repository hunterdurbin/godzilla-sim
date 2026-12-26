extends GdUnitTestSuite

## The replay viewer's All Together row (ReplayTableLayout;
## hunterdurbin/godzilla-sim-issue-tracker#346, spec Q254): AllTogetherLayout's
## pure statics over the viewer's own nodes, the row's whole width used (no
## system-button inset in a replay).

const W := 1400.0


func test_the_row_runs_from_the_watched_seat_next_player_left() -> void:
	var row: Control = auto_free(Control.new())
	var layout := ReplayTableLayout.new(row, 2, 4, {} as Dictionary[int, Control])
	assert_array(layout.order).is_equal([3, 0, 1])
	assert_array(ReplayTableLayout.new(row, 0, 3, {} as Dictionary[int, Control]).order).is_equal([1, 2])


func test_row_rects_use_the_whole_width() -> void:
	var order: Array[int] = [1, 2, 3]
	var rects := ReplayTableLayout.row_rects(order, -1, Vector2(W, 400.0))
	var last: Rect2 = rects[3]
	# Ends one GAP short of the row's right edge, not RIGHT_INSET short.
	assert_float(last.end.x).is_equal_approx(W - AllTogetherLayout.GAP, 0.01)
	assert_dict(rects).is_equal(AllTogetherLayout.row_rects(order, -1,
			Vector2(W, 400.0), AllTogetherLayout.GAP))


func test_the_turn_seat_grows_and_the_others_shrink() -> void:
	var order: Array[int] = [1, 2, 3]
	var rects := ReplayTableLayout.row_rects(order, 2, Vector2(W, 400.0))
	assert_float((rects[2] as Rect2).size.x).is_greater((rects[1] as Rect2).size.x)
	assert_float((rects[2] as Rect2).size.y).is_greater((rects[1] as Rect2).size.y)


func test_row_height_is_the_board_s_over_the_whole_width() -> void:
	var order: Array[int] = [1, 2]
	assert_float(ReplayTableLayout.row_height(order, W, 900.0)).is_equal(
			AllTogetherLayout.needed_row_height(order, W, 900.0, AllTogetherLayout.GAP))
	assert_float(ReplayTableLayout.row_height(order, W, 50.0)).is_less_equal(50.0)


func test_fit_and_set_turn_place_the_boards() -> void:
	var row: Control = auto_free(Control.new())
	var boards: Dictionary[int, Control] = {}
	for seat in [1, 2, 3]:
		boards[seat] = Control.new()
		row.add_child(boards[seat])
	var layout := ReplayTableLayout.new(row, 0, 4, boards)
	layout.fit(Vector2(W, 800.0))
	assert_float(row.custom_minimum_size.y).is_equal_approx(
			ReplayTableLayout.row_height(layout.order, W, 800.0 * ReplayTableLayout.ROW_SHARE)
			+ AllTogetherLayout.GAP, 0.01)
	row.size = Vector2(W, row.custom_minimum_size.y)
	layout.set_turn(3)
	var want := ReplayTableLayout.row_rects(layout.order, 3, row.size - Vector2(0.0, AllTogetherLayout.GAP))
	for seat: int in want:
		assert_vector(boards[seat].position).is_equal(want[seat].position)
		assert_vector(boards[seat].size).is_equal(want[seat].size)


func test_build_puts_the_watched_board_under_the_row_in_seat_order() -> void:
	var column: VBoxContainer = auto_free(VBoxContainer.new())
	var boards: Array[Control] = []
	for seat in range(4):
		var b := Control.new()
		b.set_meta("seat", seat)
		boards.append(b)
	var layout := ReplayTableLayout.build(column, boards, 1)
	assert_int(column.get_child_count()).is_equal(2)
	assert_object(column.get_child(0)).is_same(layout.row)
	assert_object(column.get_child(1)).is_same(boards[1])
	assert_array(layout.row.get_children().map(func(b: Node) -> int: return b.get_meta("seat"))).is_equal([2, 3, 0])


func test_the_board_s_default_right_inset_is_unchanged() -> void:
	var order: Array[int] = [1, 2]
	var rects := AllTogetherLayout.row_rects(order, -1, Vector2(W, 400.0))
	assert_float((rects[2] as Rect2).end.x).is_equal_approx(W - AllTogetherLayout.RIGHT_INSET, 0.01)
