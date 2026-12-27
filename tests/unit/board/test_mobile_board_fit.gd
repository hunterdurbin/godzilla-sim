extends GdUnitTestSuite

## MobileLayout.fit_boards: the two boards beside the corner buttons of a
## narrow mobile screen (hunterdurbin/godzilla-sim-issue-tracker#389). The
## real board at each shape: tests/ui/MobileBotColumnTest.

const MIDDLE := 640.0
## The x's the buttons of a 1280-wide screen leave: right of the top-left
## column and left of the "..." button; right of the board-view button and
## left of End Main. Then the same with a notch of 50 at both sides.
const ROOMS: Array[Vector2] = [Vector2(170, 1202), Vector2(75, 1138)]
const NOTCHED_ROOMS: Array[Vector2] = [Vector2(204, 1168), Vector2(109, 1092)]
## The boards' height on that screen at 16:10, 4:3, 6:5 and square.
const HEIGHT_16_10 := 678.0
const HEIGHT_4_3 := 838.0
const HEIGHT_6_5 := 945.0
const HEIGHT_SQUARE := 1158.0
const ASPECT := preload("res://scenes/board/player_board.gd").VISIBLE_ASPECT


func _fit(height: float, share: float, rooms: Array[Vector2] = ROOMS) -> MobileLayout.BoardFit:
	return MobileLayout.fit_boards(height, share, MIDDLE, rooms[0], rooms[1])


## The width your board is drawn at.
func _local(fit: MobileLayout.BoardFit, height: float) -> float:
	return fit.local_width if fit.local_width > 0.0 else fit.local_share * height * ASPECT


func _opponent(fit: MobileLayout.BoardFit, height: float) -> float:
	return fit.opponent_width if fit.opponent_width > 0.0 else (1.0 - fit.local_share) * height * ASPECT


func test_boards_that_clear_the_buttons_stay_as_they_are() -> void:
	for share: float in MobileLayout.LOCAL_SHARE.values():
		var fit := _fit(HEIGHT_16_10, share)
		assert_float(fit.local_share).is_equal_approx(share, 0.0001)
		assert_float(fit.middle).is_equal_approx(MIDDLE, 0.01)
		assert_float(fit.local_width + fit.opponent_width).is_equal(0.0)


func test_the_opponents_board_gives_its_spare_height_to_yours() -> void:
	var fit := _fit(HEIGHT_4_3, 0.38)
	assert_float(_opponent(fit, HEIGHT_4_3)).is_equal_approx(1024.0, 0.1)
	assert_float(_local(fit, HEIGHT_4_3) + 1024.0).is_equal_approx(HEIGHT_4_3 * ASPECT, 0.1)
	assert_float(fit.local_width).is_equal(0.0)
	assert_float(fit.middle).is_equal_approx(686.0, 0.1)


func test_your_board_shifts_left_for_the_action_buttons() -> void:
	var fit := _fit(HEIGHT_4_3, 0.62)
	assert_float(fit.local_share).is_between(0.609, 0.611)
	assert_float(fit.middle).is_between(606.0, 608.0)


## Both limits at once, on every shape and with a notch: a board between the
## corners, and your outer slots between the buttons beside them.
func test_both_boards_clear_the_buttons_on_every_shape() -> void:
	for height: float in [HEIGHT_16_10, HEIGHT_4_3, HEIGHT_6_5, HEIGHT_SQUARE]:
		for rooms: Array[Vector2] in [ROOMS, NOTCHED_ROOMS]:
			for share: float in MobileLayout.LOCAL_SHARE.values():
				var fit := _fit(height, share, rooms)
				var what := "height %s, share %s, rooms %s" % [height, share, rooms]
				var half := _opponent(fit, height) / 2.0
				var reach := _local(fit, height) * (0.5 - MobileLayout.SLOT_INSET)
				assert_float(fit.middle - half).override_failure_message(what).is_greater(rooms[0].x)
				assert_float(fit.middle + half).override_failure_message(what).is_less(rooms[0].y)
				assert_float(fit.middle - reach).override_failure_message(what).is_greater(rooms[1].x)
				assert_float(fit.middle + reach).override_failure_message(what).is_less(rooms[1].y)


## However little room there is, the view still says which board is larger.
func test_the_enlarged_board_stays_the_larger() -> void:
	for height: float in [HEIGHT_4_3, HEIGHT_6_5, HEIGHT_SQUARE]:
		var own := _fit(height, 0.62)
		assert_float(_local(own, height)).is_greater(_opponent(own, height) * 1.05)
		var theirs := _fit(height, 0.38)
		assert_float(_opponent(theirs, height)).is_greater(_local(theirs, height) * 1.05)
		var balanced := _fit(height, 0.5)
		assert_float(_local(balanced, height)).is_equal_approx(_opponent(balanced, height), 0.1)
