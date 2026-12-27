extends GdUnitTestSuite

## MobileLayout.fit_boards: the two boards beside the corner buttons of a
## narrow mobile screen (hunterdurbin/godzilla-sim-issue-tracker#389). The
## real board at each shape: tests/ui/MobileBotColumnTest.

const MIDDLE := 640.0
## The x's the buttons of a 1280-wide screen leave: right of the top-left
## column and left of the "..." button; right of the board-view button and
## left of End Main.
const OPPONENT_ROOM := Vector2(170, 1202)
const SLOT_ROOM := Vector2(75, 1138)
const HEIGHT_16_10 := 678.0
const HEIGHT_4_3 := 838.0
const ASPECT := preload("res://scenes/board/player_board.gd").VISIBLE_ASPECT


func _fit(height: float, share: float) -> Vector2:
	return MobileLayout.fit_boards(height, share, MIDDLE, OPPONENT_ROOM, SLOT_ROOM)


func test_boards_that_clear_the_buttons_stay_as_they_are() -> void:
	for share: float in MobileLayout.LOCAL_SHARE.values():
		assert_vector(_fit(HEIGHT_16_10, share)).is_equal_approx(Vector2(share, MIDDLE), Vector2(0.0001, 0.01))


func test_the_opponents_board_fills_the_room_between_the_corners() -> void:
	var fit := _fit(HEIGHT_4_3, 0.38)
	assert_float((1.0 - fit.x) * HEIGHT_4_3 * ASPECT).is_equal_approx(1024.0, 0.1)
	assert_float(fit.y).is_equal_approx(686.0, 0.1)


func test_your_board_shifts_left_for_the_action_buttons() -> void:
	var fit := _fit(HEIGHT_4_3, 0.62)
	var reach := fit.x * HEIGHT_4_3 * ASPECT * (0.5 - MobileLayout.SLOT_INSET)
	assert_float(fit.x).is_between(0.61, 0.62)
	assert_float(fit.y + reach).is_less(SLOT_ROOM.y)
	assert_float(fit.y - reach).is_greater_equal(78.9)


func test_your_board_gives_up_no_more_than_the_spare() -> void:
	var fit := MobileLayout.fit_boards(HEIGHT_4_3, 0.62, MIDDLE, OPPONENT_ROOM, Vector2(109, 1092))
	assert_float(fit.x).is_equal_approx(0.61, 0.0001)
	assert_float(fit.y).is_equal_approx(MIDDLE, 0.01)


func test_a_square_screen_still_clears_the_corners() -> void:
	for share: float in MobileLayout.LOCAL_SHARE.values():
		var fit := _fit(1150.0, share)
		var half := (1.0 - fit.x) * 1150.0 * ASPECT / 2.0
		assert_float(fit.y - half).is_greater_equal(173.9)
		assert_float(fit.y + half).is_less_equal(1198.1)
