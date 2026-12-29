extends GdUnitTestSuite

## The log hover outline on a real PlayerBoard
## (hunterdurbin/godzilla-sim-issue-tracker#131): its own layer that never
## touches a prompt's slot or card highlights (row H7), outlining cards,
## slots and piles per LogLocator (rows H1, H2, H5), and the GameLogView
## targets that drive it (rows H4, H6), plus GameLogRow.row_targets typing
## (hunterdurbin/godzilla-sim-issue-tracker#293).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


func _board(player: PlayerState) -> Control:
	var board: Control = auto_free(load("res://scenes/board/PlayerBoard.tscn").instantiate())
	board.size = Vector2(1200, 400)
	add_child(board)
	board.sync_to_state(player)
	return board


func _overlay(board: Control, players: Array) -> LogOutlineOverlay:
	var overlay: LogOutlineOverlay = auto_free(load("res://scenes/board/hud/LogOutlineOverlay.tscn").instantiate())
	add_child(overlay)
	overlay.size = Vector2(2400, 1600) # larger than the board: no edge clamp
	overlay.players_provider = func() -> Array: return players
	overlay.rect_provider = func(loc: Dictionary, card: bool) -> Array[Rect2]:
		return board.log_location_rects(LogPlace.area_of(loc), LogPlace.index_of(loc), card)
	return overlay


func _slot_state(board: Control) -> Array:
	var out: Array = []
	for slot: Slot in board.zone_slots:
		out.append([slot.is_highlighted, slot.is_selected])
	return out


func test_a_hover_during_a_zone_prompt_leaves_the_prompt_state_untouched() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "K_0_1")}}})
	var board := _board(state.players[0])
	# A zone prompt is open: zones 2 and 4 are its valid targets.
	board.highlight_valid_zones([2, 4] as Array[int])
	var prompt_state := _slot_state(board)
	var card_highlighted: bool = board.zone_slots[3].get_card().get_node_or_null("HighlightOverlay") != null

	var overlay := _overlay(board, state.players)
	overlay.show_targets([
		LogLocator.target(LogLocator.ROLE_ORIGIN, LogPlace.location(0, LogPlace.AREA_ZONE, 2), "GONE_0_9"),
		LogLocator.target(LogLocator.ROLE_DEST, LogPlace.location(0, LogPlace.AREA_ZONE, 3), "K_0_1"),
	])
	await await_idle_frame()
	overlay.clear_targets()
	await await_idle_frame()

	assert_array(_slot_state(board)).is_equal(prompt_state)
	assert_bool(board.zone_slots[3].get_card().get_node_or_null("HighlightOverlay") != null) \
			.is_equal(card_highlighted)
	assert_int(overlay.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)


func test_the_overlay_outlines_the_card_or_the_slot_per_the_locator() -> void:
	var state := States.make_state({"p0": {"zone_cards": {3: Cards.battle(1, 5000, "K_0_1")}}})
	state.players[0].add_to_discard(Cards.battle(1, 5000, "BURIED_0_2"))
	state.players[0].add_to_discard(Cards.battle(1, 5000, "TOP_0_3"))
	var board := _board(state.players[0])
	var overlay := _overlay(board, state.players)
	overlay.show_targets([
		LogLocator.target(LogLocator.ROLE_DEST, LogPlace.location(0, LogPlace.AREA_ZONE, 3), "K_0_1"),
		LogLocator.target(LogLocator.ROLE_ORIGIN, LogPlace.location(0, LogPlace.AREA_ZONE, 5), "GONE_0_9"),
		LogLocator.target(LogLocator.ROLE_DEST, LogPlace.location(0, LogPlace.AREA_DISCARD), "BURIED_0_2"),
		LogLocator.target(LogLocator.ROLE_ORIGIN, LogPlace.location(0, LogPlace.AREA_HAND)),
	])
	await await_idle_frame()
	var drawn := overlay.resolved()
	assert_int(drawn.size()).is_equal(4)
	assert_str(str(drawn[0]["mode"])).is_equal(LogLocator.MODE_CARD)
	assert_str(str(drawn[1]["mode"])).is_equal(LogLocator.MODE_AREA)
	# A buried copy: the pile only, no badge (hunterdurbin/godzilla-sim-issue-tracker#123 row 29).
	assert_str(str(drawn[2]["mode"])).is_equal(LogLocator.MODE_AREA)
	# (The overlay keeps the rect inside its own edge.)
	assert_bool(board.discard_display.get_global_rect().grow(0.5).encloses(drawn[2]["rect"])).is_true()
	assert_str(str(drawn[3]["mode"])).is_equal(LogLocator.MODE_AREA)
	for i in range(3):
		assert_bool((drawn[i]["rect"] as Rect2).has_area()).is_true()
	# The zone's card rect sits inside its slot; the gone card's zone is the slot.
	var slot_rect: Rect2 = board.zone_slots[5].get_global_rect()
	assert_bool((drawn[1]["rect"] as Rect2).is_equal_approx(slot_rect)).is_true()


func test_the_log_view_emits_row_chip_and_pad_targets() -> void:
	var view: GameLogView = auto_free(load("res://scenes/board/hud/GameLogView.tscn").instantiate())
	view.size = Vector2(320, 400)
	add_child(view)
	var seen: Array = []
	view.log_targets_changed.connect(func(t: Array[Dictionary]) -> void: seen.append(t))
	var entry := GameLog.ability_resolved(0, "RODAN_0_3", "on_enter")
	entry[LogPlace.KEY_PLACES] = {"card_id": {LogPlace.KEY_AT: LogPlace.location(0, LogPlace.AREA_ZONE, 2)}}
	view.append(entry)
	# Pad focus works like hover (row H6): the focused chip's targets.
	view.pad_step_row(0)
	assert_int(seen.size()).is_equal(1)
	assert_int((seen[0] as Array).size()).is_equal(1)
	assert_str(str((seen[0] as Array)[0]["id"])).is_equal("RODAN_0_3")
	view.pad_clear()
	assert_int(seen.size()).is_equal(2)
	assert_int((seen[1] as Array).size()).is_equal(0)


func test_a_touch_pin_toggles_and_goes_when_the_tray_closes() -> void:
	var view: GameLogView = auto_free(load("res://scenes/board/hud/GameLogView.tscn").instantiate())
	view.size = Vector2(320, 400)
	add_child(view)
	var entry := GameLog.effect_destroyed_card(0, "SRC_0_1", 1, 2, "K_1_5")
	entry[LogPlace.KEY_PLACES] = {"destroyed_id": {LogPlace.KEY_ORIGIN: LogPlace.location(1, LogPlace.AREA_ZONE, 2),
			LogPlace.KEY_DEST: LogPlace.location(1, LogPlace.AREA_DISCARD)}}
	view.append(entry)
	var row: GameLogRow = view._rows[view._rows.size() - 1]
	var meta: String = row.chip_metas()[0]
	view._touch = true
	# Tap the chip: pinned (row H6).
	view._on_tap_down()
	row._on_meta_clicked(meta)
	assert_int(view.current_targets().size()).is_equal(2)
	# Tap it again: unpinned.
	view._on_tap_down()
	row._on_meta_clicked(meta)
	assert_int(view.current_targets().size()).is_equal(0)
	# Pin, then the tray closes.
	view._on_tap_down()
	row._on_meta_clicked(meta)
	view.clear_hover()
	assert_int(view.current_targets().size()).is_equal(0)
	# The mouse never pins (hunterdurbin/godzilla-sim-issue-tracker#123 row 15).
	view._touch = false
	row._on_meta_clicked(meta)
	assert_int(view.current_targets().size()).is_equal(0)


func test_a_row_without_a_token_has_a_typed_empty_outline() -> void:
	# A banner has no log token: row_targets() returns a typed empty array.
	# `a if c else [] as Array[T]` cast the whole ternary instead and threw
	# "Trying to return an array of type Array"
	# (hunterdurbin/godzilla-sim-issue-tracker#293).
	var row: GameLogRow = auto_free(GameLogRow.new())
	row.setup_banner("Turn 1", true, 12)
	var targets: Variant = row.row_targets()
	assert_int(typeof(targets)).is_equal(TYPE_ARRAY)
	assert_bool((targets as Array).is_typed()).is_true()
	assert_int((targets as Array).get_typed_builtin()).is_equal(TYPE_DICTIONARY)
	assert_int((targets as Array).size()).is_equal(0)


func _strategy_board(mirrored: bool, zone_count: int) -> Control:
	var state := States.make_state({})
	var player: PlayerState = state.players[0]
	player.ensure_strategy_zone_count(zone_count)
	for i in range(zone_count):
		player.strategy_zones[i] = Cards.strategy(1, "STR%d_0_%d" % [i, i])
	var board: Control = auto_free(load("res://scenes/board/PlayerBoard.tscn").instantiate())
	board.is_mirrored = mirrored
	board.size = Vector2(1200, 400)
	add_child(board)
	board.sync_to_state(player)
	return board


## Strategy zone i (LogPlace index 0-2) outlines the card drawn in
## Strategy(i+1), on both seats (P2 mirrored), with two and three zones
## (hunterdurbin/godzilla-sim-issue-tracker#136): the landscape card is
## rotated, so its rect is the rotated card's bounds, not its unrotated box.
func test_strategy_zone_index_outlines_the_card_in_its_own_slot() -> void:
	for mirrored: bool in [false, true]:
		for zone_count: int in [2, 3]:
			var board := _strategy_board(mirrored, zone_count)
			await await_idle_frame()
			for i in range(zone_count):
				var slot: Slot = board.strategy_slots[i]
				var slot_rect := slot.get_global_rect()
				for card: bool in [true, false]:
					var rects: Array[Rect2] = board.log_location_rects(LogPlace.AREA_STRATEGY, i, card)
					var where := "mirrored=%s zones=%d slot=%d card=%s rect=%s slot=%s" % [mirrored, zone_count,
							i + 1, card, rects, slot_rect]
					assert_int(rects.size()).override_failure_message(where).is_equal(1)
					assert_bool(slot_rect.grow(0.5).encloses(rects[0])).override_failure_message(where).is_true()
					assert_bool(rects[0].get_center().distance_to(slot_rect.get_center()) < 1.0) \
							.override_failure_message(where).is_true()
			board.queue_free()


## The same class of error elsewhere (hunterdurbin/godzilla-sim-issue-tracker#136):
## a zone card and the monster card outline inside their own slot on both
## seats, and the piles outline their own widget.
func test_zone_monster_and_pile_rects_sit_on_their_widgets_on_both_seats() -> void:
	for mirrored: bool in [false, true]:
		var monster := Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "MON_0_1")
		var state := States.make_state({"p0": {"zone_cards": {5: Cards.battle(1, 5000, "K_0_2")},
				"current_monster": monster, "monster_zone": 2}})
		var board: Control = auto_free(load("res://scenes/board/PlayerBoard.tscn").instantiate())
		board.is_mirrored = mirrored
		board.size = Vector2(1200, 400)
		add_child(board)
		board.sync_to_state(state.players[0])
		await await_idle_frame()
		var cases := {
			[LogPlace.AREA_ZONE, 5]: board.zone_slots[5].get_global_rect(),
			[LogPlace.AREA_MONSTER, -1]: board.zone_slots[1].get_global_rect(),
			[LogPlace.AREA_DISCARD, -1]: board.discard_display.get_global_rect(),
			[LogPlace.AREA_DECK, -1]: board._deck_display.get_global_rect(),
			[LogPlace.AREA_MONSTER_DECK, -1]: board.monster_info_display.get_global_rect(),
		}
		for key: Array in cases:
			var rects: Array[Rect2] = board.log_location_rects(str(key[0]), int(key[1]), true)
			var where := "mirrored=%s %s rects=%s widget=%s" % [mirrored, key, rects, cases[key]]
			assert_int(rects.size()).override_failure_message(where).is_equal(1)
			assert_bool((cases[key] as Rect2).grow(0.5).encloses(rects[0])).override_failure_message(where).is_true()
		board.queue_free()
