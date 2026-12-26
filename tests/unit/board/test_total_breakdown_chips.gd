extends GdUnitTestSuite

## TotalBreakdownChips.specs_for — which Shares of a Total breakdown get a
## chip, in what order, with what text and running total
## (hunterdurbin/godzilla-sim-issue-tracker#238). The headful side (hover,
## pad focus, placement, badges, live updates) is the verify scenario
## `.claude/skills/verify/scenarios/total_breakdown_chips.gd`.

const Cards := preload("res://tests/fixtures/cards.gd")


func _card(cp: int) -> Dictionary:
	return Cards.battle(3, cp, "C%d" % cp)


func _entries(stat: String, amount: int, loc: Dictionary) -> Array:
	var entries: Array = []
	ModifierBreakdown.append(entries, stat, amount, _card(0), 0, 0, loc)
	return entries


func _texts(specs: Array[Dictionary]) -> Array:
	var out: Array = []
	for spec in specs:
		out.append(spec["text"])
	return out


func _runnings(specs: Array[Dictionary]) -> Array:
	var out: Array = []
	for spec in specs:
		out.append(spec["running"])
	return out


func test_cp_chips_follow_the_snake_with_running_totals() -> void:
	# Monster's "+N to your total" first, then zones in order, strategy last.
	var shares: Array = [
		TotalBreakdown.make(BoardLocation.monster(0), TotalBreakdown.KIND_CP_TOTAL, {}, 0,
				_entries("cp_total", 2000, BoardLocation.monster(0))),
		TotalBreakdown.make(BoardLocation.zone(0, 0), TotalBreakdown.KIND_CP, _card(1000), 1000, []),
		TotalBreakdown.make(BoardLocation.zone(0, 5), TotalBreakdown.KIND_CP, _card(3000), 3000, []),
		TotalBreakdown.make(BoardLocation.strategy(0, 1), TotalBreakdown.KIND_CP_TOTAL, {}, 0,
				_entries("cp", -1000, BoardLocation.strategy(0, 1))),
	]
	var specs := TotalBreakdownChips.specs_for(shares, false)
	assert_array(_texts(specs)).is_equal(["+2,000", "+1,000", "+3,000", "-1,000"])
	assert_array(_runnings(specs)).is_equal([2000, 3000, 6000, 5000])
	assert_int(int(specs.back()["running"])).is_equal(TotalBreakdown.sum(shares))


func test_a_card_that_does_not_engage_gets_a_struck_zero() -> void:
	var left_out := TotalBreakdown.make(BoardLocation.zone(0, 1), TotalBreakdown.KIND_CP, _card(4000), 4000,
			_entries("cp_no_engage", 0, BoardLocation.zone(0, 1)), false)
	var specs := TotalBreakdownChips.specs_for([left_out], false)
	assert_int(specs.size()).is_equal(1)
	assert_bool(specs[0]["struck"]).is_true()
	assert_str(specs[0]["text"]).is_equal("0")
	assert_int(specs[0]["running"]).is_equal(0)
	assert_int(specs[0]["whole"]).is_equal(4000)


func test_a_total_bonus_is_its_own_chip_after_its_card() -> void:
	var loc := BoardLocation.zone(0, 6)
	var shares: Array = [
		TotalBreakdown.make(loc, TotalBreakdown.KIND_CP, _card(1000), 1000, []),
		TotalBreakdown.make(loc, TotalBreakdown.KIND_CP_TOTAL, _card(1000), 0, _entries("cp_total", 4000, loc)),
	]
	var specs := TotalBreakdownChips.specs_for(shares, false)
	assert_array(_texts(specs)).is_equal(["+1,000", "+4,000"])
	assert_bool(BoardLocation.same(specs[0]["loc"], specs[1]["loc"])).is_true()


func test_shares_that_add_nothing_get_no_chip() -> void:
	var shares: Array = [
		TotalBreakdown.make(BoardLocation.zone(0, 0), TotalBreakdown.KIND_CP, _card(0), 0, []),
	]
	assert_array(TotalBreakdownChips.specs_for(shares, false)).is_empty()
	assert_array(TotalBreakdownChips.specs_for([], true)).is_empty()


func test_threat_keeps_monster_then_rage_then_zones() -> void:
	var shares: Array = [
		TotalBreakdown.make(BoardLocation.monster(1), TotalBreakdown.KIND_THREAT, {}, 9000, []),
		TotalBreakdown.make(BoardLocation.rage(1), TotalBreakdown.KIND_RAGE, {}, 2 * TotalBreakdown.RAGE_THREAT, []),
		TotalBreakdown.make(BoardLocation.zone(1, 2), TotalBreakdown.KIND_THREAT, {}, 0,
				_entries("threat", 1000, BoardLocation.zone(1, 2))),
	]
	var specs := TotalBreakdownChips.specs_for(shares, true)
	assert_array(_texts(specs)).is_equal(["+9,000", "+2×5,000", "+1,000"])
	assert_array(_runnings(specs)).is_equal([9000, 19000, 20000])
