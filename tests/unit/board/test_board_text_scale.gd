extends GdUnitTestSuite

## Board text scales with its board (hunterdurbin/godzilla-sim-issue-tracker#337,
## decisions Q171/Q172): a label's size is its base × the drawn playmat
## height over BoardTextScale.REFERENCE_HEIGHT, never under the floor, and
## a secondary title that would go under it hides.

const REF := BoardTextScale.REFERENCE_HEIGHT


# --- BoardTextScale -------------------------------------------------------

func test_the_reference_height_draws_every_base_size() -> void:
	for base: int in [9, 12, 14, 16, 18, 28]:
		assert_int(BoardTextScale.px(base, REF)).is_equal(base)


func test_sizes_scale_with_the_height_rounded() -> void:
	assert_int(BoardTextScale.px(28, REF * 1.5)).is_equal(42)
	assert_int(BoardTextScale.px(14, REF * 1.5)).is_equal(21)
	# 28 × 0.44 = 12.3
	assert_int(BoardTextScale.px(28, REF * 0.44)).is_equal(12)
	# 18 × 0.75 = 13.5 rounds up
	assert_int(BoardTextScale.px(18, REF * 0.75)).is_equal(14)


func test_a_size_never_goes_under_the_floor() -> void:
	assert_int(BoardTextScale.px(14, REF * 0.44)).is_equal(BoardTextScale.FLOOR)
	assert_int(BoardTextScale.px(12, 1.0)).is_equal(BoardTextScale.FLOOR)
	assert_int(BoardTextScale.px(12, 0.0)).is_equal(BoardTextScale.FLOOR)


func test_a_secondary_title_shows_only_at_the_floor_or_above() -> void:
	assert_bool(BoardTextScale.secondary_shown(12, REF)).is_true()
	# 12 × 0.71 = 8.5 rounds to 9: still shown.
	assert_bool(BoardTextScale.secondary_shown(12, REF * 0.71)).is_true()
	# 12 × 0.7 = 8.4: hidden.
	assert_bool(BoardTextScale.secondary_shown(12, REF * 0.7)).is_false()
	assert_bool(BoardTextScale.secondary_shown(12, REF * 0.44)).is_false()


func test_ratio_is_the_height_over_the_reference() -> void:
	assert_float(BoardTextScale.ratio(REF)).is_equal_approx(1.0, 0.0001)
	assert_float(BoardTextScale.ratio(REF / 2.0)).is_equal_approx(0.5, 0.0001)
	assert_float(BoardTextScale.ratio(-5.0)).is_equal(0.0)


# --- PlayerBoard ----------------------------------------------------------

func _board() -> Control:
	var board: Control = auto_free(load("res://scenes/board/PlayerBoard.tscn").instantiate())
	add_child(board)
	return board


## Sizes the board so its playmat draws `drawn_height` tall (height-bound:
## wide enough that the aspect fit keeps the full height).
func _draw_at(board: Control, drawn_height: float) -> void:
	board.size = Vector2(drawn_height * 4.0, drawn_height)


func _label(board: Control, node_name: String) -> Label:
	return board.find_child(node_name, true, false) as Label


func _font(label: Label) -> int:
	return label.get_theme_font_size("font_size")


func test_the_reference_board_keeps_the_scene_sizes() -> void:
	var board := _board()
	_draw_at(board, REF)
	assert_float(board.text_scale()).is_equal_approx(1.0, 0.001)
	assert_int(_font(_label(board, "RageLabel"))).is_equal(28)
	assert_int(_font(_label(board, "RageThreatLabel"))).is_equal(18)
	assert_int(_font(_label(board, "CPTitle"))).is_equal(12)
	assert_bool(_label(board, "CPTitle").visible).is_true()
	assert_int(_font(_label(board, "CPLabel"))).is_less_equal(14)
	var zone_label: Label = board.zone_slots[0].get_node("Label")
	assert_int(_font(zone_label)).is_equal(16)


func test_a_big_board_grows_its_text() -> void:
	var board := _board()
	_draw_at(board, REF * 1.5)
	assert_int(_font(_label(board, "RageLabel"))).is_equal(42)
	assert_int(_font(_label(board, "ThreatTitle"))).is_equal(18)
	var zone_label: Label = board.zone_slots[0].get_node("Label")
	assert_int(_font(zone_label)).is_equal(24)


func test_a_mini_board_hides_its_titles_and_floors_its_numbers() -> void:
	var board := _board()
	_draw_at(board, 130.0) # a shrunk opponent at a four-seat table
	for title: String in ["CPTitle", "ThreatTitle", "RageTitle"]:
		assert_bool(_label(board, title).visible).override_failure_message(title).is_false()
	assert_int(_font(_label(board, "RageLabel"))).is_equal(roundi(28 * 130.0 / REF))
	assert_int(_font(_label(board, "RageThreatLabel"))).is_equal(BoardTextScale.FLOOR)
	var zone_label: Label = board.zone_slots[0].get_node("Label")
	assert_int(_font(zone_label)).is_equal(BoardTextScale.FLOOR)


func test_growing_back_shows_the_titles_again() -> void:
	var board := _board()
	_draw_at(board, 130.0)
	_draw_at(board, REF)
	for title: String in ["CPTitle", "ThreatTitle", "RageTitle"]:
		assert_bool(_label(board, title).visible).override_failure_message(title).is_true()
	assert_int(_font(_label(board, "RageLabel"))).is_equal(28)


func test_the_isolated_banner_scales_with_the_board() -> void:
	var board := _board()
	_draw_at(board, REF)
	board.set_isolated(true)
	var banner: Label = board.get_node("IsolatedBanner")
	assert_int(_font(banner)).is_equal(board.ISOLATED_FONT)
	_draw_at(board, REF * 0.8)
	assert_int(_font(banner)).is_equal(12)
	_draw_at(board, REF * 0.3)
	assert_int(_font(banner)).is_equal(BoardTextScale.FLOOR)


func test_a_resize_that_changes_no_size_leaves_the_labels_alone() -> void:
	var board := _board()
	_draw_at(board, REF)
	var rage := _label(board, "RageLabel")
	# A stray size set outside the scaler survives a resize too small to
	# change any computed size: the labels are not touched again.
	rage.add_theme_font_size_override("font_size", 5)
	_draw_at(board, REF + 0.4)
	assert_int(_font(rage)).is_equal(5)
	_draw_at(board, REF * 2.0)
	assert_int(_font(rage)).is_equal(56)
