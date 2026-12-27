extends GdUnitTestSuite

## BoardNavGraph — the unified controller-navigation graph builder: static
## table closure, dynamic hand/opp-hand/tracker/choice/stack/hint rows, the
## "hand"/"opp_hand"/"tracker" sentinel expansion (nearest-by-X fan entry,
## full tracker column), and the zone-jail edge override (wrap-around z1-z8
## rows during zone prompts).

const DIRS := ["up", "right", "down", "left"]


func _rects(hand_count: int, opp_hand_count: int = 0) -> Callable:
	# Fake geometry: board elements sit on a coarse grid, hand cards fan
	# left-to-right at the bottom (80px apart, matching nothing in
	# particular — only relative X order matters). The top row runs
	# discard | z5 | z4 | z3 | z2 | z1 | monster_deck left to right, with the
	# opponent fan above it on the same 80px pitch as the hand.
	var element_x := {
		"bot_monster_deck": 100.0, "bot_z1": 250.0, "bot_z2": 400.0,
		"bot_z3": 550.0, "bot_z4": 700.0, "bot_z5": 850.0,
		"bot_discard": 1000.0, "ap_hand_toggle": 1100.0,
		"ap_sort_hand": 1180.0, "ap_cancel": 900.0,
		"top_discard": 100.0, "top_z5": 250.0, "top_z4": 400.0,
		"top_z3": 550.0, "top_z2": 700.0, "top_z1": 850.0,
		"top_monster_deck": 1000.0, "ap_opp_hand_toggle": 1100.0,
		# Mobile chrome: opp sort pill top-left, menu/FAB on the right edge.
		"ap_opp_sort_hand": 120.0, "sys_menu": 1150.0, "ap_fab_main": 1180.0,
	}
	return func(id: String) -> Rect2:
		if id.begins_with("opp_hand_"):
			var oi := id.substr(9).to_int()
			if oi >= opp_hand_count:
				return Rect2()
			return Rect2(Vector2(300.0 + oi * 80.0, 50.0), Vector2(70.0, 100.0))
		if id.begins_with("hand_"):
			var i := id.substr(5).to_int()
			if i >= hand_count:
				return Rect2()
			return Rect2(Vector2(300.0 + i * 80.0, 600.0), Vector2(70.0, 100.0))
		if element_x.has(id):
			return Rect2(Vector2(element_x[id], 400.0), Vector2(120.0, 120.0))
		return Rect2(Vector2(500.0, 300.0), Vector2(100.0, 100.0))


func _build(hand_count: int, mobile: bool = false, tracker_count: int = 0, choice_count: int = 0, stack_count: int = 0, zone_jail_side: String = "", hint_count: int = 0, opp_hand_count: int = 0, hand_at_top: bool = false) -> Dictionary:
	return BoardNavGraph.build({
		"mobile": mobile,
		"hand_count": hand_count,
		"opp_hand_count": opp_hand_count,
		"hand_at_top": hand_at_top,
		"tracker_count": tracker_count,
		"choice_count": choice_count,
		"stack_count": stack_count,
		"zone_jail_side": zone_jail_side,
		"hint_count": hint_count,
		"rect_of": _rects(hand_count, opp_hand_count),
	})


func test_desktop_build_is_closed() -> void:
	# Every id referenced by any direction must be a mapped element itself —
	# typos in the hand-edited tables become test failures, not dead ends.
	var map := _build(5, false, 3, 2, 2, "", 2, 4)
	for id: String in map:
		for dir: String in DIRS:
			for target: String in map[id].get(dir, []):
				assert_bool(map.has(target)) \
					.override_failure_message("%s.%s -> unmapped '%s'" % [id, dir, target]) \
					.is_true()


func test_sentinels_are_fully_expanded() -> void:
	for mobile in [false, true]:
		var map := _build(3, mobile, 2, 2, 0, "", 0, 2)
		for id: String in map:
			for dir: String in DIRS:
				var targets: Array = map[id].get(dir, [])
				assert_bool(BoardNavGraph.HAND_SENTINEL in targets \
						or BoardNavGraph.OPP_HAND_SENTINEL in targets \
						or BoardNavGraph.TRACKER_SENTINEL in targets) \
					.override_failure_message("unexpanded sentinel in %s.%s" % [id, dir]) \
					.is_false()


func test_hand_row_chains_left_to_right() -> void:
	var map := _build(3)
	assert_that(map["hand_0"]["left"]).is_equal([])
	assert_that(map["hand_0"]["right"]).is_equal(["hand_1"])
	assert_that(map["hand_1"]["left"]).is_equal(["hand_0"])
	assert_that(map["hand_2"]["right"]).is_equal(["ap_sort_hand"])
	assert_that(map["hand_1"]["up"]).is_equal(BoardNavGraph.HAND_EXITS)


func test_desktop_hand_buttons_are_stacked_vertically() -> void:
	# Desktop reparents toggle/sort into a vertical column (toggle above sort);
	# the graph must link them up/down, not left/right.
	var map := _build(3)
	assert_that(map["ap_hand_toggle"]["down"]).is_equal(["ap_sort_hand"])
	assert_that(map["ap_sort_hand"]["up"]).is_equal(["ap_hand_toggle"])
	assert_that(map["ap_hand_toggle"]["right"]).not_contains(["ap_sort_hand"])
	assert_that(map["ap_sort_hand"]["left"]).not_contains(["ap_hand_toggle"])


func test_empty_hand_sort_buttons_can_return_to_board() -> void:
	# With no hand cards, every bottom-row zone descends into the sort button
	# (the empty-hand stand-in), so the sort/toggle pocket must carry the hand
	# row's return exits back up to the board — otherwise the cursor is trapped.
	var map := _build(0)
	assert_that(map["bot_z2"]["down"]).is_equal(["ap_sort_hand"])
	for board_exit: String in BoardNavGraph.HAND_EXITS:
		assert_array(map["ap_sort_hand"]["up"]).contains([board_exit])
		assert_array(map["ap_hand_toggle"]["up"]).contains([board_exit])


func test_populated_hand_sort_button_up_is_unchanged() -> void:
	# The escape edges only appear with an empty hand; the vertical column stands.
	var map := _build(3)
	assert_that(map["ap_sort_hand"]["up"]).is_equal(["ap_hand_toggle"])


func test_mobile_hand_buttons_stay_side_by_side() -> void:
	# Mobile keeps the pair in an HBox split pill — horizontal wiring stands;
	# both pills climb up onto the board-view toggle.
	var map := _build(3, true)
	assert_that(map["ap_hand_toggle"]["right"]).is_equal(["ap_sort_hand"])
	assert_that(map["ap_sort_hand"]["left"]).is_equal(["ap_hand_toggle"])
	assert_that(map["ap_hand_toggle"]["up"]).is_equal(["sys_view"])
	assert_that(map["ap_sort_hand"]["up"]).is_equal(["sys_view"])
	# The stack sits LEFT of the fan on mobile: right enters the hand (the
	# shared fake grid keeps ap_sort_hand at its desktop X, so nearest-by-X
	# picks the fan's right end — only the id family matters here).
	assert_bool((map["ap_sort_hand"]["right"][0] as String).begins_with("hand_")).is_true()


func test_hand_entry_picks_nearest_card_by_x() -> void:
	var map := _build(5)
	# bot_z1 (x≈250) is nearest hand_0 (x≈300); bot_z5 (x≈850) nearest the
	# right end of the fan; the hand stack enters at the rightmost card.
	assert_that(map["bot_z1"]["down"][0]).is_equal("hand_0")
	assert_that(map["bot_z5"]["down"][0]).is_equal("hand_4")
	assert_that(map["ap_hand_toggle"]["left"][0]).is_equal("hand_4")


func test_empty_hand_redirects_to_sort_button() -> void:
	var map := _build(0)
	assert_that(map["bot_z2"]["down"]).contains(["ap_sort_hand"])
	assert_bool(map.has("hand_0")).is_false()
	# The sort button itself must not gain a self-edge.
	assert_that(map["ap_sort_hand"].get("left", [])).not_contains(["ap_sort_hand"])


func test_opp_hand_row_chains_left_to_right() -> void:
	var map := _build(3, false, 0, 0, 0, "", 0, 3)
	assert_that(map["opp_hand_0"]["left"]).is_equal([])
	assert_that(map["opp_hand_0"]["right"]).is_equal(["opp_hand_1"])
	assert_that(map["opp_hand_1"]["left"]).is_equal(["opp_hand_0"])
	assert_that(map["opp_hand_2"]["right"]).is_equal(["ap_opp_hand_toggle"])
	assert_that(map["opp_hand_1"]["down"]).is_equal(BoardNavGraph.OPP_HAND_EXITS)
	# Screen edge above the fan — no wrap.
	assert_that(map["opp_hand_1"]["up"]).is_equal([])


func test_top_row_enters_opp_hand_nearest_by_x() -> void:
	var map := _build(3, false, 0, 0, 0, "", 0, 5)
	# The top row runs discard|z5|...|z1|monster_deck left to right, so
	# top_z5 (x≈250) is nearest opp_hand_0 (x≈300) and top_z1 (x≈850) the
	# right end of the fan; the opp hand stack enters at the rightmost card.
	assert_that(map["top_z5"]["up"][0]).is_equal("opp_hand_0")
	assert_that(map["top_z1"]["up"][0]).is_equal("opp_hand_4")
	assert_that(map["ap_opp_hand_toggle"]["up"][0]).is_equal("opp_hand_4")
	# top_discard keeps sys_save first (it stands when visible).
	assert_that(map["top_discard"]["up"][0]).is_equal("sys_save")
	assert_that(map["top_discard"]["up"][1]).is_equal("opp_hand_0")


func test_empty_opp_hand_drops_sentinel() -> void:
	# Unlike the local hand there is no button fallback: the top row's up
	# edges simply dead-end at the screen edge.
	var map := _build(3)
	assert_bool(map.has("opp_hand_0")).is_false()
	assert_that(map["top_z3"]["up"]).is_equal([])
	assert_that(map["ap_opp_hand_toggle"]["up"]).is_equal([])
	for id: String in map:
		for dir: String in DIRS:
			assert_that(map[id].get(dir, [])).not_contains([BoardNavGraph.OPP_HAND_SENTINEL])


func test_mobile_opp_hand_row() -> void:
	# Mobile: the opponent stack sits TOP-LEFT — the leftmost card exits onto
	# its sort pill and the rightmost onto the "..." menu; the shared PLAYMAT
	# entry edges still stitch the fan in.
	var map := _build(3, true, 0, 0, 0, "", 0, 3)
	assert_that(map["opp_hand_2"]["right"]).is_equal(["sys_menu"])
	assert_that(map["opp_hand_0"]["left"]).is_equal(["ap_opp_sort_hand"])
	assert_that(map["opp_hand_0"]["down"]).is_equal(BoardNavGraph.OPP_HAND_EXITS)
	# top_z4 (x≈400, center 460) is nearest opp_hand_2 (center 495).
	assert_that(map["top_z4"]["up"][0]).is_equal("opp_hand_2")
	# The opp stack enters its fan at the LEFT end (x≈120 → opp_hand_0), the
	# menu at the right end (x≈1150 → opp_hand_2).
	assert_that(map["ap_opp_sort_hand"]["right"][0]).is_equal("opp_hand_0")
	assert_that(map["sys_menu"]["left"][0]).is_equal("opp_hand_2")


func test_hand_at_top_swaps_the_geometric_slots() -> void:
	# Hotseat P2 turn: the acting hand's fan physically sits at the top, so
	# the hand_<i> row takes the TOP slot edges and opp_hand_<i> the BOTTOM
	# ones — id semantics unchanged, only the wiring moves.
	var map := _build(3, false, 0, 0, 0, "", 0, 3, true)
	assert_that(map["hand_1"]["down"]).is_equal(BoardNavGraph.OPP_HAND_EXITS)
	assert_that(map["hand_1"]["up"]).is_equal([])
	assert_that(map["hand_2"]["right"]).is_equal(["ap_opp_hand_toggle"])
	assert_that(map["opp_hand_1"]["up"]).is_equal(BoardNavGraph.HAND_EXITS)
	assert_that(map["opp_hand_1"]["down"]).is_equal([])
	assert_that(map["opp_hand_2"]["right"]).is_equal(["ap_sort_hand"])
	# Sentinels expand per SLOT: bottom board enters the opp fan, top board
	# the hand fan (same x pitch, so the nearest indices match the un-swapped
	# expectations).
	assert_that(map["bot_z1"]["down"][0]).is_equal("opp_hand_0")
	assert_that(map["top_z5"]["up"][0]).is_equal("hand_0")
	assert_that(map["ap_opp_hand_toggle"]["up"][0]).is_equal("hand_2")


func test_hand_at_top_empty_bottom_fan_keeps_sort_fallback() -> void:
	# The empty-fan fallbacks are geometric too: an empty BOTTOM fan (the
	# opp hand here) redirects to ap_sort_hand + gives the sort/toggle
	# pocket the return exits; the populated top fan keeps its row.
	var map := _build(3, false, 0, 0, 0, "", 0, 0, true)
	assert_bool(map.has("opp_hand_0")).is_false()
	assert_that(map["bot_z2"]["down"]).is_equal(["ap_sort_hand"])
	for board_exit: String in BoardNavGraph.HAND_EXITS:
		assert_array(map["ap_sort_hand"]["up"]).contains([board_exit])
	assert_that(map["top_z5"]["up"][0]).is_equal("hand_0")


func test_tracker_column_chains_and_stitches_on_desktop() -> void:
	var map := _build(2, false, 3)
	assert_that(map["trk_0"]["up"]).is_equal(["sys_export_log"])
	assert_that(map["trk_0"]["down"]).is_equal(["trk_1"])
	assert_that(map["trk_2"]["down"]).is_equal(["ap_cancel", "ap_confirm"])
	assert_that(map["trk_1"]["left"]).contains(["bot_deck"])
	# The board's right edge expands "tracker" to every label.
	assert_that(map["bot_deck"]["right"]).contains(["trk_0", "trk_1", "trk_2"])


func test_mobile_tracker_is_bumper_only() -> void:
	var map := _build(2, true, 3)
	# The tracker chain exists but is NOT stitched into the spatial graph —
	# no board element references trk ids; only the bumper reaches them.
	assert_that(map["trk_0"]["up"]).is_equal([])
	assert_that(map["trk_2"]["down"]).is_equal([])
	assert_that(map["trk_1"]["left"]).is_equal([])
	for id: String in map:
		if id.begins_with("trk_") or id.begins_with("hand_"):
			continue
		for dir: String in DIRS:
			assert_that(map[id].get(dir, [])).not_contains(["trk_0"])


func test_no_tracker_labels_drops_sentinel() -> void:
	var map := _build(2, false, 0)
	assert_that(map["bot_deck"]["right"]).is_equal([])
	assert_bool(map.has("trk_0")).is_false()


func test_choice_column_chains_vertically() -> void:
	var map := _build(2, false, 0, 3)
	assert_that(map["choice_0"]["up"]).is_equal([])
	assert_that(map["choice_0"]["down"]).is_equal(["choice_1"])
	assert_that(map["choice_2"]["up"]).is_equal(["choice_1"])
	assert_that(map["choice_2"]["down"]).is_equal([])


func test_stack_column_chains_and_seams_into_choice() -> void:
	var map := _build(2, false, 0, 2, 3)
	assert_that(map["stack_0"]["up"]).is_equal([])
	assert_that(map["stack_0"]["down"]).is_equal(["stack_1"])
	assert_that(map["stack_2"]["up"]).is_equal(["stack_1"])
	# Bottom stack row chains into the choice column, and choice_0 back up.
	assert_that(map["stack_2"]["down"]).is_equal(["choice_0"])
	assert_that(map["choice_0"]["up"]).is_equal(["stack_2"])
	# Free-browse exit: left walks onto the top board's right edge.
	assert_that(map["stack_1"]["left"]).is_equal(["top_monster_deck", "top_z1"])


func test_stack_column_without_choice_dead_ends_down() -> void:
	var map := _build(2, false, 0, 0, 2)
	assert_that(map["stack_1"]["down"]).is_equal([])
	assert_bool(map.has("choice_0")).is_false()


func test_no_stack_rows_leaves_right_edge_untouched() -> void:
	# No board element points AT the stack: with zero rows the map has no
	# stack ids and the choice column keeps its plain top edge.
	var map := _build(2, false, 0, 2, 0)
	assert_bool(map.has("stack_0")).is_false()
	assert_that(map["choice_0"]["up"]).is_equal([])
	for id: String in map:
		for dir: String in DIRS:
			assert_that(map[id].get(dir, [])).not_contains(["stack_0"])


func test_hint_row_chains_and_stitches() -> void:
	var map := _build(3, false, 0, 0, 0, "", 2)
	# The row chains left-to-right between the screen edge and the board's
	# left end; up reaches the log panel (one-way — on the log the dpad
	# scrolls), down expands the "hand" sentinel (nearest card by X — the
	# hint fallback rect centers at x=550, nearest hand_2 at x≈495).
	assert_that(map["hint_0"]["left"]).is_equal([])
	assert_that(map["hint_0"]["right"]).is_equal(["hint_1"])
	assert_that(map["hint_1"]["left"]).is_equal(["hint_0"])
	assert_that(map["hint_1"]["right"]).is_equal(["bot_monster_deck", "bot_z1"])
	assert_that(map["hint_0"]["down"]).is_equal(["hand_2"])
	assert_that(map["hint_0"]["up"]).is_equal(["log_panel"])
	# Ways in: left off the board's left end and off the hand's first card.
	assert_that(map["bot_monster_deck"]["left"]).is_equal(["hint_1"])
	assert_that(map["hand_0"]["left"]).is_equal(["hint_1"])


func test_no_hint_row_leaves_lanes_untouched() -> void:
	var map := _build(3)
	assert_bool(map.has("hint_0")).is_false()
	assert_that(map["bot_monster_deck"]["left"]).is_equal([])
	for id: String in map:
		for dir: String in DIRS:
			assert_that(map[id].get(dir, [])).not_contains(["hint_0"])


func test_mobile_hint_row_is_not_stitched_to_log_panel() -> void:
	# Mobile's log panel lives in a bumper-only tray: build() strips the
	# hint row's up edge; the board-side stitches stand (after the sys_view
	# chrome seam the board's left end always carries).
	var map := _build(3, true, 0, 0, 0, "", 2)
	assert_that(map["hint_0"]["up"]).is_equal([])
	assert_that(map["bot_monster_deck"]["left"]).is_equal(["sys_view", "hint_1"])


func test_mobile_fab_grid_edges() -> void:
	var map := _build(1, true)
	assert_that(map["ap_play_battle"]["right"]).is_equal(["ap_play_monster"])
	assert_that(map["ap_gain_rage"]["down"]).is_equal(["ap_fab_main"])
	# The FAB exits left into the hand fan; the fan's right end returns to it.
	assert_that(map["ap_fab_main"]["left"]).is_equal(["hand_0"])
	assert_that(map["hand_0"]["right"]).is_equal(["ap_fab_main", "ap_cancel"])
	assert_that(map["hand_0"]["left"]).is_equal(["ap_sort_hand"])


func test_mobile_build_is_closed() -> void:
	# Mobile twin of the desktop closure test: the merge + strip block must
	# leave no dangling references (regression net for the desktop-only
	# corner-column and opp-stack seams baked into PLAYMAT).
	var map := _build(5, true, 3, 2, 2, "", 2, 4)
	for id: String in map:
		for dir: String in DIRS:
			for target: String in map[id].get(dir, []):
				assert_bool(map.has(target)) \
					.override_failure_message("%s.%s -> unmapped '%s'" % [id, dir, target]) \
					.is_true()


func test_mobile_left_chrome_column_chains_vertically() -> void:
	# Opp stack -> bot-cards toggle -> Save -> CP -> Log -> view toggle ->
	# hand stack, and back up (absent nodes are traversed through).
	var map := _build(3, true, 0, 0, 0, "", 0, 3)
	assert_that(map["ap_opp_hand_toggle"]["down"]).is_equal(["sys_bot_cards"])
	assert_that(map["ap_opp_sort_hand"]["down"]).is_equal(["sys_bot_cards"])
	assert_that(map["sys_bot_cards"]["down"]).is_equal(["sys_save"])
	assert_that(map["sys_save"]["down"]).is_equal(["sys_cp"])
	assert_that(map["sys_cp"]["down"]).is_equal(["sys_log"])
	assert_that(map["sys_log"]["down"]).is_equal(["sys_view"])
	assert_that(map["sys_view"]["down"]).is_equal(["ap_hand_toggle", "ap_sort_hand"])
	assert_that(map["sys_view"]["up"]).is_equal(["sys_log"])
	assert_that(map["sys_log"]["up"]).is_equal(["sys_cp"])
	assert_that(map["sys_cp"]["up"]).is_equal(["sys_save"])
	assert_that(map["sys_save"]["up"]).is_equal(["sys_bot_cards"])
	assert_that(map["sys_bot_cards"]["up"]).is_equal(["ap_opp_hand_toggle"])


func test_mobile_right_chrome_column_chains_vertically() -> void:
	# Menu -> Turns -> the pill stack (cancel over confirm over end main,
	# matching the physical standalone-button stack) -> FAB, and back up.
	var map := _build(1, true)
	assert_that(map["sys_menu"]["down"]).is_equal(["sys_turns"])
	assert_that(map["sys_turns"]["down"]).is_equal(["ap_cancel"])
	assert_that(map["ap_cancel"]["down"]).is_equal(["ap_confirm"])
	assert_that(map["ap_confirm"]["down"]).is_equal(["ap_end_main"])
	assert_that(map["ap_end_main"]["down"]).is_equal(["ap_fab_main"])
	assert_that(map["ap_fab_main"]["up"][0]).is_equal("ap_end_main")
	assert_that(map["ap_end_main"]["up"]).is_equal(["ap_confirm"])
	assert_that(map["ap_confirm"]["up"]).is_equal(["ap_cancel"])
	assert_that(map["ap_cancel"]["up"]).is_equal(["sys_turns"])
	assert_that(map["sys_turns"]["up"]).is_equal(["sys_menu"])


func test_mobile_playmat_seams_reach_the_chrome() -> void:
	var map := _build(1, true)
	# Left edge: the opp stack off the top corner, CP level with the divider,
	# Log with the strategy column, view toggle with the monster deck.
	assert_that(map["top_discard"]["left"]).contains(["ap_opp_sort_hand"])
	assert_that(map["top_deck"]["left"]).contains(["sys_cp"])
	assert_that(map["bot_strategy_0"]["left"]).contains(["sys_cp", "sys_log"])
	assert_that(map["bot_strategy_1"]["left"]).contains(["sys_log"])
	assert_that(map["bot_monster_deck"]["left"]).contains(["sys_view"])
	# Right edge: Turns level with the boards' right ends, the pills below.
	assert_that(map["top_strategy_1"]["right"]).is_equal(["sys_turns"])
	assert_that(map["bot_deck"]["right"]).is_equal(["sys_turns"])
	assert_that(map["bot_discard"]["right"]).is_equal(["ap_cancel"])
	# The "..." menu replaces the desktop corner column and its seams.
	assert_that(map["top_monster_deck"]["right"]).is_equal(["sys_menu"])
	assert_bool(map.has("sys_bug_report")).is_false()
	assert_bool(map.has("sys_export_log")).is_false()


func test_desktop_log_panel_is_stitched_both_ways() -> void:
	var map := _build(1)
	assert_that(map["log_panel"]["right"]).contains(["top_deck", "bot_strategy_0"])
	assert_that(map["bot_strategy_0"]["left"]).contains(["log_panel"])
	assert_that(map["top_discard"]["left"]).contains(["log_panel"])


func test_desktop_save_button_is_stitched_above_log_panel() -> void:
	var map := _build(3, false, 2)
	assert_that(map["sys_save"]["right"]).is_equal(["top_discard"])
	assert_that(map["sys_save"]["down"]).is_equal(["log_panel"])
	assert_that(map["log_panel"]["up"]).is_equal(["sys_save"])
	# Live entries: on the log itself the dpad scrolls, so top_discard is
	# the route the cursor actually walks.
	assert_that(map["top_discard"]["up"]).is_equal(["sys_save"])
	assert_that(map["top_discard"]["left"]).contains(["sys_save"])


func test_mobile_top_discard_leads_to_the_opponent_hand_and_stack_before_save() -> void:
	# Save Game's desktop edges come in with the shared playmat row; on mobile
	# it sits in the left column, a fallback behind the Sort buttons.
	var map := _build(3, true, 0, 0, 0, "", 0, 3)
	assert_str(map["top_discard"]["up"][0]).starts_with("opp_hand_")
	assert_that(map["top_discard"]["up"]).not_contains(["sys_save"])
	assert_that(map["top_discard"]["left"]).is_equal(["ap_opp_sort_hand", "sys_save"])


func test_no_zone_jail_keeps_free_browse_zone_edges() -> void:
	var map := _build(3)
	assert_that(map["bot_z1"]["up"]).is_equal(["bot_rage"])
	assert_that(map["bot_z1"]["left"]).is_equal(["bot_monster_deck"])
	assert_that(map["bot_z6"]["right"]).is_equal(["bot_deck"])
	assert_that(map["bot_z5"]["down"][0]).is_equal("hand_2")


func test_zone_jail_bot_rows_wrap_horizontally() -> void:
	var map := _build(3, false, 0, 0, 0, "bot")
	# Lower row z1..z5 chains and wraps at the ends.
	assert_that(map["bot_z1"]["right"]).is_equal(["bot_z2"])
	assert_that(map["bot_z1"]["left"]).is_equal(["bot_z5"])
	assert_that(map["bot_z5"]["right"]).is_equal(["bot_z1"])
	# Upper row z8|z7|z6 chains and wraps at the ends.
	assert_that(map["bot_z8"]["left"]).is_equal(["bot_z6"])
	assert_that(map["bot_z6"]["right"]).is_equal(["bot_z8"])
	assert_that(map["bot_z8"]["right"]).is_equal(["bot_z7"])


func test_zone_jail_bot_verticals_pair_and_wrap() -> void:
	var map := _build(3, false, 0, 0, 0, "bot")
	# Up AND down both reach the paired zone in the other row.
	assert_that(map["bot_z3"]["up"]).is_equal(["bot_z8"])
	assert_that(map["bot_z3"]["down"]).is_equal(["bot_z8"])
	assert_that(map["bot_z8"]["up"]).is_equal(["bot_z3"])
	assert_that(map["bot_z8"]["down"]).is_equal(["bot_z3"])
	assert_that(map["bot_z4"]["up"]).is_equal(["bot_z7"])
	assert_that(map["bot_z7"]["down"]).is_equal(["bot_z4"])
	assert_that(map["bot_z6"]["up"]).is_equal(["bot_z5"])
	assert_that(map["bot_z5"]["down"]).is_equal(["bot_z6"])
	# z1/z2 route to z8 one-way — z8 only ever returns to z3.
	assert_that(map["bot_z1"]["up"]).is_equal(["bot_z8"])
	assert_that(map["bot_z1"]["down"]).is_equal(["bot_z8"])
	assert_that(map["bot_z2"]["up"]).is_equal(["bot_z8"])


func test_zone_jail_cuts_free_browse_exits() -> void:
	var map := _build(3, false, 2, 0, 0, "bot")
	# The jailed side's zones no longer reach rage/hand/deck/discard...
	for zone_num in range(1, 9):
		var entry: Dictionary = map["bot_z%d" % zone_num]
		for dir: String in DIRS:
			for target: String in entry.get(dir, []):
				assert_bool(target.begins_with("bot_z")) \
					.override_failure_message("bot_z%d.%s escapes jail to '%s'" % [zone_num, dir, target]) \
					.is_true()
	# ...while the other side keeps its free-browse rows untouched.
	assert_that(map["top_z3"]["down"]).is_equal(["top_z8"])
	assert_that(map["top_z1"]["right"]).is_equal(["top_monster_deck"])


func test_zone_jail_top_side_flips_both_axes() -> void:
	var map := _build(3, false, 0, 0, 0, "top")
	# The top playmat is mirrored on both axes: left/right and up/down swap.
	assert_that(map["top_z1"]["left"]).is_equal(["top_z2"])
	assert_that(map["top_z1"]["right"]).is_equal(["top_z5"])
	assert_that(map["top_z5"]["left"]).is_equal(["top_z1"])
	assert_that(map["top_z6"]["left"]).is_equal(["top_z8"])
	assert_that(map["top_z8"]["right"]).is_equal(["top_z6"])
	# Verticals flip too (up/down symmetric in the jail table, so both point
	# at the paired zone either way).
	assert_that(map["top_z1"]["down"]).is_equal(["top_z8"])
	assert_that(map["top_z1"]["up"]).is_equal(["top_z8"])
	assert_that(map["top_z8"]["down"]).is_equal(["top_z3"])
	assert_that(map["top_z8"]["up"]).is_equal(["top_z3"])
	# Bottom board keeps free-browse edges.
	assert_that(map["bot_z1"]["up"]).is_equal(["bot_rage"])


func test_zone_jail_build_stays_closed() -> void:
	for side in ["bot", "top"]:
		var map := _build(5, false, 3, 2, 2, side, 0, 4)
		for id: String in map:
			for dir: String in DIRS:
				for target: String in map[id].get(dir, []):
					assert_bool(map.has(target)) \
						.override_failure_message("[%s jail] %s.%s -> unmapped '%s'" % [side, id, dir, target]) \
						.is_true()


func test_set_map_preserves_history() -> void:
	var map := CursorMap.new(_build(3))
	map.push_visited("bot_z2")
	map.push_visited("hand_1")
	map.set_map(_build(2))
	# "up from the hand returns where you came from" must survive a rebuild.
	assert_that(map.visited()).is_equal(["bot_z2", "hand_1"] as Array[String])
	assert_str(map.next("hand_0", "up")).is_equal("bot_z2")


# --- All Together: the opponents' row (hunterdurbin/godzilla-sim-issue-tracker#232) ---

## Fake All Together geometry (1920 wide): `rows` opponent boards side by
## side across the top (board k spans x 10 + k*600 .. +580), your board below
## at x 480..1440. Each board's elements sit at its own X fractions; the
## right-side chrome (sys_*, stack, tracker, action panel) near x 1800, the
## log and save button near x 100.
func _at_rects(rows: int) -> Callable:
	# Mirrored opponent board, left to right: discard|z5|z4|z3|z2|z1|monster_deck
	# over deck|z6|z7|z8|rage|strategy column.
	var top_x := {
		"discard": 0.05, "z5": 0.2, "z4": 0.33, "z3": 0.46, "z2": 0.6, "z1": 0.73, "monster_deck": 0.9,
		"deck": 0.05, "z6": 0.2, "z7": 0.33, "z8": 0.46, "rage": 0.62, "strategy_0": 0.9,
		"strategy_1": 0.9, "strategy_2": 0.9, "cp": 0.5,
	}
	# Your board, left to right: strategy|rage|z8|z7|z6|deck over
	# monster_deck|z1|z2|z3|z4|z5|discard.
	var bot_x := {
		"strategy_0": 0.08, "strategy_1": 0.08, "strategy_2": 0.08, "rage": 0.3, "z8": 0.5, "z7": 0.65,
		"z6": 0.8, "deck": 0.93, "monster_deck": 0.08, "z1": 0.22, "z2": 0.36, "z3": 0.5,
		"z4": 0.64, "z5": 0.78, "discard": 0.93, "cp": 0.5,
	}
	return func(id: String) -> Rect2:
		var sep := id.find("_")
		var side := id.substr(0, sep)
		var rest := id.substr(sep + 1)
		if side.begins_with("top") and side.length() > 3:
			var k := side.substr(3).to_int()
			if k < rows and top_x.has(rest):
				return Rect2(Vector2(10.0 + k * 600.0 + top_x[rest] * 580.0, 100.0), Vector2(40.0, 60.0))
			return Rect2()
		if side == "bot" and bot_x.has(rest):
			return Rect2(Vector2(480.0 + bot_x[rest] * 960.0, 700.0), Vector2(60.0, 80.0))
		if id.begins_with("hand_"):
			return Rect2(Vector2(600.0 + rest.to_int() * 90.0, 1000.0), Vector2(80.0, 100.0))
		if id in ["log_panel", "sys_save"]:
			return Rect2(Vector2(100.0, 600.0), Vector2(300.0, 300.0))
		return Rect2(Vector2(1800.0, 500.0), Vector2(100.0, 40.0))


func _build_at(rows: int, hand_count: int = 3, stack_count: int = 0) -> Dictionary:
	return BoardNavGraph.build({
		"hand_count": hand_count, "opp_hand_count": 4, "tracker_count": 2,
		"stack_count": stack_count, "row_boards": rows, "rect_of": _at_rects(rows),
	})


func test_head_to_head_build_ignores_a_single_row_board() -> void:
	# row_boards 0 or 1 is Head-to-head's one `top` board: the map is unchanged.
	var plain := _build(3, false, 2, 0, 0, "", 0, 2)
	for rows in [0, 1]:
		var with_key := BoardNavGraph.build({
			"hand_count": 3, "opp_hand_count": 2, "tracker_count": 2, "row_boards": rows,
			"rect_of": _rects(3, 2),
		})
		assert_dict(with_key).is_equal(plain)


func test_all_together_row_names_every_opponent_board() -> void:
	for rows in [2, 3]:
		var map := _build_at(rows)
		for id: String in BoardNavGraph.PLAYMAT:
			if not id.begins_with("top_"):
				continue
			assert_bool(map.has(id)).override_failure_message("stale %s" % id).is_false()
			for k in range(rows):
				var copy := "top%d_%s" % [k, id.substr(4)]
				assert_bool(map.has(copy)).override_failure_message("missing %s" % copy).is_true()
		assert_bool(map.has("top%d_z1" % rows)).is_false()


func test_all_together_build_is_closed_and_has_no_head_to_head_top_ids() -> void:
	for rows in [2, 3]:
		var map := _build_at(rows, 3, 2)
		for id: String in map:
			for dir: String in DIRS:
				for target: String in map[id].get(dir, []):
					assert_bool(map.has(target)) \
						.override_failure_message("%s.%s -> unmapped '%s'" % [id, dir, target]) \
						.is_true()
					assert_bool(target.begins_with("top_")) \
						.override_failure_message("%s.%s -> two-seat '%s'" % [id, dir, target]) \
						.is_false()


func test_all_together_has_no_opponent_hand_rows() -> void:
	# The opponents' hands fan above their own boards, face down at a bot
	# table: not cursor stops (the acting hand is always the bottom fan).
	var map := _build_at(3)
	for id: String in map:
		assert_bool(id.begins_with("opp_hand_")).override_failure_message(id).is_false()
	assert_bool(map.has("hand_0")).is_true()
	assert_bool((map["bot_z3"]["down"][0] as String).begins_with("hand_")).is_true()


func test_all_together_row_boards_chain_left_to_right() -> void:
	var map := _build_at(3)
	for k in range(2):
		var here := "top%d_" % k
		var next := "top%d_" % (k + 1)
		# Right off a board's right column enters the next board's left column…
		assert_array(map[here + "monster_deck"]["right"]).is_equal([next + "discard"])
		for strat in ["strategy_0", "strategy_1", "strategy_2"]:
			assert_array(map[here + strat]["right"]).is_equal([next + "deck"])
		# …and left off that column comes back.
		assert_array(map[next + "discard"]["left"]).is_equal([here + "monster_deck"])
		assert_array(map[next + "deck"]["left"]).is_equal([here + "strategy_0", here + "strategy_1"])


func test_all_together_row_ends_keep_the_screen_edge_exits() -> void:
	var map := _build_at(3)
	assert_array(map["top0_deck"]["left"]).contains(["log_panel"])
	assert_array(map["top2_monster_deck"]["right"]).contains(["sys_bug_report"])
	# The system column leads back into the rightmost board, the log into the leftmost.
	assert_array(map["sys_concede"]["left"]).is_equal(["top2_monster_deck"])
	assert_array(map["log_panel"]["right"]).contains(["top0_deck"])


func test_all_together_row_boards_are_the_top_of_the_screen() -> void:
	# Nothing above the row: up from its first line goes nowhere.
	var map := _build_at(3)
	for k in range(3):
		for rest in ["discard", "z5", "z4", "z3", "z2", "z1", "monster_deck"]:
			assert_array(map["top%d_%s" % [k, rest]]["up"]).is_empty()


func test_all_together_your_board_reaches_the_opponent_straight_above() -> void:
	var map := _build_at(3)
	# Your board spans x 480..1440: its left end sits under board 0's right
	# side, its middle under board 1, its right end under board 2's left —
	# up goes to the nearest (center X) of the row's lower line.
	assert_array(map["bot_strategy_0"]["up"]).is_equal(["top0_strategy_0"])
	assert_array(map["bot_z8"]["up"]).is_equal(["top1_rage"])
	assert_array(map["bot_deck"]["up"]).is_equal(["top2_z7"])


func test_all_together_opponent_boards_come_down_onto_your_board() -> void:
	var map := _build_at(3)
	# Board 1's line nearer your board drops onto the nearest of your top line.
	assert_array(map["top1_z8"]["down"]).is_equal(["bot_z8"])
	assert_array(map["top1_deck"]["down"]).is_equal(["bot_strategy_0"])
	# Board 0's left end has no board under it: the nearest is your left end.
	assert_array(map["top0_deck"]["down"]).is_equal(["bot_strategy_0"])
