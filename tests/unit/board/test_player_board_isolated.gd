extends GdUnitTestSuite

## An isolated player's playmat (AT-5.4.2; hunterdurbin/godzilla-sim-issue-tracker#211
## row 16, hunterdurbin/godzilla-sim-issue-tracker#233): greyed out with a
## "no abilities" banner while it sits out another player's counter phase,
## and back to normal after.


func _board() -> Control:
	var board: Control = auto_free(load("res://scenes/board/PlayerBoard.tscn").instantiate())
	add_child(board)
	return board


func test_a_board_starts_not_isolated_with_no_banner() -> void:
	var board := _board()
	assert_bool(board.is_isolated()).is_false()
	assert_object(board.get_node_or_null("IsolatedBanner")).is_null()
	assert_object(board.get_node("LayoutContainer").modulate).is_equal(Color.WHITE)


func test_isolation_greys_the_playmat_and_shows_the_banner() -> void:
	var board := _board()
	board.set_isolated(true)
	assert_bool(board.is_isolated()).is_true()
	var banner: Label = board.get_node("IsolatedBanner")
	assert_bool(banner.visible).is_true()
	assert_str(banner.text).is_equal("STR_PB_ISOLATED")
	for part in ["BoardBg", "GradientOverlay", "LayoutContainer"]:
		assert_object((board.get_node(part) as CanvasItem).modulate).is_equal(board.ISOLATED_TINT)
	# The banner is the board's own child, not under the tinted playmat.
	assert_object(banner.modulate).is_equal(Color.WHITE)


func test_isolation_ends_back_to_normal() -> void:
	var board := _board()
	board.set_isolated(true)
	board.set_isolated(false)
	assert_bool(board.is_isolated()).is_false()
	assert_bool((board.get_node("IsolatedBanner") as Label).visible).is_false()
	for part in ["BoardBg", "GradientOverlay", "LayoutContainer"]:
		assert_object((board.get_node(part) as CanvasItem).modulate).is_equal(Color.WHITE)


func test_the_banner_follows_compact_density() -> void:
	var board := _board()
	board.set_isolated(true)
	var banner: Label = board.get_node("IsolatedBanner")
	assert_int(banner.get_theme_font_size("font_size")).is_equal(board.ISOLATED_FONT)
	board.set_compact(true)
	assert_int(banner.get_theme_font_size("font_size")).is_equal(board.ISOLATED_COMPACT_FONT)
	board.set_compact(false)
	assert_int(banner.get_theme_font_size("font_size")).is_equal(board.ISOLATED_FONT)
