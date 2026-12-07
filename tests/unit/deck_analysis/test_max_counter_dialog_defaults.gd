extends GdUnitTestSuite

## MaxCounterDialog's per-deck default detection: decks whose monster deck
## runs EBP03-013 (grows strategy zones to 3 for the rest of the game) open
## the Max Counter Power preview with the 3-zone assumption pre-selected.
## Plus window/pad invariants: fixed (borderless) window, and the d-pad mesh
## covering exactly the param OptionButtons and the OK button. And the
## render: a zone card's "add … to your total" bonus gets its own line.

const Real := preload("res://tests/fixtures/real_cards.gd")


func test_deck_with_ebp03_013_expands_strategy_zones() -> void:
	var monster_entries := [
		{"card_number": "EBP02-052", "quantity": 1},
		{"card_number": "EBP03-013", "quantity": 1},
	]
	assert_bool(MaxCounterDialog.deck_expands_strategy_zones(monster_entries)).is_true()


func test_deck_without_ebp03_013_keeps_two_zones() -> void:
	var monster_entries := [{"card_number": "EBP02-052", "quantity": 1}]
	assert_bool(MaxCounterDialog.deck_expands_strategy_zones(monster_entries)).is_false()
	assert_bool(MaxCounterDialog.deck_expands_strategy_zones([])).is_false()


func test_dialog_is_borderless_fixed_window() -> void:
	var dialog: MaxCounterDialog = auto_free(MaxCounterDialog.new())
	assert_bool(dialog.borderless).is_true()
	assert_bool(dialog.unresizable).is_true()


func test_rank_params_default_to_any() -> void:
	var dialog: MaxCounterDialog = auto_free(MaxCounterDialog.new())
	assert_int(dialog._params()["monster_rank"]).is_equal(0)
	assert_int(dialog._params()["opp_monster_rank"]).is_equal(0)


func test_pad_focus_mesh_links_params_and_ok() -> void:
	var dialog: MaxCounterDialog = auto_free(MaxCounterDialog.new())
	add_child(dialog)
	var ok := dialog.get_ok_button()

	# Hidden strategy option (deck without EBP03-013) is left out of the mesh:
	# ← from the first param wraps straight to the rage option.
	dialog._strategy_count_row.visible = false
	dialog._wire_pad_focus()
	var zone: OptionButton = dialog._zone_option
	assert_object(zone.get_node(zone.focus_neighbor_bottom)).is_same(ok)
	assert_object(zone.get_node(zone.focus_neighbor_left)).is_same(dialog._rage_option)
	# The rank dropdowns sit in the band: zone → own rank → opp zone → opp rank.
	assert_object(zone.get_node(zone.focus_neighbor_right)).is_same(dialog._monster_rank_option)
	var opp_rank: OptionButton = dialog._opp_rank_option
	assert_object(opp_rank.get_node(opp_rank.focus_neighbor_left)).is_same(dialog._opp_zone_option)
	assert_object(opp_rank.get_node(opp_rank.focus_neighbor_right)).is_same(dialog._rage_option)
	assert_object(opp_rank.get_node(opp_rank.focus_neighbor_bottom)).is_same(ok)
	assert_object(ok.get_node(ok.focus_neighbor_top)).is_same(zone)
	assert_object(ok.get_node(ok.focus_neighbor_bottom)).is_same(zone)
	# OK is a one-button band: it self-loops horizontally, pinning every
	# direction so the geometric fallback can't reach the card previews.
	assert_object(ok.get_node(ok.focus_neighbor_left)).is_same(ok)
	assert_object(ok.get_node(ok.focus_neighbor_right)).is_same(ok)

	# 3-strategy-zone decks re-wire with the fourth option in the row.
	dialog._strategy_count_row.visible = true
	dialog._wire_pad_focus()
	assert_object(zone.get_node(zone.focus_neighbor_left)).is_same(dialog._strategy_count_option)


func test_pad_back_closes_on_leading_pad_cancel() -> void:
	GamepadHelper._cancel_swallow_frame = -100  # no stale twin swallow
	var dialog: MaxCounterDialog = auto_free(MaxCounterDialog.new())
	add_child(dialog)
	dialog.show()

	# The LEADING pad_cancel closes (GamepadHelper.wire_pad_close)...
	var lead := InputEventAction.new()
	lead.action = &"pad_cancel"
	lead.pressed = true
	dialog.window_input.emit(lead)
	assert_bool(dialog.visible).is_false()

	# ...and the mirrored ui_cancel twin is stamped as spent, so it can't
	# leak to the deck builder's back handler underneath.
	var twin := InputEventAction.new()
	twin.action = &"ui_cancel"
	twin.pressed = true
	assert_bool(GamepadHelper.is_swallowed_cancel(twin)) \
		.override_failure_message("the close did not stamp the twin swallow").is_true()


func _result_with_bonus() -> Dictionary:
	var zones: Array = []
	zones.resize(8)
	zones.fill({})
	zones[0] = Real.instance("EBP05-022")
	var zone_total: Array[int] = [4000, 0, 0, 0, 0, 0, 0, 0]
	var zero: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
	return {"total_cp": 4000, "monster": {}, "monster_zone": 8, "unders": {},
		"zones": zones, "zone_cp": zero, "zone_mods": zero, "zone_total_mods": zone_total,
		"strategies": [Real.instance("EBP05-066"), {}], "strategy_cp_mods": [0, 0],
		"monster_cp_mod": 0, "rage": 0, "opp_monster_zone": 1, "opp_monster_rank": 1}


func test_zone_cell_shows_its_total_bonus() -> void:
	# EBP05-022's +4000 is the total's, not its counter power: its cell shows
	# the bonus on a line of its own so the cells add up to the total.
	var dialog: MaxCounterDialog = auto_free(MaxCounterDialog.new())
	add_child(dialog)
	dialog._render(_result_with_bonus())
	var bonus_label: Label = dialog._cells[0]["bonus_label"]
	assert_bool(bonus_label.visible).is_true()
	assert_str(bonus_label.text).contains("4,000")
	assert_bool(dialog._cells[1]["bonus_label"].visible).is_false()
	# A later render without the bonus hides it again.
	var plain := _result_with_bonus()
	plain["zone_total_mods"] = [0, 0, 0, 0, 0, 0, 0, 0] as Array[int]
	dialog._render(plain)
	assert_bool(bonus_label.visible).is_false()


func test_bonus_line_clears_when_its_zone_empties_or_holds_the_monster() -> void:
	# Every cell kind resets the line, not only a zone card's.
	var dialog: MaxCounterDialog = auto_free(MaxCounterDialog.new())
	add_child(dialog)
	dialog._render(_result_with_bonus())
	var moved := _result_with_bonus()
	moved["zones"][0] = {}
	moved["monster"] = Real.instance("EBP05-001")
	moved["monster_zone"] = 1
	dialog._render(moved)
	assert_bool(dialog._cells[0]["bonus_label"].visible).is_false()
	var emptied := _result_with_bonus()
	emptied["zones"][0] = {}
	dialog._render(_result_with_bonus())
	dialog._render(emptied)
	assert_bool(dialog._cells[0]["bonus_label"].visible).is_false()


func test_negative_bonus_line_is_red() -> void:
	var dialog: MaxCounterDialog = auto_free(MaxCounterDialog.new())
	add_child(dialog)
	var result := _result_with_bonus()
	result["zone_total_mods"] = [-2000, 0, 0, 0, 0, 0, 0, 0] as Array[int]
	dialog._render(result)
	var bonus_label: Label = dialog._cells[0]["bonus_label"]
	assert_str(bonus_label.text).contains("-2,000")
	assert_object(bonus_label.get_theme_color("font_color")).is_not_equal(MaxCounterDialog.TOTAL_BONUS_COLOR)
