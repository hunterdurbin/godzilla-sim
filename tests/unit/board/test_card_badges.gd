extends GdUnitTestSuite

## CardBadges on one card, no board (hunterdurbin/godzilla-sim-issue-tracker#372):
## what each badge says, where it sits, that it is shown and hidden but never
## freed, and that a badged card outlives the board that badged it.

const CARD_SIZE := Vector2(60, 88)
const GAIN := Color(0.3, 1.0, 0.3, 1)
const LOSS := Color(1.0, 0.3, 0.3, 1)
const PLAIN := Color(0.92, 0.92, 0.95, 1)

## Every label CardBadges asked its board to scale, with its base size.
var _scaled: Dictionary[String, int] = {}


func before_test() -> void:
	_scaled.clear()


func _scale(label: Label, base: int) -> void:
	_scaled[str(label.name)] = base
	label.add_theme_font_size_override("font_size", base)


func _badges() -> CardBadges:
	return CardBadges.new(_scale)


func _card() -> Control:
	var card: Control = auto_free(load("res://scenes/cards/Card.tscn").instantiate())
	add_child(card)
	card.custom_minimum_size = Vector2.ZERO
	card.size = CARD_SIZE
	return card


func _badge(card: Control, badge_name: String) -> Label:
	return card.get_node_or_null(badge_name) as Label


## Every badge at once, as no real card has them.
func _every_mark() -> CardBadges.Marks:
	var marks := CardBadges.Marks.new()
	marks.stack = 3
	marks.under = 12
	marks.cp_mod = 1000
	marks.rank_mod = -2
	marks.total_bonus = 4000
	marks.threat_mod = 5000
	marks.monster_cp_mod = 2000
	return marks


func _assert_badge(card: Control, badge_name: String, text: String, color: Color) -> void:
	var badge := _badge(card, badge_name)
	assert_object(badge).override_failure_message("no %s" % badge_name).is_not_null()
	if badge == null:
		return
	assert_bool(badge.visible).override_failure_message("%s hidden" % badge_name).is_true()
	assert_str(badge.text).is_equal(text)
	assert_that(badge.get_theme_color("font_color")).is_equal(color)


func _assert_no_badge(card: Control, badge_name: String) -> void:
	var badge := _badge(card, badge_name)
	assert_bool(badge != null and badge.visible).override_failure_message("%s shown" % badge_name).is_false()


func test_a_card_with_no_marks_gets_no_badge() -> void:
	var card := _card()
	_badges().show(card, CardBadges.Marks.new())
	for badge_name: String in CardBadges.NAMES:
		assert_object(_badge(card, badge_name)).override_failure_message(badge_name).is_null()


func test_every_badge_says_its_mark() -> void:
	var card := _card()
	_badges().show(card, _every_mark())
	_assert_badge(card, "StackBadge", "x3", Color.YELLOW)
	_assert_badge(card, "UnderBadge", tr("STR_PB_UNDER_BADGE").format({"N": 12}), Color.YELLOW)
	_assert_badge(card, "ModifierBadge", "+1000", GAIN)
	_assert_badge(card, "RankModifierBadge", "-2", LOSS)
	_assert_badge(card, "TotalCPBadge", tr("STR_PB_TOTAL_CP_BADGE").format({"N": "+4000"}), Color(0.3, 0.6, 1.0, 1))
	_assert_badge(card, "ThreatModifierBadge", "+5000", GAIN)
	_assert_badge(card, "MonsterCPBadge", "CP +2000", Color(0.3, 0.6, 1.0, 1))


func test_a_loss_is_red_on_every_signed_badge() -> void:
	var card := _card()
	var marks := CardBadges.Marks.new()
	marks.cp_mod = -1000
	marks.rank_mod = 1
	marks.total_bonus = -4000
	marks.threat_mod = -5000
	marks.monster_cp_mod = -2000
	_badges().show(card, marks)
	_assert_badge(card, "ModifierBadge", "-1000", LOSS)
	_assert_badge(card, "RankModifierBadge", "+1", GAIN)
	_assert_badge(card, "TotalCPBadge", tr("STR_PB_TOTAL_CP_BADGE").format({"N": "-4000"}), LOSS)
	_assert_badge(card, "ThreatModifierBadge", "-5000", LOSS)
	_assert_badge(card, "MonsterCPBadge", "CP -2000", LOSS)


func test_a_lone_card_has_no_stack_badge() -> void:
	var card := _card()
	var badges := _badges()
	badges.show_stack(card, 1)
	assert_object(_badge(card, "StackBadge")).is_null()
	badges.show_stack(card, 2)
	_assert_badge(card, "StackBadge", "x2", Color.YELLOW)
	badges.show_stack(card, 1)
	_assert_no_badge(card, "StackBadge")


func test_show_stack_leaves_the_other_badges_alone() -> void:
	var card := _card()
	var badges := _badges()
	badges.show(card, _every_mark())
	badges.show_stack(card, 1)
	_assert_no_badge(card, "StackBadge")
	_assert_badge(card, "ModifierBadge", "+1000", GAIN)


## A printed "X" always shows its resolved value, with any extra beside it.
func test_a_variable_base_shows_as_a_plain_value() -> void:
	var card := _card()
	var badges := _badges()
	var marks := CardBadges.Marks.new()
	marks.cp_mod = 6000
	marks.cp_var_base = 6000
	marks.threat_mod = 0
	marks.threat_var_base = 0
	badges.show(card, marks)
	_assert_badge(card, "ModifierBadge", "6000", GAIN)
	_assert_badge(card, "ThreatModifierBadge", "0", PLAIN)
	marks.cp_mod = 7000
	marks.threat_mod = -1000
	badges.show(card, marks)
	_assert_badge(card, "ModifierBadge", "6000+1000", GAIN)
	_assert_badge(card, "ThreatModifierBadge", "0-1000", LOSS)


## 5.16.1: its whole counter power, greyed out, even with no modifier.
func test_a_card_that_does_not_engage_greys_its_whole_counter_power() -> void:
	var card := _card()
	var badges := _badges()
	var marks := CardBadges.Marks.new()
	marks.engages = false
	marks.whole_cp = 4000
	badges.show(card, marks)
	_assert_badge(card, "ModifierBadge", "4000", CardBadges.NO_ENGAGE_COLOR)
	marks.engages = true
	marks.cp_mod = 1000
	badges.show(card, marks)
	_assert_badge(card, "ModifierBadge", "+1000", GAIN)


func test_badges_sit_in_their_bands() -> void:
	var card := _card()
	_badges().show(card, _every_mark())
	var bands := {
		"ModifierBadge": [0.4, 0.72, 0.95, 0.84], "ThreatModifierBadge": [0.4, 0.72, 0.95, 0.84],
		"RankModifierBadge": [0.05, 0.04, 0.5, 0.16], "TotalCPBadge": [0.02, 0.60, 0.98, 0.72],
		"MonsterCPBadge": [0.15, 0.52, 0.7, 0.64], "UnderBadge": [0.04, 0.04, 0.95, 0.18],
	}
	for badge_name: String in bands:
		var badge := _badge(card, badge_name)
		var got := [badge.anchor_left, badge.anchor_top, badge.anchor_right, badge.anchor_bottom]
		for i in range(4):
			assert_float(got[i]).override_failure_message("%s %s" % [badge_name, got]) \
					.is_equal_approx(bands[badge_name][i], 0.0001)


## A strategy card is drawn turned -90° in its slot: its badge turns back.
func test_a_sideways_card_turns_its_modifier_badge_back() -> void:
	var card := _card()
	var marks := CardBadges.Marks.new()
	marks.sideways = true
	marks.cp_mod = 5000
	_badges().show(card, marks)
	_assert_badge(card, "ModifierBadge", "+5000", GAIN)
	var badge := _badge(card, "ModifierBadge")
	assert_float(badge.rotation).is_equal_approx(deg_to_rad(90), 0.0001)
	var center := badge.position + badge.pivot_offset
	assert_float(center.x).is_equal_approx(CARD_SIZE.x * 0.5, 0.01)
	assert_float(center.y).is_equal_approx(CARD_SIZE.y * 0.75, 0.01)


## Freed and rebuilt within a frame, the dying node would answer the next
## sync and the badge vanish.
func test_badges_are_hidden_and_shown_again_as_the_same_nodes() -> void:
	var card := _card()
	var badges := _badges()
	badges.show(card, _every_mark())
	var nodes: Dictionary[String, Label] = {}
	for badge_name: String in CardBadges.NAMES:
		nodes[badge_name] = _badge(card, badge_name)

	badges.show(card, CardBadges.Marks.new())
	for badge_name: String in CardBadges.NAMES:
		assert_bool(nodes[badge_name].is_queued_for_deletion()).is_false()
		_assert_no_badge(card, badge_name)
	badges.show(card, _every_mark())
	await await_idle_frame()

	for badge_name: String in CardBadges.NAMES:
		assert_object(_badge(card, badge_name)).override_failure_message(badge_name).is_same(nodes[badge_name])
		assert_bool(nodes[badge_name].visible).override_failure_message(badge_name).is_true()


func test_covered_badges_come_back_whatever_a_sync_did() -> void:
	var card := _card()
	var badges := _badges()
	badges.show(card, _every_mark())
	CardBadges.set_covered(card, true)
	badges.show(card, _every_mark())
	for badge_name: String in CardBadges.NAMES:
		assert_float(_badge(card, badge_name).modulate.a).override_failure_message(badge_name).is_equal(0.0)
	CardBadges.set_covered(card, false)
	for badge_name: String in CardBadges.NAMES:
		assert_float(_badge(card, badge_name).modulate.a).override_failure_message(badge_name).is_equal(1.0)


func test_every_badge_is_scaled_by_its_board() -> void:
	_badges().show(_card(), _every_mark())
	assert_dict(_scaled).is_equal({"StackBadge": 14, "UnderBadge": 14, "ModifierBadge": 12, "RankModifierBadge": 12,
		"TotalCPBadge": 10, "ThreatModifierBadge": 12, "MonsterCPBadge": 12})


func test_the_total_badge_shrinks_to_its_card_and_grows_with_the_board() -> void:
	var card := _card()
	card.size = Vector2(300, 420)
	var marks := CardBadges.Marks.new()
	marks.total_bonus = 10000
	_badges().show(card, marks)
	var badge := _badge(card, "TotalCPBadge")
	assert_int(badge.get_theme_font_size("font_size")).is_equal(10)

	CardBadges.resize_fitted(badge, 15)
	assert_int(badge.get_theme_font_size("font_size")).is_equal(15)

	card.size = Vector2(43, 63)
	var shrunk := badge.get_theme_font_size("font_size")
	assert_int(shrunk).is_less(10)
	assert_int(shrunk).is_greater_equal(6)


## The card's resized signal holds the fit: it must not need the CardBadges
## (or the board) that badged it.
func test_a_badged_card_outlives_its_badger() -> void:
	var card := _card()
	card.size = Vector2(300, 420)
	var board: BadgerStub = BadgerStub.new()
	var marks := CardBadges.Marks.new()
	marks.total_bonus = 10000
	board.badges.show(card, marks)
	board.free()

	card.size = Vector2(43, 63)

	assert_int(_badge(card, "TotalCPBadge").get_theme_font_size("font_size")).is_less(10)


class BadgerStub extends Node:
	var badges := CardBadges.new(_size)

	func _size(label: Label, base: int) -> void:
		label.add_theme_font_size_override("font_size", base)
