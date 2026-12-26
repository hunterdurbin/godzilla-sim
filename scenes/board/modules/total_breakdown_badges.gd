class_name TotalBreakdownBadges
extends Control

## Total breakdown badges (hunterdurbin/godzilla-sim-issue-tracker#238):
## while the pointer hovers, or the pad cursor rests on, a seat's CP or
## threat total label (either board), its Total breakdown (GLOSSARY) shows
## on that seat's board:
##
## - The board is dimmed (a scrim over its playmat only) and the label
##   becomes a pill with the total alone ("CP 12,000").
## - Each Share that adds something gets a corner badge in the label's
##   colour at its card's on-screen bottom-right (where printed CP sits; the
##   same corner on the mirrored board), its signed net amount on it. Above
##   every badge but the first counted one, a caption gives the running
##   total ("= 7,000"); the last one equals the label.
## - A battle card that does not engage (5.16.1): a grey badge with its
##   counter power struck through and "can't engage" above it (no running
##   total: the total did not move); its tooltip gives the reason. Only
##   these badges take the pointer.
## - An "add … to your total" bonus (EBP05-022): its own badge, at the
##   bottom of its card's stack of badges, "to total" under it. A card whose
##   own counter power adds 0 gets no badge of its own.
## - Threat: the monster card's badge, then the rage as a band over the rage
##   stack ("+10,000 · rage 2", hiding the stack's "(+N)" text), then the
##   zone and strategy threat modifiers.
## - Order (specs_for): the monster first (threat: then the rage), then the
##   battle zones 1→8 and strategy zones 1→3, which first per the local
##   Options › Total breakdown order (GameSettings.total_breakdown_order;
##   never synced — TotalBreakdown's own order is untouched).
## - The badges fade in one by one (STEP, at most REVEAL_MAX in all; all at
##   once with Animations: Off) and go together when the hover ends (LINGER
##   lets the pointer reach a struck badge's tooltip). A state change while
##   open updates them in place, no replay.
## - The cards that carry a badge hide their own badges meanwhile
##   (PlayerBoard.hide_badges_at).
##
## Reads only what the board already shows (PlayerBoard.total_shares, the
## MatchView's Shares), so a client's boards break down the same. Mobile
## has no breakdown yet (out of scope). Never loaded by the harness stub or
## headless board.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## Seconds between two badges appearing, the whole sequence's cap, and one
## badge's fade.
const STEP := 0.05
const REVEAL_MAX := 0.45
const FADE := 0.12
## Seconds the badges stay after the hover leaves the label and its badges.
const LINGER := 0.35

## Spec styles.
const STYLE_BADGE := "badge"
const STYLE_STRUCK := "struck"
const STYLE_BONUS := "bonus"
const STYLE_RAGE := "rage"

const CP_COLOR := Color("#8cc8ff")
const THREAT_COLOR := Color("#ffa04d")
## Dark ink on a coloured badge.
const BADGE_INK := Color("#06111d")
const THREAT_INK := Color("#1d0f03")
const STRUCK_BG := Color("#33373e")
const STRUCK_INK := Color("#b3bac4")
const CAPTION_GREY := Color("#d5dae1")
const TO_TOTAL_INK := Color("#cfe7ff")
const SCRIM_COLOR := Color(4.0 / 255.0, 6.0 / 255.0, 10.0 / 255.0, 0.5)
const CP_PILL_BG := Color(9.0 / 255.0, 24.0 / 255.0, 40.0 / 255.0, 0.96)
const CP_PILL_INK := Color("#e4f2ff")
const THREAT_PILL_BG := Color(36.0 / 255.0, 20.0 / 255.0, 8.0 / 255.0, 0.96)
const THREAT_PILL_INK := Color("#ffe6cf")
const BAND_BG := Color(38.0 / 255.0, 20.0 / 255.0, 6.0 / 255.0, 0.95)
const BAND_CAPTION := Color("#ffb878")

const BADGE_SIZE := Vector2(58.0, 24.0)
const BADGE_PAD := 5.0
const BADGE_FONT := 16
const STRUCK_FONT := 15
const CAPTION_FONT := 12
## A caption row's height (the running total above a badge).
const CAPTION_ROW := 17.0
## The badge's inset from its card's bottom-right corner.
const INSET := 3.0
const PILL_HEIGHT := 32.0
const BAND_HEIGHT := 30.0
const BAND_MIN_WIDTH := 120.0

var _board: Node
var _session: GameSession
## The open breakdown: its board and which total; null board = closed.
var _open_board: PlayerBoardScript = null
var _open_threat: bool = false
var _items: Array[Control] = []
## The open badges' specs (the last refresh), for in-place updates.
var _specs: Array[Dictionary] = []
var _revealed: int = 0
var _reveal_clock: float = 0.0
var _step: float = STEP
var _linger: float = 0.0
var _scrim: ColorRect
var _pill: PanelContainer
var _bold: FontVariation
var _semibold: FontVariation


func _ready() -> void:
	_board = get_parent()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = BoardZ.TOTAL_BREAKDOWN
	_bold = FontVariation.new()
	_bold.base_font = get_theme_default_font()
	_bold.variation_embolden = 0.9
	_semibold = FontVariation.new()
	_semibold.base_font = get_theme_default_font()
	_semibold.variation_embolden = 0.5
	_scrim = ColorRect.new()
	_scrim.name = "Scrim"
	_scrim.color = SCRIM_COLOR
	_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scrim.visible = false
	add_child(_scrim)
	_pill = _make_pill()
	_session = BoardModule.find_session(self, true)
	if _session:
		_session.match_reset.connect(_on_match_reset)


func _on_match_reset() -> void:
	close()


## Whether a breakdown is showing, and for which board / total.
func is_open() -> bool:
	return _open_board != null


func open_total() -> Dictionary:
	return {"board": _open_board, "threat": _open_threat} if _open_board else {}


## The open badges' specs (shown order); see specs_for.
func badge_specs() -> Array[Dictionary]:
	return _specs.duplicate()


## The open specs' badge Controls (the rage's band), same order.
func badge_controls() -> Array[Control]:
	var out: Array[Control] = []
	for item in _items:
		out.append(item.get_node("Badge") as Control)
	return out


## The running-total / "can't engage" / "to total" / rage caption Labels of
## spec `i` that show (for checks).
func caption_texts(i: int) -> Array[String]:
	var out: Array[String] = []
	if i < 0 or i >= _items.size():
		return out
	for caption_name: String in ["Running", "Caption", "Under"]:
		var label := _items[i].get_node_or_null(caption_name) as Label
		if label and label.visible:
			out.append(label.text)
	return out


## The pill over the open total's label (title, value).
func pill_text() -> String:
	if not _pill.visible:
		return ""
	return "%s %s" % [(_pill.get_node("Row/Title") as Label).text, (_pill.get_node("Row/Value") as Label).text]


func pill_control() -> Control:
	return _pill


func scrim_rect() -> Rect2:
	return _scrim.get_global_rect() if _scrim.visible else Rect2()


func _process(delta: float) -> void:
	var mobile: Node = _board.get("mobile") if _board else null
	if mobile and bool(mobile.get("is_mobile_layout")):
		if _open_board:
			close()
		return
	var target := _hover_target()
	if not target.is_empty():
		_linger = LINGER
		if target["board"] != _open_board or target["threat"] != _open_threat:
			open(target["board"], target["threat"])
	elif _open_board:
		if _badge_hovered():
			_linger = LINGER
		else:
			_linger -= delta
			if _linger <= 0.0:
				close()
	if _open_board:
		_advance_reveal(delta)
		_refresh()


## Opens `board`'s CP (or threat) breakdown, closing any other.
func open(board: PlayerBoardScript, threat: bool) -> void:
	close()
	_open_board = board
	_open_threat = threat
	_revealed = 0
	_reveal_clock = 0.0
	_linger = LINGER
	_scrim.visible = true
	_pill.visible = true
	_refresh()
	var count := _specs.size()
	_step = minf(STEP, REVEAL_MAX / count) if count > 0 else STEP
	if _animations_off():
		_revealed = count
	_apply_reveal()


func close() -> void:
	if _open_board and is_instance_valid(_open_board):
		_open_board.hide_badges_at([])
		_open_board.hide_rage_bonus(false)
	_open_board = null
	for item in _items:
		item.queue_free()
	_items.clear()
	_specs.clear()
	if _scrim:
		_scrim.visible = false
	if _pill:
		_pill.visible = false


func _animations_off() -> bool:
	return GameSettings.animation_speed == GameSettings.AnimationSpeed.OFF


func _hover_target() -> Dictionary:
	var hovered: Control = get_viewport().gui_get_hovered_control()
	var nav: Node = _board.get("nav") if _board else null
	var focused: Control = nav.cursor_control() if nav and nav.has_method("cursor_control") else null
	if hovered == null and focused == null:
		return {}
	for board: Control in _board.player_boards:
		var pb := board as PlayerBoardScript
		if pb == null:
			continue
		for threat: bool in [false, true]:
			var label: Label = pb.threat_label if threat else pb.cp_label
			if label and label.is_visible_in_tree() and (label == hovered or label == focused):
				return {"board": pb, "threat": threat}
	return {}


## While the pad cursor opened this breakdown, its ring goes round the pill
## that now covers the label (GamepadBoardNav.fit_cursor).
func _fit_pad_cursor() -> void:
	var nav: Node = _board.get("nav") if _board else null
	if nav == null or not nav.has_method("fit_cursor") or not is_instance_valid(_open_board):
		return
	var label: Label = _open_board.threat_label if _open_threat else _open_board.cp_label
	if label and nav.cursor_control() == label:
		nav.fit_cursor(_pill.get_global_rect())


func _badge_hovered() -> bool:
	var hovered: Control = get_viewport().gui_get_hovered_control()
	while hovered:
		if hovered in _items:
			return true
		hovered = hovered.get_parent() as Control
	return false


func _advance_reveal(delta: float) -> void:
	if _revealed >= _specs.size():
		return
	_reveal_clock += delta
	while _reveal_clock >= _step and _revealed < _specs.size():
		_reveal_clock -= _step
		_revealed += 1
	_apply_reveal()


func _apply_reveal() -> void:
	for i in range(_items.size()):
		var item := _items[i]
		var show_now := i < _revealed
		if show_now and not item.visible and not _animations_off():
			item.modulate.a = 0.0
			create_tween().tween_property(item, "modulate:a", 1.0, FADE)
		item.visible = show_now


# --- Specs ---------------------------------------------------------------

## The badges of a Total breakdown, in shown order: one per Share that adds
## something, or that does not engage (struck; not when its counter power
## is 0). Each spec:
##   { loc, style (STYLE_*), amount, running (the total after it),
##     show_running (false on the first counted badge and on struck ones),
##     text (the badge's: "+6,000", a struck card's counter power "3,000"),
##     whole (the card's own counter power, for a struck badge's tooltip),
##     rage (the rage count, STYLE_RAGE) }
## Order: the monster, then the rage, then battle zones 1→8 and strategy
## zones 1→3 — strategy first when `strategy_first`; a stable sort, so a
## card's own Share stays before its "+N to your total".
static func specs_for(shares: Array, strategy_first: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var running := 0
	var counted := 0
	for share: Dictionary in ordered(shares, strategy_first):
		var amount := TotalBreakdown.amount(share)
		var struck: bool = not bool(share.get("engages", true))
		var whole := int(share.get("printed", 0)) + int(share.get("modifier", 0))
		# A card whose own counter power is 0 gets no badge of its own,
		# engaging or not (its "+N to your total" still gets one).
		if amount == 0 and (not struck or whole == 0):
			continue
		var loc: Dictionary = share.get("loc", {})
		var style := STYLE_BADGE
		var text := _signed(amount)
		if struck:
			style = STYLE_STRUCK
			text = NumberFormat.thousands(whole)
		elif share.get("kind", "") == TotalBreakdown.KIND_RAGE:
			style = STYLE_RAGE
		elif share.get("kind", "") == TotalBreakdown.KIND_CP_TOTAL \
				and BoardLocation.area_of(loc) == BoardLocation.AREA_ZONE:
			style = STYLE_BONUS
		running += amount
		if not struck:
			counted += 1
		out.append({
			"loc": loc, "style": style, "amount": amount, "running": running,
			"show_running": not struck and counted > 1, "text": text, "whole": whole,
			"rage": roundi(float(amount) / TotalBreakdown.RAGE_THREAT) if style == STYLE_RAGE else 0,
		})
	return out


## `shares` in shown order (see specs_for).
static func ordered(shares: Array, strategy_first: bool) -> Array:
	var keyed: Array = []
	for i in range(shares.size()):
		keyed.append([order_key(shares[i].get("loc", {}), strategy_first), i, shares[i]])
	keyed.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var out: Array = []
	for entry: Array in keyed:
		out.append(entry[2])
	return out


static func order_key(loc: Dictionary, strategy_first: bool) -> int:
	var index := maxi(BoardLocation.index_of(loc), 0)
	match BoardLocation.area_of(loc):
		BoardLocation.AREA_MONSTER:
			return 0
		BoardLocation.AREA_RAGE:
			return 100
		BoardLocation.AREA_ZONE:
			return (300 if strategy_first else 200) + index
		BoardLocation.AREA_STRATEGY:
			return (200 if strategy_first else 300) + index
	return 0


static func _signed(amount: int) -> String:
	return ("+" if amount > 0 else "") + NumberFormat.thousands(amount)


static func strategy_first_setting() -> bool:
	return GameSettings.total_breakdown_order == GameSettings.TotalBreakdownOrder.STRATEGY_FIRST


# --- Badges --------------------------------------------------------------

func _refresh() -> void:
	if not is_instance_valid(_open_board):
		close()
		return
	var shares: Array = _open_board.total_shares(_open_threat)
	var specs := specs_for(shares, strategy_first_setting())
	if specs != _specs:
		# A badge added after the sequence finished shows at once (no replay).
		var done := _revealed >= _specs.size()
		var grew := not _specs.is_empty() and specs.size() > _specs.size() and done
		_specs = specs
		_sync_items()
		if grew:
			_revealed = _specs.size()
		_revealed = mini(_revealed, _specs.size())
		if grew or done:
			for i in range(_revealed):
				_items[i].visible = true
				_items[i].modulate.a = 1.0
		_apply_reveal()
		var locs: Array = []
		var rage := false
		for spec in _specs:
			locs.append(spec["loc"])
			rage = rage or spec["style"] == STYLE_RAGE
		_open_board.hide_badges_at(locs)
		_open_board.hide_rage_bonus(rage)
	_place()


func _color() -> Color:
	return THREAT_COLOR if _open_threat else CP_COLOR


## Rebuilds every item from _specs (a spec's style can change in place).
func _sync_items() -> void:
	while _items.size() > _specs.size():
		_items.pop_back().queue_free()
	for i in range(_specs.size()):
		var want: String = _specs[i]["style"]
		if i < _items.size() and _items[i].get_meta("style", "") != want:
			var old := _items[i]
			_items[i] = _make_item(want)
			_items[i].visible = old.visible
			old.queue_free()
		elif i >= _items.size():
			var item := _make_item(want)
			item.visible = false
			_items.append(item)
		_fill_item(_items[i], _specs[i])


func _make_item(style: String) -> Control:
	var item := Control.new()
	item.name = "Item"
	item.set_meta("style", style)
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(item)
	var badge := PanelContainer.new()
	badge.name = "Badge"
	badge.mouse_filter = Control.MOUSE_FILTER_STOP if style == STYLE_STRUCK else Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(6 if style == STYLE_RAGE else 4)
	box.shadow_color = Color(0, 0, 0, 0.6)
	box.shadow_size = 4
	box.shadow_offset = Vector2(0, 2)
	box.content_margin_left = BADGE_PAD
	box.content_margin_right = BADGE_PAD
	box.content_margin_top = 0
	box.content_margin_bottom = 0
	if style == STYLE_RAGE:
		box.bg_color = BAND_BG
		box.border_color = THREAT_COLOR
		box.set_border_width_all(2)
		box.content_margin_left = 10
		box.content_margin_right = 10
	badge.add_theme_stylebox_override("panel", box)
	item.add_child(badge)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	badge.add_child(row)
	var amount := _label("Amount", BADGE_FONT, _bold)
	amount.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(amount)
	if style == STYLE_RAGE:
		amount.add_theme_font_size_override("font_size", 17)
		row.add_child(_label("RageCount", CAPTION_FONT, _semibold))
	if style == STYLE_STRUCK:
		amount.add_theme_font_size_override("font_size", STRUCK_FONT)
		var strike := ColorRect.new()
		strike.name = "Strike"
		strike.mouse_filter = Control.MOUSE_FILTER_IGNORE
		strike.color = STRUCK_INK
		strike.anchor_right = 1.0
		strike.anchor_top = 0.5
		strike.anchor_bottom = 0.5
		strike.offset_top = 0.0
		strike.offset_bottom = 1.5
		amount.add_child(strike)
	for caption_name: String in ["Running", "Caption", "Under"]:
		var caption := _label(caption_name, CAPTION_FONT, _bold)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		caption.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
		caption.add_theme_constant_override("shadow_offset_x", 0)
		caption.add_theme_constant_override("shadow_offset_y", 1)
		caption.add_theme_constant_override("shadow_outline_size", 4)
		caption.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		caption.add_theme_constant_override("outline_size", 2)
		item.add_child(caption)
	return item


func _label(label_name: String, font_size: int, font: Font) -> Label:
	var label := Label.new()
	label.name = label_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _fill_item(item: Control, spec: Dictionary) -> void:
	var style: String = spec["style"]
	var color := _color()
	var badge := item.get_node("Badge") as PanelContainer
	var box := badge.get_theme_stylebox("panel") as StyleBoxFlat
	var amount := badge.get_node("Row/Amount") as Label
	amount.text = spec["text"]
	match style:
		STYLE_STRUCK:
			box.bg_color = STRUCK_BG
			amount.add_theme_color_override("font_color", STRUCK_INK)
		STYLE_RAGE:
			amount.add_theme_color_override("font_color", THREAT_PILL_INK)
			var count := badge.get_node("Row/RageCount") as Label
			count.text = tr("STR_TB_RAGE_FMT").format({"N": int(spec["rage"])})
			count.add_theme_color_override("font_color", BAND_CAPTION)
		_:
			box.bg_color = color
			amount.add_theme_color_override("font_color", THREAT_INK if _open_threat else BADGE_INK)
	badge.tooltip_text = tr("STR_PB_NO_ENGAGE_TIP").format({"CP": NumberFormat.thousands(int(spec["whole"]))}) \
			if style == STYLE_STRUCK else ""
	var running := item.get_node("Running") as Label
	running.visible = bool(spec["show_running"])
	running.text = "= %s" % NumberFormat.thousands(int(spec["running"]))
	running.add_theme_color_override("font_color", color)
	var caption := item.get_node("Caption") as Label
	caption.visible = style == STYLE_STRUCK
	caption.text = tr("STR_TB_CANT_ENGAGE")
	caption.add_theme_color_override("font_color", CAPTION_GREY)
	var under := item.get_node("Under") as Label
	under.visible = style == STYLE_BONUS
	under.text = tr("STR_TB_TO_TOTAL")
	under.add_theme_color_override("font_color", TO_TOTAL_INK)


## Places the scrim, the pill and every badge: a place's badges stack up
## from its card's bottom-right corner, a bonus at the bottom (its "to
## total" under it), each with a caption row above. Kept in the viewport.
func _place() -> void:
	var inv := get_global_transform().affine_inverse()
	var mat: Rect2 = _open_board.playmat_global_rect()
	_scrim.position = inv * mat.position
	_scrim.size = mat.size
	_place_pill(inv)
	var groups := {}
	var order: Array[String] = []
	for i in range(_specs.size()):
		var key := var_to_str(_specs[i]["loc"])
		if not groups.has(key):
			groups[key] = []
			order.append(key)
		(groups[key] as Array).append(i)
	for key in order:
		var members: Array = groups[key]
		var first: Dictionary = _specs[members[0]]
		var place: Rect2 = _open_board.share_place_rect(first["loc"])
		if first["style"] == STYLE_RAGE:
			_place_rage(_items[members[0]], place, inv)
			continue
		# Bottom-up: the bonus first, then the rest in shown order.
		var stack: Array = []
		for i: int in members:
			if _specs[i]["style"] == STYLE_BONUS:
				stack.push_front(i)
			else:
				stack.append(i)
		var bottom := place.end.y - INSET
		var right := place.end.x - INSET
		for i: int in stack:
			var size_now := _badge_size(_items[i])
			_place_card_item(_items[i], Rect2(Vector2(right - size_now.x, bottom - size_now.y), size_now), inv)
			bottom -= size_now.y + CAPTION_ROW + 1.0


func _badge_size(item: Control) -> Vector2:
	var badge := item.get_node("Badge") as Control
	return badge.get_combined_minimum_size().max(BADGE_SIZE)


func _place_card_item(item: Control, rect: Rect2, inv: Transform2D) -> void:
	var view := get_viewport_rect().size
	rect.position.x = clampf(rect.position.x, 0.0, maxf(0.0, view.x - rect.size.x))
	rect.position.y = clampf(rect.position.y, CAPTION_ROW, maxf(0.0, view.y - rect.size.y - CAPTION_ROW))
	var badge := item.get_node("Badge") as Control
	item.position = Vector2.ZERO
	badge.position = inv * rect.position
	badge.size = rect.size
	for caption_name: String in ["Running", "Caption"]:
		_caption_at(item.get_node(caption_name) as Label, rect.end.x, rect.position.y - CAPTION_ROW, inv)
	_caption_at(item.get_node("Under") as Label, rect.end.x, rect.end.y + 1.0, inv)


## A caption right-aligned to `right`, its top at `top` (canvas coordinates).
func _caption_at(label: Label, right: float, top: float, inv: Transform2D) -> void:
	label.size = label.get_combined_minimum_size()
	label.position = inv * Vector2(right - label.size.x, top)


## The rage band across the stack's middle (kept clear of the label's
## pill), the running total above the band. The stack's own count and
## "(+N)" fade while it shows (PlayerBoard.hide_rage_bonus): the band says both.
func _place_rage(item: Control, stack: Rect2, inv: Transform2D) -> void:
	item.position = Vector2.ZERO
	var badge := item.get_node("Badge") as Control
	var size_now := badge.get_combined_minimum_size().max(Vector2(BAND_MIN_WIDTH, BAND_HEIGHT))
	var view := get_viewport_rect().size
	var pos := stack.get_center() - size_now / 2.0
	var pill := _pill.get_global_rect() if _pill.visible else Rect2()
	if pill.has_area() and Rect2(pos, size_now).intersects(pill):
		pos.y = pill.position.y - size_now.y - 4.0 if pos.y < pill.position.y else pill.end.y + CAPTION_ROW + 4.0
	pos.x = clampf(pos.x, 0.0, maxf(0.0, view.x - size_now.x))
	pos.y = clampf(pos.y, CAPTION_ROW, maxf(0.0, view.y - size_now.y))
	badge.position = inv * pos
	badge.size = size_now
	_caption_at(item.get_node("Running") as Label, pos.x + size_now.x, pos.y - CAPTION_ROW, inv)


# --- Pill ----------------------------------------------------------------

func _make_pill() -> PanelContainer:
	var pill := PanelContainer.new()
	pill.name = "Pill"
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.visible = false
	var box := StyleBoxFlat.new()
	box.set_border_width_all(2)
	box.set_corner_radius_all(8)
	box.shadow_color = Color(0, 0, 0, 0.55)
	box.shadow_size = 9
	box.shadow_offset = Vector2(0, 6)
	box.content_margin_left = 12
	box.content_margin_right = 12
	pill.add_theme_stylebox_override("panel", box)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	pill.add_child(row)
	var title := _label("Title", 14, _semibold)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(title)
	var value := _label("Value", 22, _bold)
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(value)
	add_child(pill)
	return pill


## The pill over the open total's row (its title and value), centred on it.
func _place_pill(inv: Transform2D) -> void:
	var label: Label = _open_board.threat_label if _open_threat else _open_board.cp_label
	if label == null:
		_pill.visible = false
		return
	var color := _color()
	var box := _pill.get_theme_stylebox("panel") as StyleBoxFlat
	box.border_color = color
	box.bg_color = THREAT_PILL_BG if _open_threat else CP_PILL_BG
	var title := _pill.get_node("Row/Title") as Label
	title.text = tr("STR_TB_THREAT_PILL" if _open_threat else "STR_TB_CP_PILL")
	title.add_theme_color_override("font_color", color)
	var value := _pill.get_node("Row/Value") as Label
	value.text = NumberFormat.thousands(TotalBreakdown.sum(_open_board.total_shares(_open_threat)))
	value.add_theme_color_override("font_color", THREAT_PILL_INK if _open_threat else CP_PILL_INK)
	var row := label.get_parent() as Control
	var anchor: Rect2 = row.get_global_rect() if row else label.get_global_rect()
	var size_now := _pill.get_combined_minimum_size().max(Vector2(0.0, PILL_HEIGHT))
	var view := get_viewport_rect().size
	var pos := anchor.get_center() - size_now / 2.0
	pos.x = clampf(pos.x, 0.0, maxf(0.0, view.x - size_now.x))
	pos.y = clampf(pos.y, 0.0, maxf(0.0, view.y - size_now.y))
	_pill.position = inv * pos
	_pill.size = size_now
	_fit_pad_cursor()
	_pill.visible = true
