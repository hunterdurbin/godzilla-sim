class_name LogOutlineOverlay
extends Control

## Outlines on the board for a hovered game-log entry or card chip
## (hunterdurbin/godzilla-sim-issue-tracker#131): the origin dashed, the
## destination (or a card that did not move) solid, a buried card's area
## with a "❰X❱ is in here" badge (rows H1–H3). Its own layer: it never
## touches Slot / Card highlight state, which prompts own, so it works
## while a prompt is open (row H7). It ignores the mouse; the host puts it
## above the board and below its log panel and card preview.
##
## The host sets `players_provider` (the PlayerStates shown: the live board
## or the replay snapshot on screen, row H8) and `rect_provider`
## (location, card?) → global rects (PlayerBoard.log_location_rects plus the
## host's own hand widget), then feeds GameLogView.log_targets_changed to
## `show_targets`.

## The log's accent colours (GameLogRow.KIND_ACCENTS): ability cyan for
## where a card was, move coral for where it is — neither is a prompt's
## blue slot tint or gold card border.
const ORIGIN_COLOR := Color("6fd0ff")
const DEST_COLOR := Color("ef7a5d")
const BADGE_INK := Color("1b1311")
const DEST_WIDTH := 4
const ORIGIN_WIDTH := 2.5
const DASH := 7.0
## How far an outline sits outside its rect; the origin a little further
## out, so an origin and a destination on one rect both show.
const DEST_OUTSET := 3.0
const ORIGIN_OUTSET := 6.0
const CORNER := 6.0
const GLOW := 14
## Rects are kept this far inside the overlay: a hand fanned off screen
## still shows its outline.
const EDGE_MARGIN := 4.0
## The outline settles onto its rect when it appears (it answers a hover).
const SETTLE_TIME := 0.12
const SETTLE_FROM := 9.0

@export var badge_font_size: int = 12

## () -> Array of PlayerState.
var players_provider: Callable = Callable()
## (location: Dictionary, card: bool) -> Array[Rect2] in global coordinates.
var rect_provider: Callable = Callable()

var _targets: Array[Dictionary] = []
var _shown_at: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


func show_targets(next_targets: Array[Dictionary]) -> void:
	var next: Array[Dictionary] = next_targets.duplicate()
	if next == _targets:
		return
	if _targets.is_empty():
		_shown_at = _now()
	_targets = next
	set_process(not _targets.is_empty())
	queue_redraw()


func clear_targets() -> void:
	show_targets([] as Array[Dictionary])


## The rects of `loc` on the PlayerBoard of its side (`boards` by seat):
## the hosts' shared part of `rect_provider`.
static func board_rects(boards: Array, loc: Dictionary, card: bool) -> Array[Rect2]:
	var side := LogPlace.side_of(loc)
	if side < 0 or side >= boards.size() or not is_instance_valid(boards[side]):
		return [] as Array[Rect2]
	var board: Control = boards[side]
	return board.log_location_rects(LogPlace.area_of(loc), LogPlace.index_of(loc), card)


## What is drawn now: one entry per target, LogLocator.resolve plus its
## local `rect` (Rect2() when the location has no widget on screen).
func resolved() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _targets.is_empty():
		return out
	var players: Array = players_provider.call() if players_provider.is_valid() else []
	var to_local := get_global_transform().affine_inverse()
	for t: Dictionary in _targets:
		var r := LogLocator.resolve(t, players)
		var rect := Rect2()
		if rect_provider.is_valid():
			var rects: Array = rect_provider.call(r["loc"], r["mode"] == LogLocator.MODE_CARD)
			for g: Variant in rects:
				if typeof(g) == TYPE_RECT2 and (g as Rect2).has_area():
					rect = to_local * (g as Rect2) if not rect.has_area() else rect.merge(to_local * (g as Rect2))
		if rect.has_area():
			rect = rect.intersection(Rect2(Vector2.ZERO, size).grow(-EDGE_MARGIN - ORIGIN_OUTSET))
		r["rect"] = rect
		out.append(r)
	return out


func _process(_delta: float) -> void:
	queue_redraw() # cards tween and the board re-lays out under a hover


func _draw() -> void:
	var items := resolved()
	var settle := clampf((_now() - _shown_at) / SETTLE_TIME, 0.0, 1.0)
	var extra := SETTLE_FROM * (1.0 - ease(settle, 0.4))
	var alpha := 0.35 + 0.65 * settle
	# Origins under destinations, badges on top.
	for r: Dictionary in items:
		if r["role"] == LogLocator.ROLE_ORIGIN and (r["rect"] as Rect2).has_area():
			_draw_dashed((r["rect"] as Rect2).grow(ORIGIN_OUTSET + extra), Color(ORIGIN_COLOR, alpha))
	for r: Dictionary in items:
		if r["role"] != LogLocator.ROLE_ORIGIN and (r["rect"] as Rect2).has_area():
			_draw_solid((r["rect"] as Rect2).grow(DEST_OUTSET + extra), Color(DEST_COLOR, alpha))
	for r: Dictionary in items:
		if r["mode"] == LogLocator.MODE_BADGE and (r["rect"] as Rect2).has_area():
			_draw_badge(r)


func _draw_solid(rect: Rect2, color: Color) -> void:
	# A dark rim outside the stroke keeps it readable on bright playmats.
	var rim := StyleBoxFlat.new()
	rim.draw_center = false
	rim.set_border_width_all(DEST_WIDTH + 2)
	rim.border_color = Color(0, 0, 0, 0.5 * color.a)
	rim.set_corner_radius_all(int(CORNER) + 1)
	rim.anti_aliasing = true
	draw_style_box(rim, rect.grow(1.0))
	var box := StyleBoxFlat.new()
	box.draw_center = false
	box.set_border_width_all(DEST_WIDTH)
	box.border_color = color
	box.set_corner_radius_all(int(CORNER))
	box.shadow_color = Color(color, 0.6 * color.a)
	box.shadow_size = GLOW
	box.anti_aliasing = true
	draw_style_box(box, rect)


func _draw_dashed(rect: Rect2, color: Color) -> void:
	# A dark hairline under the dashes keeps them readable on light art.
	var under := Color(0, 0, 0, 0.45 * color.a)
	var corners: Array[Vector2] = [rect.position, Vector2(rect.end.x, rect.position.y), rect.end,
			Vector2(rect.position.x, rect.end.y), rect.position]
	for i in range(4):
		draw_line(corners[i], corners[i + 1], under, ORIGIN_WIDTH + 2.0)
	for i in range(4):
		draw_dashed_line(corners[i], corners[i + 1], color, ORIGIN_WIDTH, DASH, true, true)


func _draw_badge(r: Dictionary) -> void:
	var font := get_theme_default_font()
	if font == null:
		return
	var text := String(TranslationServer.translate("STR_LOG_OUTLINE_IN_HERE_FMT")) \
			.replace("{CARD}", GameLog.card_label(str(r["id"])))
	var color := ORIGIN_COLOR if r["role"] == LogLocator.ROLE_ORIGIN else DEST_COLOR
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, badge_font_size)
	var pad := Vector2(8, 3)
	var pill_size := text_size + pad * 2.0
	var rect: Rect2 = r["rect"]
	# Straddles the outline's top edge, kept on screen.
	var pos := Vector2(rect.get_center().x - pill_size.x * 0.5, rect.position.y - DEST_OUTSET - pill_size.y * 0.6)
	pos.x = clampf(pos.x, 2.0, maxf(2.0, size.x - pill_size.x - 2.0))
	pos.y = clampf(pos.y, 2.0, maxf(2.0, size.y - pill_size.y - 2.0))
	var pill := StyleBoxFlat.new()
	pill.bg_color = color
	pill.set_corner_radius_all(int(pill_size.y * 0.5))
	pill.shadow_color = Color(0, 0, 0, 0.5)
	pill.shadow_size = 4
	pill.anti_aliasing = true
	draw_style_box(pill, Rect2(pos, pill_size))
	draw_string(font, pos + Vector2(pad.x, pad.y + font.get_ascent(badge_font_size)), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, badge_font_size, BADGE_INK)


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
