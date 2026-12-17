extends GdUnitTestSuite

## The choose-opponent prompt's pure parts (hunterdurbin/godzilla-sim-issue-tracker#232):
## which candidate's board a point lands on, and where the controller cursor
## lands when the prompt opens.

const RECTS := {
	1: Rect2(10, 0, 400, 200),
	2: Rect2(420, 0, 400, 200),
	3: Rect2(830, 0, 400, 200),
}


func _rects() -> Dictionary[int, Rect2]:
	var out: Dictionary[int, Rect2] = {}
	out.assign(RECTS)
	return out


func test_a_point_on_a_candidates_board_names_that_seat() -> void:
	var rects := _rects()
	assert_int(OpponentChoicePrompt.seat_at(Vector2(20, 10), rects)).is_equal(1)
	assert_int(OpponentChoicePrompt.seat_at(Vector2(500, 150), rects)).is_equal(2)
	assert_int(OpponentChoicePrompt.seat_at(Vector2(1229, 199), rects)).is_equal(3)


func test_a_point_off_every_candidate_names_no_seat() -> void:
	var rects := _rects()
	assert_int(OpponentChoicePrompt.seat_at(Vector2(415, 10), rects)).is_equal(-1) # the gap
	assert_int(OpponentChoicePrompt.seat_at(Vector2(500, 400), rects)).is_equal(-1) # your board
	assert_int(OpponentChoicePrompt.seat_at(Vector2(500, 100), {} as Dictionary[int, Rect2])).is_equal(-1)


func test_cursor_lands_on_the_first_lit_zone_of_a_target_pick() -> void:
	# TARGET_BOARD: the candidates' lit zones (seat -> zones), in seat order.
	var zones := {2: [4, 1], 3: [0]}
	assert_that(OpponentChoicePrompt.landing([2, 3] as Array[int], zones)).is_equal(Vector2i(2, 1))
	assert_that(OpponentChoicePrompt.landing([3, 2] as Array[int], zones)).is_equal(Vector2i(3, 0))


func test_cursor_lands_mid_board_on_the_first_candidate_without_lit_zones() -> void:
	# A player pick (SINGLE opponent, counter tie): no zones are lit; Zone 3,
	# the middle of the board's line by the screen's top edge.
	assert_that(OpponentChoicePrompt.landing([2, 3] as Array[int], {})).is_equal(Vector2i(2, 2))
	assert_that(OpponentChoicePrompt.landing([] as Array[int], {})).is_equal(Vector2i(-1, -1))
