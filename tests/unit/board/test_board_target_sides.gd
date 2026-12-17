extends GdUnitTestSuite

## BoardTargets' playmat sides at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#232): your board is `bot`, each
## opponent board in the row is `top<k>`, k counting from the left (the next
## player) to the right (the previous player). Head-to-head keeps its
## geometric `bot` / `top` pair, which these pure helpers don't cover.


func test_your_seat_is_the_bottom_side() -> void:
	assert_str(BoardTargets.side_of_seat(0, [1, 2, 3] as Array[int])).is_equal("bot")
	assert_str(BoardTargets.side_of_seat(2, [3, 0, 1] as Array[int])).is_equal("bot")


func test_row_seats_name_their_place_in_the_row() -> void:
	var row: Array[int] = [3, 0, 1] # local seat 2 at four seats
	assert_str(BoardTargets.side_of_seat(3, row)).is_equal("top0")
	assert_str(BoardTargets.side_of_seat(0, row)).is_equal("top1")
	assert_str(BoardTargets.side_of_seat(1, row)).is_equal("top2")


func test_three_seats() -> void:
	var row: Array[int] = [1, 2]
	assert_str(BoardTargets.side_of_seat(1, row)).is_equal("top0")
	assert_str(BoardTargets.side_of_seat(2, row)).is_equal("top1")
	assert_str(BoardTargets.side_of_seat(0, row)).is_equal("bot")


func test_seat_of_side_inverts_side_of_seat() -> void:
	for row: Array[int] in [[1, 2] as Array[int], [1, 2, 3] as Array[int], [2, 3, 0] as Array[int]]:
		for seat in range(row.size() + 1):
			assert_int(BoardTargets.seat_of_side(BoardTargets.side_of_seat(seat, row), row)).is_equal(seat)


func test_unknown_sides_name_no_seat() -> void:
	var row: Array[int] = [1, 2, 3]
	assert_int(BoardTargets.seat_of_side("top", row)).is_equal(-1)
	assert_int(BoardTargets.seat_of_side("top3", row)).is_equal(-1)
	assert_int(BoardTargets.seat_of_side("topx", row)).is_equal(-1)
	assert_int(BoardTargets.seat_of_side("ap", row)).is_equal(-1)
	assert_str(BoardTargets.side_of_seat(4, row)).is_equal("")


func test_bottom_seat_is_the_one_missing_from_the_row() -> void:
	assert_int(BoardTargets.bottom_seat_of([1, 2, 3] as Array[int])).is_equal(0)
	assert_int(BoardTargets.bottom_seat_of([3, 0, 1] as Array[int])).is_equal(2)
	assert_int(BoardTargets.bottom_seat_of([2, 0] as Array[int])).is_equal(1)


func test_a_row_with_gaps_names_no_bottom_seat() -> void:
	# Seats are 0..n with no gaps; a row that breaks that names no seat
	# (and pushes an error) rather than a wrong one.
	assert_int(BoardTargets.bottom_seat_of([1, 3, 4] as Array[int])).is_equal(-1)
	assert_int(BoardTargets.bottom_seat_of([1, 1, 2] as Array[int])).is_equal(-1)
	assert_str(BoardTargets.side_of_seat(0, [1, 3, 4] as Array[int])).is_equal("")


func test_row_side_names_and_parses_back() -> void:
	for k in range(4):
		assert_int(BoardTargets.row_index_of(BoardTargets.row_side(k))).is_equal(k)
	assert_str(BoardTargets.element_id(BoardTargets.row_side(1), "z3")).is_equal("top1_z3")
	assert_int(BoardTargets.row_index_of("bot")).is_equal(-1)
	assert_int(BoardTargets.row_index_of("top")).is_equal(-1)
