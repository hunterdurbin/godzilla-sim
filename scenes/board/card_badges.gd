class_name CardBadges
extends RefCounted
## A card's badges on the board (hunterdurbin/godzilla-sim-issue-tracker#372):
## its stack size (a monster card's: the cards under it), counter power,
## rank, "add … to your total", threat and monster counter power, drawn on
## any card Control from its `Marks`.
## PlayerBoard holds one, fills the Marks from its SeatDisplay and passes how
## its text scales. The badges a Card draws itself (play cost, power and
## threat previews) are card.gd's.
##
## A badge is created once, then shown and hidden, never queue_free'd:
## queue_free() is deferred to the end of the frame, but get_node_or_null()
## keeps returning the dying node to syncs within that frame, so a free and
## recreate races with the deferred deletion and the badge can vanish (e.g.
## when an engagement restriction briefly zeroes the modifier during the
## counter phase).

const STACK := "StackBadge"
## A monster card's: the cards under it.
const UNDER := "UnderBadge"
## A battle or strategy card's counter power.
const CP := "ModifierBadge"
const RANK := "RankModifierBadge"
const TOTAL_CP := "TotalCPBadge"
const THREAT := "ThreatModifierBadge"
const MONSTER_CP := "MonsterCPBadge"
## Every badge's node name on its card.
const NAMES: Array[String] = [STACK, UNDER, CP, RANK, TOTAL_CP, THREAT, MONSTER_CP]

## Base font sizes (the board scales them, BoardTextScale).
const FONT := 12
const STACK_FONT := 14
const TOTAL_FONT := 10
## The size a fitted label (`resize_fitted`) shrinks to at most when its text
## is too wide for its place (a last resort, under BoardTextScale.FLOOR).
const FIT_MIN_FONT := 6
## Meta on a fitted label: its scaled size, the most it is drawn at.
const META_FIT_MAX := &"text_fit_max"
## Metas on a fitted label with a short form (`set_fitted_text`): both texts.
const META_FIT_FULL := &"text_fit_full"
const META_FIT_SHORT := &"text_fit_short"
## Under this size a fitted label takes its short form (a mini board's cards
## are ~22px wide).
const FIT_SHORT_UNDER := 9

const GAIN_COLOR := Color(0.3, 1.0, 0.3, 1)
const LOSS_COLOR := Color(1.0, 0.3, 0.3, 1)
## A variable base ("counter power X") with nothing gained or lost.
const PLAIN_COLOR := Color(0.92, 0.92, 0.95, 1)
## What a card adds to the total, not to its own counter power.
const TO_TOTAL_COLOR := Color(0.3, 0.6, 1.0, 1)
## A card that does not engage (its counter power is not in the total).
const NO_ENGAGE_COLOR := Color(0.6, 0.6, 0.62, 1)


## What one card's badges say; the defaults show none.
class Marks:
	## The cards in its stack, itself included; shown from 2.
	var stack: int = 1
	## A monster card: the cards under it, itself not counted, as "N or more
	## cards under this card" counts them (PlayerState.monster_stack, less the
	## cards still flying there; hidden at 0).
	var under: int = 0
	## Its counter power modifier, a resolved variable base included.
	var cp_mod: int = 0
	## The resolved base of a printed "counter power X"; -1 for a fixed one.
	## A variable one always shows (the art reads "X"), its extras beside it.
	var cp_var_base: int = -1
	## False: it does not engage (5.16.1), so `whole_cp` shows greyed out.
	var engages: bool = true
	var whole_cp: int = 0
	var rank_mod: int = 0
	## Its "add … counter power to your total" (EBP05-022): the total's, not
	## the card's own, so it shows even when the card does not engage.
	var total_bonus: int = 0
	## A monster card's threat level modifier and variable base (as the
	## counter power's).
	var threat_mod: int = 0
	var threat_var_base: int = -1
	## A monster card's counter power modifier.
	var monster_cp_mod: int = 0
	## A strategy card: drawn turned -90° in its landscape slot.
	var sideways: bool = false


## `func(label: Label, base: int)`: sizes a new badge for its board, and
## again whenever the board's drawn size changes (`resize_fitted` for one
## carrying META_FIT_MAX).
var _scale_label: Callable


func _init(scale_label: Callable) -> void:
	_scale_label = scale_label


## Draws `marks` on `card`: every badge shown with its value or hidden.
func show(card: Control, marks: Marks) -> void:
	show_stack(card, marks.stack)
	show_under(card, marks.under)
	_show_cp(card, marks)
	_set_stat(_badge(card, RANK, marks.rank_mod != 0), marks.rank_mod, -1)
	_show_total(card, marks.total_bonus)
	_set_stat(_badge(card, THREAT, _has_stat(marks.threat_mod, marks.threat_var_base)),
			marks.threat_mod, marks.threat_var_base)
	_show_monster_cp(card, marks.monster_cp_mod)


## Draws the stack badge alone (a card landing under a strategy card).
func show_stack(card: Control, count: int) -> void:
	var badge := _badge(card, STACK, count > 1)
	if badge:
		badge.text = "x%d" % count


## Hides `card`'s badges while something covers them (a Total breakdown), or
## uncovers them. Through modulate, so `show`'s own show / hide stays its.
static func set_covered(card: Control, covered: bool) -> void:
	for badge_name: String in NAMES:
		var badge := card.get_node_or_null(badge_name) as CanvasItem
		if badge:
			badge.modulate.a = 0.0 if covered else 1.0


## A fitted label (the total and under badges, the discard pile's monster
## count), scaled to at most `max_size`: the largest size up to it whose
## text (and outline) fits the width its anchors give it on its parent.
static func resize_fitted(label: Label, max_size: int) -> void:
	label.set_meta(META_FIT_MAX, max_size)
	fit_width(label)


## Draws the under badge alone (a card landing on or under the monster).
func show_under(card: Control, count: int) -> void:
	var badge := _badge(card, UNDER, count > 0)
	if badge:
		set_fitted_text(badge, tr("STR_PB_UNDER_BADGE").format({"N": count}),
				tr("STR_PB_UNDER_BADGE_SHORT").format({"N": count}))


func _show_cp(card: Control, marks: Marks) -> void:
	var badge := _badge(card, CP, not marks.engages or _has_stat(marks.cp_mod, marks.cp_var_base))
	if badge and marks.sideways:
		_turn_upright(badge, card) # before its text, which may widen the box
	if marks.engages:
		_set_stat(badge, marks.cp_mod, marks.cp_var_base)
	else:
		_set_text(badge, "%d" % marks.whole_cp, NO_ENGAGE_COLOR)


## A strategy card is portrait in local space and its slot turns it -90°:
## portrait bottom-center is the drawn card's middle-right, and the badge
## turns +90° back so its text reads horizontally.
func _turn_upright(badge: Label, card: Control) -> void:
	var box := Vector2(card.size.x * 0.8, card.size.y * 0.15)
	badge.set_anchors_preset(Control.PRESET_TOP_LEFT)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.size = box
	badge.pivot_offset = box / 2.0
	badge.rotation = deg_to_rad(90)
	badge.position = Vector2(card.size.x * 0.5, card.size.y * 0.75) - box / 2.0


static func _has_stat(modifier: int, var_base: int) -> bool:
	return modifier != 0 or var_base >= 0


## A stat's modifier, or its variable base as a plain value with the rest of
## `modifier` (which includes the base) as a delta beside it.
static func _set_stat(badge: Label, modifier: int, var_base: int) -> void:
	if var_base < 0:
		_set_text(badge, "%+d" % modifier, _signed_color(modifier))
		return
	var extra := modifier - var_base
	_set_text(badge, ("%d" % var_base) if extra == 0 else ("%d%+d" % [var_base, extra]),
			PLAIN_COLOR if modifier == 0 else _signed_color(modifier))


func _show_total(card: Control, bonus: int) -> void:
	var badge := _badge(card, TOTAL_CP, bonus != 0)
	if badge:
		_set_text(badge, tr("STR_PB_TOTAL_CP_BADGE").format({"N": "%+d" % bonus}),
				_signed_color(bonus, TO_TOTAL_COLOR))
		fit_width(badge)


func _show_monster_cp(card: Control, modifier: int) -> void:
	_set_text(_badge(card, MONSTER_CP, modifier != 0), "CP %+d" % modifier,
			_signed_color(modifier, TO_TOTAL_COLOR))


static func _signed_color(modifier: int, gain: Color = GAIN_COLOR) -> Color:
	return gain if modifier > 0 else LOSS_COLOR


static func _set_text(badge: Label, text: String, color: Color) -> void:
	if badge:
		badge.text = text
		badge.add_theme_color_override("font_color", color)


## `card`'s badge `badge_name`, shown (created on first use); null, and any
## there hidden, when not `shown`.
func _badge(card: Control, badge_name: String, shown: bool) -> Label:
	var badge := card.get_node_or_null(badge_name) as Label
	if not shown:
		if badge:
			badge.visible = false
		return null
	if badge == null:
		badge = _create(card, badge_name)
	badge.visible = true
	return badge


func _create(card: Control, badge_name: String) -> Label:
	var badge := Label.new()
	badge.name = badge_name
	badge.add_theme_color_override("font_outline_color", Color.BLACK)
	badge.add_theme_constant_override("outline_size", 3)
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var base := FONT
	match badge_name:
		STACK:
			base = STACK_FONT
			badge.add_theme_color_override("font_color", Color.YELLOW)
			badge.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			badge.offset_left = -40
			badge.offset_right = -4
			badge.offset_top = 4
		UNDER:
			# The stack badge's corner and colour; a monster card has no rank
			# badge, so the whole top band is its.
			base = STACK_FONT
			badge.add_theme_color_override("font_color", Color.YELLOW)
			_place(badge, HORIZONTAL_ALIGNMENT_RIGHT, 0.04, 0.04, 0.95, 0.18)
			keep_fitted(badge, card, base)
		CP, THREAT:
			# The same low band, so a battle card's counter power lines up
			# with a monster card's threat.
			_place(badge, HORIZONTAL_ALIGNMENT_RIGHT, 0.4, 0.72, 0.95, 0.84)
		RANK:
			_place(badge, HORIZONTAL_ALIGNMENT_LEFT, 0.05, 0.04, 0.5, 0.16)
		MONSTER_CP:
			# Above the threat, so both fit on one monster card.
			_place(badge, HORIZONTAL_ALIGNMENT_LEFT, 0.15, 0.52, 0.7, 0.64)
		TOTAL_CP:
			# The band above the counter power, never wider than its anchors:
			# the font shrinks to fit (the mobile opponent board's cards are
			# ~43px wide), clipping is the last resort.
			base = TOTAL_FONT
			_place(badge, HORIZONTAL_ALIGNMENT_CENTER, 0.02, 0.60, 0.98, 0.72)
			keep_fitted(badge, card, base)
	_scale_label.call(badge, base)
	card.add_child(badge)
	return badge


static func _place(badge: Label, alignment: HorizontalAlignment, left: float, top: float,
		right: float, bottom: float) -> void:
	badge.horizontal_alignment = alignment
	badge.anchor_left = left
	badge.anchor_top = top
	badge.anchor_right = right
	badge.anchor_bottom = bottom


## Makes `label` a fitted label, drawn at most at `max_size`: refitted
## whenever `area`, the parent it has or is about to get, resizes.
static func keep_fitted(label: Label, area: Control, max_size: int) -> void:
	label.clip_text = true
	label.set_meta(META_FIT_MAX, max_size)
	area.resized.connect(fit_width.bind(label))


## A fitted label's text, with the `short` one it takes where `full` would
## draw under FIT_SHORT_UNDER.
static func set_fitted_text(label: Label, full: String, short: String) -> void:
	label.set_meta(META_FIT_FULL, full)
	label.set_meta(META_FIT_SHORT, short)
	label.text = full
	fit_width(label)


## `label`'s font (and form, `set_fitted_text`) for its parent's width (not the label's own size, which a
## resize may not have laid out yet): run after its text changes. Static: the
## parent's resized signal holds it, and a card can outlive the board that
## badged it.
static func fit_width(label: Label) -> void:
	var area := label.get_parent() as Control
	if area == null or area.size.x <= 0.0:
		return
	var available := area.size.x * (label.anchor_right - label.anchor_left) \
			- label.get_theme_constant("outline_size")
	var max_size: int = label.get_meta(META_FIT_MAX, TOTAL_FONT)
	if label.has_meta(META_FIT_FULL):
		label.text = label.get_meta(META_FIT_FULL)
	var size_px := BoardTextScale.fitting_font_size(label, available, max_size, FIT_MIN_FONT)
	if size_px < FIT_SHORT_UNDER and label.has_meta(META_FIT_SHORT):
		label.text = label.get_meta(META_FIT_SHORT)
		size_px = BoardTextScale.fitting_font_size(label, available, max_size, FIT_MIN_FONT)
	if size_px != label.get_theme_font_size("font_size"):
		label.add_theme_font_size_override("font_size", size_px)
