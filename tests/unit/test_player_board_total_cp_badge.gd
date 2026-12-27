extends GdUnitTestSuite

## PlayerBoard's badge for a battle card's "add … counter power to your
## total" (EBP05-022 / -060 / -064; EffectQueries.get_zone_total_cp_modifiers):
## a TotalCPBadge on the card; the CP total label is hoverable (its badges,
## TotalBreakdownBadges, replace the old tooltip). The bonus reaches sync_to_display as its own Share of the CP
## Total breakdown (TotalBreakdown.KIND_CP_TOTAL), on host and client alike.

const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")


func _board() -> Control:
	var board: Control = auto_free(load("res://scenes/board/PlayerBoard.tscn").instantiate())
	add_child(board)
	return board


func _player() -> PlayerState:
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP05-022")},
		"strategy_zones": [Real.instance("EBP05-066")], "monster_zone": 1}})
	return state.players[0]


func _sync(board: Control, player: PlayerState, total: Array) -> void:
	var card := player.get_zone_top_card(2)
	var shares: Array = [TotalBreakdown.make(BoardLocation.zone(0, 2), TotalBreakdown.KIND_CP, card,
			int(card.get("counter_power", 0)), [])]
	if int(total[2]) != 0:
		var entries: Array = []
		ModifierBreakdown.append(entries, "cp_total", int(total[2]), card, 2, 0, BoardLocation.zone(0, 2))
		shares.append(TotalBreakdown.make(BoardLocation.zone(0, 2), TotalBreakdown.KIND_CP_TOTAL, card, 0, entries))
	var display := MatchView.SeatDisplay.new()
	display.player = player
	display.cp_shares = shares
	board.sync_to_display(display)


func test_total_bonus_badges_its_card() -> void:
	var board := _board()
	var player := _player()
	_sync(board, player, [0, 0, 4000, 0, 0, 0, 0, 0])

	var card: Control = board.zone_slots[2].get_card()
	var badge := card.get_node_or_null("TotalCPBadge") as Label
	assert_object(badge).is_not_null()
	assert_bool(badge.visible).is_true()
	assert_str(badge.text).contains("+4000")
	assert_str(board.cp_label.tooltip_text).is_empty()
	assert_int(board.cp_label.mouse_filter).is_equal(Control.MOUSE_FILTER_PASS)


func test_total_bonus_badge_hides_when_the_bonus_lapses() -> void:
	var board := _board()
	var player := _player()
	_sync(board, player, [0, 0, 4000, 0, 0, 0, 0, 0])
	var card: Control = board.zone_slots[2].get_card()
	var badge := card.get_node_or_null("TotalCPBadge") as Label

	_sync(board, player, [0, 0, 0, 0, 0, 0, 0, 0])

	# Hidden, never queue_free'd (scenes/README.md: the deferred free races).
	assert_bool(is_instance_valid(badge) and not badge.is_queued_for_deletion()).is_true()
	assert_bool(badge.visible).is_false()


## The first-player choice of a rematch: the last match's Shares badge nothing.
func test_a_monster_shown_alone_has_no_badges() -> void:
	var board := _board()
	var player := _player()
	var entries: Array = []
	ModifierBreakdown.append(entries, "threat", 5000, player.current_monster, -1, 0, BoardLocation.monster(0))
	var display := MatchView.SeatDisplay.new()
	display.player = player
	display.threat_shares = [TotalBreakdown.make(BoardLocation.monster(0), TotalBreakdown.KIND_THREAT,
			player.current_monster, 1000, entries)]
	board.sync_to_display(display)
	assert_bool((board.monster_card.get_node("ThreatModifierBadge") as Label).visible).is_true()
	board.reset_visuals()

	board.show_monster_alone(player)

	assert_object(board.monster_card).is_not_null()
	assert_object(board.monster_card.get_node_or_null("ThreatModifierBadge")).is_null()


func test_total_bonus_badge_fits_a_narrow_card() -> void:
	# The mobile layout's opponent board draws zone cards ~43px wide; the
	# widest bonus (EBP05-060's +10000) must shrink to the card, centred,
	# not run past its edge (hunterdurbin/godzilla-sim-issue-tracker#93).
	var board := _board()
	var player := _player()
	_sync(board, player, [0, 0, 10000, 0, 0, 0, 0, 0])
	var card: Control = board.zone_slots[2].get_card()
	var badge := card.get_node_or_null("TotalCPBadge") as Label

	card.size = Vector2(43, 63)
	await await_idle_frame()

	var rect := badge.get_rect()
	assert_float(rect.position.x).is_greater_equal(0.0)
	assert_float(rect.end.x).is_less_equal(card.size.x)
	assert_float(absf(rect.get_center().x - card.size.x / 2.0)).is_less(1.0)
	# The text and its outline fit the badge's own (anchored) width, so
	# clip_text cuts nothing.
	var font := badge.get_theme_font("font")
	var text_w := font.get_string_size(badge.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			badge.get_theme_font_size("font_size")).x + badge.get_theme_constant("outline_size")
	assert_float(text_w).is_less_equal(rect.size.x)

