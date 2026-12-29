extends GdUnitTestSuite

## Board text scales with its board (hunterdurbin/godzilla-sim-issue-tracker#337,
## decisions Q171, Q186-b): a label's size is its base × the drawn playmat
## height over BoardTextScale.REFERENCE_HEIGHT, never under the 12 px
## floor, and a title too wide for its place switches to its short form
## (or hides, when it has none).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const REF := BoardTextScale.REFERENCE_HEIGHT


# --- BoardTextScale -------------------------------------------------------

func test_the_reference_height_draws_every_base_size() -> void:
	for base: int in [9, 12, 14, 16, 18, 28]:
		assert_int(BoardTextScale.px(base, REF)).is_equal(base)


func test_sizes_scale_with_the_height_rounded() -> void:
	assert_int(BoardTextScale.px(28, REF * 1.5)).is_equal(42)
	assert_int(BoardTextScale.px(14, REF * 1.5)).is_equal(21)
	# 28 × 0.6 = 16.8
	assert_int(BoardTextScale.px(28, REF * 0.6)).is_equal(17)
	# 18 × 0.75 = 13.5 rounds up
	assert_int(BoardTextScale.px(18, REF * 0.75)).is_equal(14)


func test_a_size_never_goes_under_the_floor() -> void:
	assert_int(BoardTextScale.FLOOR).is_equal(12)
	assert_int(BoardTextScale.px(14, REF * 0.44)).is_equal(12)
	assert_int(BoardTextScale.px(28, REF * 0.3)).is_equal(12)
	assert_int(BoardTextScale.px(12, 1.0)).is_equal(12)
	assert_int(BoardTextScale.px(12, 0.0)).is_equal(12)


func test_a_base_under_the_floor_keeps_it_at_the_reference_only() -> void:
	assert_int(BoardTextScale.px(9, REF)).is_equal(9)
	assert_int(BoardTextScale.px(9, REF * 2.0)).is_equal(18)
	assert_int(BoardTextScale.px(9, REF * 0.9)).is_equal(12)
	# A Head-to-head board: 640 wide at the 1280×720 base.
	var h2h: float = 640.0 / (load("res://scenes/board/player_board.gd") as Script).get_script_constant_map()["VISIBLE_ASPECT"]
	assert_int(BoardTextScale.px(9, h2h)).is_equal(9)
	assert_int(BoardTextScale.px(28, h2h)).is_equal(28)


func test_a_title_that_fits_shows_in_full() -> void:
	assert_int(BoardTextScale.title_choice(40.0, 10.0, 40.0)).is_equal(BoardTextScale.Title.FULL)


func test_a_title_too_wide_switches_to_its_short_form() -> void:
	assert_int(BoardTextScale.title_choice(40.0, 10.0, 25.0)).is_equal(BoardTextScale.Title.SHORT)


func test_a_title_whose_short_form_is_too_wide_too() -> void:
	# A number's name keeps its short form; a title the board can do
	# without hides.
	assert_int(BoardTextScale.title_choice(40.0, 30.0, 20.0, true)).is_equal(BoardTextScale.Title.SHORT)
	assert_int(BoardTextScale.title_choice(40.0, 30.0, 20.0)).is_equal(BoardTextScale.Title.NONE)


func test_a_title_with_no_short_form_hides_when_too_wide() -> void:
	assert_int(BoardTextScale.title_choice(40.0, -1.0, 20.0)).is_equal(BoardTextScale.Title.NONE)
	assert_int(BoardTextScale.title_choice(40.0, -1.0, 20.0, true)).is_equal(BoardTextScale.Title.NONE)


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


func test_a_mini_board_shortens_its_titles_and_floors_its_numbers() -> void:
	var board := _board()
	_draw_at(board, 130.0) # a shrunk opponent at a four-seat table
	for title: String in ["CPTitle", "ThreatTitle", "RageTitle"]:
		assert_bool(_label(board, title).visible).override_failure_message(title).is_true()
		assert_int(_font(_label(board, title))).override_failure_message(title).is_equal(12)
	assert_str(_label(board, "ThreatTitle").text).is_equal("STR_PB_THREAT_SHORT")
	assert_str(_label(board, "RageTitle").text).is_equal("STR_PB_RAGE_ZONE_SHORT")
	assert_int(_font(_label(board, "RageLabel"))).is_equal(12)
	assert_int(_font(_label(board, "RageThreatLabel"))).is_equal(12)
	assert_int(_font(_label(board, "ThreatLabel"))).is_equal(12)
	var zone_label: Label = board.zone_slots[0].get_node("Label")
	assert_int(_font(zone_label)).is_equal(12)


func test_the_reference_board_shows_its_titles_in_full() -> void:
	var board := _board()
	_draw_at(board, REF)
	assert_str(_label(board, "ThreatTitle").text).is_equal("STR_PB_THREAT")
	assert_str(_label(board, "CPTitle").text).is_equal("STR_PB_CP")
	assert_str(_label(board, "RageTitle").text).is_equal("STR_PB_RAGE_ZONE")
	var discard := _discard_label(board)
	assert_bool(discard.visible).is_true()
	assert_int(_font(discard)).is_equal(9)


func test_the_discard_placeholder_hides_when_it_does_not_fit_at_the_floor() -> void:
	var board := _board()
	_draw_at(board, 60.0)
	assert_bool(_discard_label(board).visible).is_false()
	_draw_at(board, REF)
	assert_bool(_discard_label(board).visible).is_true()


func _discard_label(board: Control) -> Label:
	for node: Node in board.find_child("DiscardInfo", true, false).get_children():
		if node is Label and (node as Label).text == "STR_PB_DISCARD":
			return node
	return null


func test_growing_back_shows_the_full_titles_again() -> void:
	var board := _board()
	_draw_at(board, 130.0)
	_draw_at(board, REF)
	for title: String in ["CPTitle", "ThreatTitle", "RageTitle"]:
		assert_bool(_label(board, title).visible).override_failure_message(title).is_true()
	assert_str(_label(board, "ThreatTitle").text).is_equal("STR_PB_THREAT")
	assert_int(_font(_label(board, "RageLabel"))).is_equal(28)


func test_the_isolated_banner_scales_with_the_board() -> void:
	var board := _board()
	_draw_at(board, REF)
	board.set_isolated(true)
	var banner: Label = board.get_node("IsolatedBanner")
	assert_int(_font(banner)).is_equal(board.ISOLATED_FONT)
	_draw_at(board, REF * 0.9)
	assert_int(_font(banner)).is_equal(14)
	_draw_at(board, REF * 0.3)
	assert_int(_font(banner)).is_equal(BoardTextScale.FLOOR)


## CardBadges' labels are the board's to scale, the shrink-to-fit total too.
func test_the_badges_on_its_cards_scale_with_the_board() -> void:
	var board := _board()
	_draw_at(board, REF)
	var state := States.make_state({"p0": {"zone_cards": {2: Cards.battle(1, 1000, "A")}, "monster_zone": 1}})
	board.sync_to_state(state.players[0])
	var card: Control = board.zone_slots[2].get_card()
	var marks := CardBadges.Marks.new()
	marks.stack = 2
	marks.total_bonus = 1000
	board._card_badges.show(card, marks)
	var stack: Label = card.get_node("StackBadge")
	var total: Label = card.get_node("TotalCPBadge")
	assert_int(_font(stack)).is_equal(14)
	var fitted := _font(total)
	_draw_at(board, REF * 1.5)
	assert_int(_font(stack)).is_equal(21)
	assert_int(int(total.get_meta(CardBadges.META_FIT_MAX))).is_equal(15)
	assert_int(_font(total)).is_greater(fitted)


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


func test_the_rage_title_never_hides() -> void:
	var board := _board()
	_draw_at(board, 40.0)
	var rage_title := _label(board, "RageTitle")
	assert_bool(rage_title.visible).is_true()
	assert_str(rage_title.text).is_equal("STR_PB_RAGE_ZONE_SHORT")


func test_a_locale_change_refits_the_titles() -> void:
	var board := _board()
	_draw_at(board, REF)
	var threat_title := _label(board, "ThreatTitle")
	threat_title.text = "stale"
	board.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	await await_idle_frame()
	assert_str(threat_title.text).is_equal("STR_PB_THREAT")


# --- The CP and Threat totals in full (hunterdurbin/godzilla-sim-issue-tracker#422) ---

## A board `width` wide drawn whole, `mirrored` as an opponent's.
func _sized_board(width: float, mirrored: bool, rage: int = 0) -> Control:
	var board: Control = auto_free(load("res://scenes/board/PlayerBoard.tscn").instantiate())
	board.is_mirrored = mirrored
	board.player_id = 1 if mirrored else 0
	add_child(board)
	board.set_anchors_preset(Control.PRESET_TOP_LEFT)
	board.size = Vector2(width, width / board.VISIBLE_ASPECT)
	var state := PlayerState.new(board.player_id)
	state.rage = rage
	board.sync_to_state(state, [120000, 120000] as Array[int])
	await await_idle_frame()
	await await_idle_frame()
	return board


func _reads_in_full(board: Control, label: Label) -> bool:
	return label.size.x >= BoardTextScale.text_width(label, _font(label)) \
			and label.global_position.x >= board.global_position.x \
			and label.get_global_rect().end.x <= board.get_global_rect().end.x


func test_a_six_digit_total_reads_in_full_at_the_floor_on_every_small_board() -> void:
	for mirrored: bool in [true, false]:
		for width: float in [164.0, 224.0, 282.0, 382.0, 456.0]:
			var board: Control = await _sized_board(width, mirrored)
			for label: Label in [board.cp_label, board.threat_label]:
				var where := "%s, %d wide, mirrored %s" % [label.name, width, mirrored]
				assert_bool(_reads_in_full(board, label)).override_failure_message(where).is_true()
				if mirrored: # no board of your own is that small
					assert_int(_font(label)).override_failure_message(where).is_equal(BoardTextScale.FLOOR)


func test_a_total_goes_under_the_floor_when_the_board_itself_is_too_narrow() -> void:
	var board: Control = await _sized_board(110.0, true)
	for label: Label in [board.cp_label, board.threat_label]:
		assert_int(_font(label)).override_failure_message(label.name).is_less(BoardTextScale.FLOOR)
		assert_bool(_reads_in_full(board, label)).override_failure_message(label.name).is_true()


func test_the_rows_of_a_board_they_fit_stay_where_the_scene_has_them() -> void:
	# Head-to-head boards: desktop, and the mobile layout's shrunk one. A
	# rage row past its box runs over its right edge, as in the scene.
	for width: float in [640.0, 493.0]:
		for mirrored: bool in [true, false]:
			var board: Control = await _sized_board(width, mirrored, 12)
			var lc: Control = board.get_node("LayoutContainer")
			for box_name: String in ["CPDisplay", "RageDisplay"]:
				var box := lc.get_node(box_name) as Control
				var at := Vector2(box.anchor_left, box.anchor_top) * lc.size
				assert_vector(box.position).override_failure_message("%s, %d wide, mirrored %s: %s, not %s"
						% [box_name, width, mirrored, box.position, at]).is_equal_approx(at, Vector2.ONE * 0.1)
				assert_int(box.get_theme_constant("separation")).is_equal(4)


func test_growing_back_puts_the_rows_back() -> void:
	var board: Control = await _sized_board(164.0, true)
	var rage: Control = board.get_node("LayoutContainer/RageDisplay")
	assert_int(rage.get_theme_constant("separation")).is_less(4)
	board.size = Vector2(640.0, 640.0 / board.VISIBLE_ASPECT)
	await await_idle_frame()
	assert_int(rage.get_theme_constant("separation")).is_equal(4)
	assert_float(rage.offset_bottom).is_equal(0.0)
	assert_float(board.cp_label.custom_minimum_size.x).is_equal(0.0)


## What marks the Rage Zone (the breakdown's band, the pad cursor) keeps to
## its slot, however far the text runs past it.
func test_the_rage_zones_place_is_its_slot_on_a_small_board() -> void:
	var small: Control = await _sized_board(164.0, true, 23)
	var slot: Control = small.get_node("LayoutContainer/RageBg")
	assert_object(small.rage_place()).is_same(slot)
	assert_float(small.rage_display.size.x).is_greater(slot.size.x)
	var big: Control = await _sized_board(640.0, true, 23)
	assert_object(big.rage_place()).is_same(big.rage_display)


func test_the_threat_row_leaves_the_pointer_to_a_strategy_card_only() -> void:
	var board: Control = await _sized_board(164.0, true)
	var row: Control = board.threat_label.get_parent()
	var slot: Slot = board.strategy_slots[0]
	var over: Rect2 = row.get_global_rect().intersection(slot.get_global_rect())
	assert_bool(over.has_area()).is_true()
	var at: Vector2 = row.get_global_transform().affine_inverse() * over.get_center()
	assert_bool(row._has_point(at)).is_true()
	slot.place_card(board._create_card(Cards.battle(1, 1000, "A")), false)
	assert_bool(row._has_point(at)).is_false()
	assert_bool(row._has_point(Vector2(2.0, row.size.y / 2.0))).is_true()


# --- The isolated banner inside the playmat (hunterdurbin/godzilla-sim-issue-tracker#439) ---

func _isolated_board(width: float) -> Control:
	var board: Control = await _sized_board(width, true)
	board.set_isolated(true)
	await await_idle_frame()
	return board


func _banner_inside(board: Control) -> bool:
	var banner: Label = board.get_node("IsolatedBanner")
	return board.playmat_global_rect().encloses(banner.get_global_rect())


func test_the_isolated_banner_takes_two_lines_where_one_does_not_fit() -> void:
	var board: Control = await _isolated_board(164.0)
	var banner: Label = board.get_node("IsolatedBanner")
	assert_int(banner.get_line_count()).is_equal(2)
	assert_float(banner.size.x).is_equal_approx(164.0 - 2.0 * board.ISOLATED_EDGE, 0.01)
	assert_bool(_banner_inside(board)).is_true()
	assert_int(banner.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)


func test_the_isolated_banners_box_narrows_before_its_text_wraps() -> void:
	var board: Control = await _isolated_board(224.0)
	var banner: Label = board.get_node("IsolatedBanner")
	assert_int(banner.get_line_count()).is_equal(1)
	assert_bool(_banner_inside(board)).is_true()


func test_the_isolated_banner_follows_its_board_as_it_grows_and_shrinks() -> void:
	var board: Control = await _isolated_board(640.0)
	var banner: Label = board.get_node("IsolatedBanner")
	var full := banner.get_rect()
	assert_int(banner.get_line_count()).is_equal(1)
	for width: float in [164.0, 640.0]:
		board.size = Vector2(width, width / board.VISIBLE_ASPECT)
		await await_idle_frame()
		assert_int(banner.get_line_count()).override_failure_message("%d wide" % width).is_equal(2 if width < 200.0 else 1)
		assert_bool(_banner_inside(board)).override_failure_message("%d wide" % width).is_true()
	assert_vector(banner.position).is_equal_approx(full.position, Vector2.ONE * 0.01)
	assert_vector(banner.size).is_equal_approx(full.size, Vector2.ONE * 0.01)


func test_the_isolated_banner_follows_the_language() -> void:
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	var board: Control = await _isolated_board(224.0)
	var banner: Label = board.get_node("IsolatedBanner")
	var lines: Array[int] = [banner.get_line_count()]
	var inside: Array[bool] = [_banner_inside(board)]
	for language: String in ["ja", "en"]:
		TranslationServer.set_locale(language)
		await await_idle_frame()
		await await_idle_frame()
		lines.append(banner.get_line_count())
		inside.append(_banner_inside(board))
	TranslationServer.set_locale(locale)
	assert_array(lines).is_equal([1, 2, 1])
	assert_array(inside).is_equal([true, true, true])


func test_the_isolated_banners_two_lines_read_as_its_one() -> void:
	for language: String in ["en", "ja"]:
		var strings: Translation = load("res://translations/strings.%s.translation" % language)
		var two: String = strings.get_message("STR_PB_ISOLATED_TWO_LINES")
		assert_int(two.count("\n")).override_failure_message(language).is_equal(1)
		assert_str(two.replace("\n", " " if language == "en" else "")).is_equal(String(strings.get_message("STR_PB_ISOLATED")))
