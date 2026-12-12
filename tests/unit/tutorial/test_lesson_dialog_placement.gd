extends GdUnitTestSuite

## Where the step dialog sits (hunterdurbin/godzilla-sim-issue-tracker#190;
## hunterdurbin/godzilla-sim-issue-tracker#152 row 11 and its hunterdurbin/godzilla-sim-issue-tracker#157 amendment:
## the step's position is a preference, moved off the spotlights on desktop
## and mobile).

const VIEW := Rect2(0, 0, 1280, 720)
const DIALOG := Vector2(600, 160)
const MARGIN := 10.0


func _place(preferred: String, avoid: Array[Rect2]) -> Rect2:
	return LessonDialogPlacement.place(preferred, DIALOG, VIEW, avoid, MARGIN)


func test_the_preferred_position_is_kept_when_it_covers_no_spotlight() -> void:
	assert_object(_place("top", [])).is_equal(Rect2(340, 10, 600, 160))
	assert_object(_place("centre", [])).is_equal(Rect2(340, 280, 600, 160))
	assert_object(_place("bottom", [])).is_equal(Rect2(340, 550, 600, 160))


func test_a_dialog_over_a_spotlight_moves_to_a_free_position() -> void:
	# A spotlight across the top of the screen: "top" would cover it.
	var light: Array[Rect2] = [Rect2(300, 40, 200, 100)]
	var placed := _place("top", light)
	assert_bool(placed.intersects(light[0])).is_false()
	# The next free one in order: bottom before centre (the board's middle).
	assert_object(placed).is_equal(Rect2(340, 550, 600, 160))


func test_when_every_position_covers_a_spotlight_the_least_covered_wins() -> void:
	var light: Array[Rect2] = [
		Rect2(400, 0, 100, 720), # a full-height column: covers every position a little
		Rect2(340, 280, 600, 160), # all of the centre
		Rect2(340, 550, 600, 40), # part of the bottom
	]
	assert_object(_place("centre", light)).is_equal(Rect2(340, 10, 600, 160))


func test_an_empty_rect_is_no_spotlight() -> void:
	var light: Array[Rect2] = [Rect2()]
	assert_object(_place("centre", light)).is_equal(Rect2(340, 280, 600, 160))


func test_a_dialog_wider_than_the_screen_is_fitted_inside_its_margins() -> void:
	var placed := LessonDialogPlacement.place("top", Vector2(900, 160), Rect2(0, 0, 640, 360), [], MARGIN)
	assert_object(placed).is_equal(Rect2(10, 10, 620, 160))
