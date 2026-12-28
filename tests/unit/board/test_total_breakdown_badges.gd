extends GdUnitTestSuite

## TotalBreakdownBadges.specs_for — which Shares of a Total breakdown get a
## badge, in what order (both Options › Total breakdown order settings),
## with what text, style and running total
## (hunterdurbin/godzilla-sim-issue-tracker#238). The headful side (hover,
## pad focus, scrim, pill, placement, badges hidden, live updates) is the
## verify scenario `.claude/skills/verify/scenarios/total_breakdown_badges.gd`;
## the pointer frame by frame is tests/ui/ TotalBreakdownHoverTest.

const Cards := preload("res://tests/fixtures/cards.gd")


func _card(cp: int) -> Dictionary:
	return Cards.battle(3, cp, "C%d" % cp)


func _entries(stat: String, amount: int, loc: Dictionary) -> Array:
	var entries: Array = []
	ModifierBreakdown.append(entries, stat, amount, _card(0), 0, 0, loc)
	return entries


func _field(specs: Array[Dictionary], key: String) -> Array:
	var out: Array = []
	for spec in specs:
		out.append(spec[key])
	return out


## Seat 0: a monster modifier, zones 1 and 6, a strategy in slot 2.
func _cp_shares() -> Array:
	return [
		TotalBreakdown.make(BoardLocation.monster(0), TotalBreakdown.KIND_CP_TOTAL, {}, 0,
				_entries("cp", 2000, BoardLocation.monster(0))),
		TotalBreakdown.make(BoardLocation.zone(0, 0), TotalBreakdown.KIND_CP, _card(1000), 1000, []),
		TotalBreakdown.make(BoardLocation.zone(0, 5), TotalBreakdown.KIND_CP, _card(3000), 3000, []),
		TotalBreakdown.make(BoardLocation.strategy(0, 1), TotalBreakdown.KIND_CP_TOTAL, {}, 0,
				_entries("cp", -1000, BoardLocation.strategy(0, 1))),
	]


func test_cp_battle_zones_first_by_default() -> void:
	var shares := _cp_shares()
	var specs := TotalBreakdownBadges.specs_for(shares)
	assert_array(_field(specs, "text")).is_equal(["+2,000", "+1,000", "+3,000", "-1,000"])
	assert_array(_field(specs, "running")).is_equal([2000, 3000, 6000, 5000])
	assert_int(int(specs.back()["running"])).is_equal(TotalBreakdown.sum(shares))


func test_cp_strategy_zones_first() -> void:
	var shares := _cp_shares()
	var specs := TotalBreakdownBadges.specs_for(shares, true)
	# The monster stays first; the strategy slot comes before the zones.
	assert_array(_field(specs, "text")).is_equal(["+2,000", "-1,000", "+1,000", "+3,000"])
	assert_array(_field(specs, "running")).is_equal([2000, 1000, 2000, 5000])
	assert_int(int(specs.back()["running"])).is_equal(TotalBreakdown.sum(shares))


func test_strategy_slots_keep_their_order_when_first() -> void:
	var shares: Array = [
		TotalBreakdown.make(BoardLocation.zone(0, 2), TotalBreakdown.KIND_CP, _card(1000), 1000, []),
		TotalBreakdown.make(BoardLocation.strategy(0, 0), TotalBreakdown.KIND_CP_TOTAL, {}, 0,
				_entries("cp", 1000, BoardLocation.strategy(0, 0))),
		TotalBreakdown.make(BoardLocation.strategy(0, 2), TotalBreakdown.KIND_CP_TOTAL, {}, 0,
				_entries("cp", 3000, BoardLocation.strategy(0, 2))),
	]
	var areas: Array = []
	for spec in TotalBreakdownBadges.specs_for(shares, true):
		areas.append("%s%d" % [BoardLocation.area_of(spec["loc"]), BoardLocation.index_of(spec["loc"])])
	assert_array(areas).is_equal(["%s0" % BoardLocation.AREA_STRATEGY, "%s2" % BoardLocation.AREA_STRATEGY,
			"%s2" % BoardLocation.AREA_ZONE])


func test_no_running_total_on_the_first_badge_only() -> void:
	var specs := TotalBreakdownBadges.specs_for(_cp_shares())
	assert_array(_field(specs, "show_running")).is_equal([false, true, true, true])
	specs = TotalBreakdownBadges.specs_for(_cp_shares(), true)
	assert_array(_field(specs, "show_running")).is_equal([false, true, true, true])


func test_a_card_that_does_not_engage_gets_a_struck_badge() -> void:
	var shares: Array = [
		TotalBreakdown.make(BoardLocation.zone(0, 0), TotalBreakdown.KIND_CP, _card(6000), 6000, []),
		TotalBreakdown.make(BoardLocation.zone(0, 1), TotalBreakdown.KIND_CP, _card(3000), 3000,
				_entries("cp_no_engage", 0, BoardLocation.zone(0, 1)), false),
		TotalBreakdown.make(BoardLocation.zone(0, 2), TotalBreakdown.KIND_CP, _card(1000), 1000, []),
	]
	var specs := TotalBreakdownBadges.specs_for(shares)
	assert_array(_field(specs, "style")).is_equal([TotalBreakdownBadges.STYLE_BADGE,
			TotalBreakdownBadges.STYLE_STRUCK, TotalBreakdownBadges.STYLE_BADGE])
	# Its own counter power, struck; the total does not move, no running.
	assert_str(specs[1]["text"]).is_equal("3,000")
	assert_int(specs[1]["amount"]).is_equal(0)
	assert_int(specs[1]["running"]).is_equal(6000)
	assert_array(_field(specs, "show_running")).is_equal([false, false, true])
	assert_array(_field(specs, "running")).is_equal([6000, 6000, 7000])


func test_a_struck_first_badge_leaves_the_running_total_to_the_next_one() -> void:
	var shares: Array = [
		TotalBreakdown.make(BoardLocation.zone(0, 0), TotalBreakdown.KIND_CP, _card(3000), 3000,
				_entries("cp_no_engage", 0, BoardLocation.zone(0, 0)), false),
		TotalBreakdown.make(BoardLocation.zone(0, 1), TotalBreakdown.KIND_CP, _card(1000), 1000, []),
		TotalBreakdown.make(BoardLocation.zone(0, 2), TotalBreakdown.KIND_CP, _card(2000), 2000, []),
	]
	var specs := TotalBreakdownBadges.specs_for(shares)
	assert_array(_field(specs, "show_running")).is_equal([false, false, true])


func test_a_total_bonus_is_its_own_badge_after_its_card() -> void:
	var loc := BoardLocation.zone(0, 6)
	var shares: Array = [
		TotalBreakdown.make(loc, TotalBreakdown.KIND_CP, _card(1000), 1000, []),
		TotalBreakdown.make(loc, TotalBreakdown.KIND_CP_TOTAL, _card(1000), 0, _entries("cp_total", 4000, loc)),
	]
	var specs := TotalBreakdownBadges.specs_for(shares)
	assert_array(_field(specs, "text")).is_equal(["+1,000", "+4,000"])
	assert_array(_field(specs, "style")).is_equal([TotalBreakdownBadges.STYLE_BADGE,
			TotalBreakdownBadges.STYLE_BONUS])
	assert_bool(BoardLocation.same(specs[0]["loc"], specs[1]["loc"])).is_true()


func test_a_bonus_card_with_no_counter_power_gets_only_the_bonus() -> void:
	# EBP05-022: counter power 0, "+4,000 to your total".
	var loc := BoardLocation.zone(0, 6)
	var shares: Array = [
		TotalBreakdown.make(BoardLocation.zone(0, 0), TotalBreakdown.KIND_CP, _card(6000), 6000, []),
		TotalBreakdown.make(loc, TotalBreakdown.KIND_CP, _card(0), 0, []),
		TotalBreakdown.make(loc, TotalBreakdown.KIND_CP_TOTAL, _card(0), 0, _entries("cp_total", 4000, loc)),
	]
	var specs := TotalBreakdownBadges.specs_for(shares)
	assert_array(_field(specs, "style")).is_equal([TotalBreakdownBadges.STYLE_BADGE,
			TotalBreakdownBadges.STYLE_BONUS])
	assert_array(_field(specs, "running")).is_equal([6000, 10000])


func test_a_bonus_card_with_no_counter_power_that_does_not_engage_gets_only_the_bonus() -> void:
	var loc := BoardLocation.zone(0, 6)
	var shares: Array = [
		TotalBreakdown.make(loc, TotalBreakdown.KIND_CP, _card(0), 0,
				_entries("cp_no_engage", 0, loc), false),
		TotalBreakdown.make(loc, TotalBreakdown.KIND_CP_TOTAL, _card(0), 0, _entries("cp_total", 4000, loc)),
	]
	var specs := TotalBreakdownBadges.specs_for(shares)
	assert_array(_field(specs, "style")).is_equal([TotalBreakdownBadges.STYLE_BONUS])
	assert_array(_field(specs, "show_running")).is_equal([false])


func test_monster_and_strategy_bonuses_are_plain_badges() -> void:
	var specs := TotalBreakdownBadges.specs_for(_cp_shares())
	assert_str(specs[0]["style"]).is_equal(TotalBreakdownBadges.STYLE_BADGE)
	assert_str(specs[3]["style"]).is_equal(TotalBreakdownBadges.STYLE_BADGE)


func test_shares_that_add_nothing_get_no_badge() -> void:
	var shares: Array = [
		TotalBreakdown.make(BoardLocation.zone(0, 0), TotalBreakdown.KIND_CP, _card(0), 0, []),
	]
	assert_array(TotalBreakdownBadges.specs_for(shares)).is_empty()
	assert_array(TotalBreakdownBadges.specs_for([])).is_empty()
	assert_array(TotalBreakdownBadges.specs_for([], true)).is_empty()


func _threat_shares() -> Array:
	return [
		TotalBreakdown.make(BoardLocation.monster(1), TotalBreakdown.KIND_THREAT, {}, 9000, []),
		TotalBreakdown.make(BoardLocation.rage(1), TotalBreakdown.KIND_RAGE, {}, 2 * TotalBreakdown.RAGE_THREAT, []),
		TotalBreakdown.make(BoardLocation.zone(1, 2), TotalBreakdown.KIND_THREAT, {}, 0,
				_entries("threat", 1000, BoardLocation.zone(1, 2))),
		TotalBreakdown.make(BoardLocation.strategy(1, 0), TotalBreakdown.KIND_THREAT, {}, 0,
				_entries("threat", 3000, BoardLocation.strategy(1, 0))),
	]


func test_threat_runs_monster_rage_then_zones_then_strategy() -> void:
	var specs := TotalBreakdownBadges.specs_for(_threat_shares())
	assert_array(_field(specs, "text")).is_equal(["+9,000", "+10,000", "+1,000", "+3,000"])
	assert_array(_field(specs, "running")).is_equal([9000, 19000, 20000, 23000])
	assert_array(_field(specs, "show_running")).is_equal([false, true, true, true])
	assert_str(specs[1]["style"]).is_equal(TotalBreakdownBadges.STYLE_RAGE)
	assert_int(specs[1]["rage"]).is_equal(2)


func test_threat_keeps_monster_and_rage_first_with_strategy_first() -> void:
	var specs := TotalBreakdownBadges.specs_for(_threat_shares(), true)
	assert_array(_field(specs, "text")).is_equal(["+9,000", "+10,000", "+3,000", "+1,000"])
	assert_str(specs[1]["style"]).is_equal(TotalBreakdownBadges.STYLE_RAGE)
	assert_int(int(specs.back()["running"])).is_equal(TotalBreakdown.sum(_threat_shares()))


func test_rage_zero_has_no_band() -> void:
	var shares: Array = [
		TotalBreakdown.make(BoardLocation.monster(1), TotalBreakdown.KIND_THREAT, {}, 9000, []),
		TotalBreakdown.make(BoardLocation.rage(1), TotalBreakdown.KIND_RAGE, {}, 0, []),
	]
	assert_array(_field(TotalBreakdownBadges.specs_for(shares), "style")) \
			.is_equal([TotalBreakdownBadges.STYLE_BADGE])


func test_the_setting_picks_the_order() -> void:
	var saved := GameSettings.total_breakdown_order
	GameSettings.total_breakdown_order = GameSettings.TotalBreakdownOrder.STRATEGY_FIRST
	assert_bool(TotalBreakdownBadges.strategy_first_setting()).is_true()
	GameSettings.total_breakdown_order = GameSettings.TotalBreakdownOrder.BATTLE_FIRST
	assert_bool(TotalBreakdownBadges.strategy_first_setting()).is_false()
	GameSettings.total_breakdown_order = saved
