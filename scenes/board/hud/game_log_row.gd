class_name GameLogRow
extends MarginContainer

## One row of the GameLogView: a log entry (indent rails, kind icon, text
## with card chips, optional `from` caption and depth badge), a turn
## banner or a phase divider (hunterdurbin/godzilla-sim-issue-tracker#123
## rows 11–15). Built in code by GameLogView; the decoration is drawn in
## `_draw` so a row is one text node plus a caption.

signal chip_hovered(card_id: String)
signal chip_unhovered
signal link_clicked(meta: String)
## A chip's own hover / tap, by its meta (the view turns it into outline
## targets, hunterdurbin/godzilla-sim-issue-tracker#131).
signal chip_meta_hovered(meta: String)
signal chip_meta_clicked(meta: String)

enum Mode { ENTRY, BANNER, DIVIDER }

## Indent per level, the gutter before level 0 and the kind-icon slot.
const STEP := 11.0
const GUTTER := 5.0
const ICON_SLOT := 17.0
const ICON_SIZE := 11.0
const BANNER_HEIGHT := 24.0
const DIVIDER_HEIGHT := 18.0
## Right margin a depth badge reserves.
const BADGE_WIDTH := 26

const INK := Color("d8dce6")
const DIM := Color("8a90a3")
const RAIL := Color(1, 1, 1, 0.13)
const FOCUS_BG := Color(1, 1, 1, 0.07)
const FOCUS_EDGE := Color("f2c94c")
const CHAT_BG := Color(0.9, 0.82, 0.47, 0.06)
const CHIP_NUMBER := Color("7f8aa8")
const CHIP_NAME := Color("a8cbff")
const CHIP_FOCUS := Color("f2c94c")
const CHIP_HIDDEN_INK := Color("6c7284")
## `[url=<meta>]` of a card the viewer saw only as hidden information
## (hunterdurbin/godzilla-sim-issue-tracker#123 row 18): a dimmed chip with an eye-slash icon.
const HIDDEN_META_PREFIX := GameLog.HIDDEN_META_PREFIX
const HIDDEN_ICON := "res://assets/ui/log_kinds/hidden.svg"
## The bent arrow before a `from` caption and a depth badge's number.
const NESTED_ICON: Texture2D = preload("res://assets/ui/log_kinds/nested.svg")

const KIND_ACCENTS: Dictionary[GameLog.Kind, Color] = {
	GameLog.Kind.ACTION: Color("f2b84b"),
	GameLog.Kind.ABILITY: Color("6fd0ff"),
	GameLog.Kind.MOVE: Color("ef7a5d"),
	GameLog.Kind.DRAW_SEARCH: Color("86cf86"),
	GameLog.Kind.RAGE: Color("ff5a57"),
	GameLog.Kind.LOOK_REVEAL: Color("b998ff"),
	GameLog.Kind.RULE_ACTION: Color("aab2c5"),
	GameLog.Kind.TURN_PHASE: Color("e6d279"),
	GameLog.Kind.SYSTEM: Color("7d8396"),
	GameLog.Kind.CHAT: Color("e6d279"),
	GameLog.Kind.SHUFFLE: Color("5fd3bc"),
}
const KIND_ICONS: Dictionary[GameLog.Kind, String] = {
	GameLog.Kind.ACTION: "res://assets/ui/log_kinds/action.svg",
	GameLog.Kind.ABILITY: "res://assets/ui/log_kinds/ability.svg",
	GameLog.Kind.MOVE: "res://assets/ui/log_kinds/move.svg",
	GameLog.Kind.DRAW_SEARCH: "res://assets/ui/log_kinds/draw_search.svg",
	GameLog.Kind.RAGE: "res://assets/ui/log_kinds/rage.svg",
	GameLog.Kind.LOOK_REVEAL: "res://assets/ui/log_kinds/look_reveal.svg",
	GameLog.Kind.RULE_ACTION: "res://assets/ui/log_kinds/rule_action.svg",
	GameLog.Kind.TURN_PHASE: "res://assets/ui/log_kinds/turn_phase.svg",
	GameLog.Kind.SYSTEM: "res://assets/ui/log_kinds/system.svg",
	GameLog.Kind.CHAT: "res://assets/ui/log_kinds/chat.svg",
	GameLog.Kind.SHUFFLE: "res://assets/ui/log_kinds/shuffle.svg",
}
## Banner accents: the viewer's turn, the other seat's (replays: seat 0 / 1).
const BANNER_MINE := Color("e6d279")
const BANNER_THEIRS := Color("6fb3e0")

const _CHIP_PATTERN := "\\[url=([^\\]]+)\\]‹(.*?)›\\[/url\\]"

static var _chip_re: RegEx

var mode: Mode = Mode.ENTRY
var kind: GameLog.Kind = GameLog.Kind.SYSTEM
var depth: int = 0
var indent: int = 0
## Pad focus (GamepadBoardNav LB on the log panel).
var focused: bool = false
## The log token behind an entry row ({} for a String line, a banner or a
## divider): its places give the hover outline (LogLocator).
var token: Dictionary = {}

var _font_size: int = 12
var _accent: Color = INK
var _icon: Texture2D
var _title: String = ""
var _text: RichTextLabel
var _caption: Label
## Rendered BBCode before chips are styled, and the chips' card metas.
var _bbcode: String = ""
var _chip_metas: Array[String] = []
var _focused_chip: int = -1


static func _regex(pattern: String) -> RegEx:
	var re := RegEx.new()
	re.compile(pattern)
	return re


## A log entry row. `bbcode` is GameLog.render output; `caption` the
## `from` text ("" for none).
func setup_entry(layout_row: GameLogLayout.Row, entry_kind: GameLog.Kind, bbcode: String,
		caption: String, font_size: int) -> void:
	mode = Mode.ENTRY
	kind = entry_kind
	depth = layout_row.depth
	indent = layout_row.indent
	_font_size = font_size
	token = layout_row.entry if typeof(layout_row.entry) == TYPE_DICTIONARY else {}
	_accent = KIND_ACCENTS.get(kind, INK)
	_icon = load(KIND_ICONS[kind]) as Texture2D
	_bbcode = bbcode
	mouse_filter = Control.MOUSE_FILTER_PASS
	var left := GUTTER + indent * STEP + ICON_SLOT
	add_theme_constant_override("margin_left", int(left))
	add_theme_constant_override("margin_right", 4 + (BADGE_WIDTH if layout_row.shows_depth_badge() else 0))
	add_theme_constant_override("margin_top", 2)
	add_theme_constant_override("margin_bottom", 2)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(box)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.meta_underlined = false
	_text.mouse_filter = Control.MOUSE_FILTER_PASS
	_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text.add_theme_font_size_override("normal_font_size", font_size)
	_text.add_theme_font_size_override("bold_font_size", font_size)
	_text.add_theme_color_override("default_color", INK)
	_text.meta_hover_started.connect(_on_meta_hover_started)
	_text.meta_hover_ended.connect(_on_meta_hover_ended)
	_text.meta_clicked.connect(_on_meta_clicked)
	box.add_child(_text)
	if not caption.is_empty():
		_caption = Label.new()
		_caption.text = caption
		_caption.clip_text = true
		_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_caption.add_theme_font_size_override("font_size", maxi(8, font_size - 2))
		_caption.add_theme_color_override("font_color", DIM)
		_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var arrow := TextureRect.new()
		arrow.texture = NESTED_ICON
		arrow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		arrow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		arrow.custom_minimum_size.x = maxi(8, font_size - 2)
		arrow.modulate = DIM
		arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 3)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(arrow)
		line.add_child(_caption)
		box.add_child(line)
	_render_text()


## The turn banner ("Turn 5 · You"), full width (hunterdurbin/godzilla-sim-issue-tracker#123 row 13).
func setup_banner(title: String, mine: bool, font_size: int) -> void:
	mode = Mode.BANNER
	kind = GameLog.Kind.TURN_PHASE
	_title = title
	_font_size = font_size + 1
	_accent = BANNER_MINE if mine else BANNER_THEIRS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.y = BANNER_HEIGHT
	add_theme_constant_override("margin_top", 6)


## A phase divider ("Main Phase"), only for phases where something happened.
func setup_divider(title: String, font_size: int) -> void:
	mode = Mode.DIVIDER
	kind = GameLog.Kind.TURN_PHASE
	_title = title
	_font_size = maxi(8, font_size - 2)
	_accent = KIND_ACCENTS[GameLog.Kind.TURN_PHASE]
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.y = DIVIDER_HEIGHT


## Card metas of this row's chips, in reading order.
func chip_metas() -> Array[String]:
	return _chip_metas


## The card id behind chip `index` ("" when out of range).
func chip_card_id(index: int) -> String:
	if index < 0 or index >= _chip_metas.size():
		return ""
	return card_number_of(_chip_metas[index])


## The board outline for the whole row (LogLocator.row_targets; row H4).
func row_targets() -> Array[Dictionary]:
	if token.is_empty():
		return [] as Array[Dictionary]
	return LogLocator.row_targets(token)


## The board outline for the chip with `meta` (LogLocator.chip_targets).
func chip_targets(meta: String) -> Array[Dictionary]:
	if token.is_empty():
		return [] as Array[Dictionary]
	return LogLocator.chip_targets(token, meta.trim_prefix(HIDDEN_META_PREFIX))


## The board outline for chip `index` (pad focus).
func chip_targets_at(index: int) -> Array[Dictionary]:
	if index < 0 or index >= _chip_metas.size():
		return [] as Array[Dictionary]
	return chip_targets(_chip_metas[index])


func set_focused(on: bool, chip: int = -1) -> void:
	if on == focused and chip == _focused_chip:
		return
	focused = on
	var restyle := chip != _focused_chip
	_focused_chip = chip if on else -1
	if restyle and _text:
		_render_text()
	queue_redraw()


## The text as plain lines (tests, scenario log_tail).
func plain_text() -> String:
	if mode != Mode.ENTRY:
		return _title
	var out := GameLog.to_plain_text(_bbcode)
	if _caption:
		out += "  " + GameLog.FROM_MARK + _caption.text
	return out


func _render_text() -> void:
	_text.text = ""
	_text.append_text(_styled(_bbcode))


## The row's BBCode with card links as chips (set number + name,
## hunterdurbin/godzilla-sim-issue-tracker#123 row 15).
func _styled(bbcode: String) -> String:
	if _chip_re == null:
		_chip_re = _regex(_CHIP_PATTERN)
	var out := ""
	var last := 0
	_chip_metas.clear()
	for m in _chip_re.search_all(bbcode):
		out += bbcode.substr(last, m.get_start() - last)
		out += _chip(m.get_string(1), m.get_string(2), _chip_metas.size() == _focused_chip)
		_chip_metas.append(m.get_string(1))
		last = m.get_end()
	out += bbcode.substr(last)
	return out


## A card chip: the set number small and dim, the name bright. Drawn as
## styled text, not a [bgcolor] box — RichTextLabel misplaces bgcolor
## spans on wrapped lines (Godot 4.6).
func _chip(meta: String, label: String, is_focused: bool) -> String:
	var is_hidden := meta.begins_with(HIDDEN_META_PREFIX)
	var number_ink := CHIP_FOCUS if is_focused else (CHIP_HIDDEN_INK if is_hidden else CHIP_NUMBER)
	var name_ink := CHIP_FOCUS if is_focused else (CHIP_HIDDEN_INK if is_hidden else CHIP_NAME)
	var small := maxi(7, _font_size - 3)
	var eye := "[img=%d]%s[/img]" % [small + 2, HIDDEN_ICON] if is_hidden else ""
	var name_part := "[color=#%s]%s[/color]" % [name_ink.to_html(false), label]
	if is_focused:
		name_part = "[u]%s[/u]" % name_part
	return "[url=%s]%s[color=#%s][font_size=%d]%s[/font_size][/color] %s[/url]" % [
		meta, eye, number_ink.to_html(false), small, card_number_of(meta), name_part]


## The card number behind a chip meta (its instance id, maybe hidden:).
static func card_number_of(meta: String) -> String:
	return GameLog.card_number(meta.trim_prefix(HIDDEN_META_PREFIX))


func _on_meta_hover_started(meta: Variant) -> void:
	var m := str(meta)
	if m in _chip_metas:
		chip_hovered.emit(card_number_of(m))
		chip_meta_hovered.emit(m)


func _on_meta_hover_ended(meta: Variant) -> void:
	if str(meta) in _chip_metas:
		chip_unhovered.emit()


func _on_meta_clicked(meta: Variant) -> void:
	var m := str(meta)
	if m in _chip_metas:
		chip_meta_clicked.emit(m)
	link_clicked.emit(m)


func _draw() -> void:
	var font := get_theme_default_font()
	match mode:
		Mode.BANNER:
			_draw_banner(font)
		Mode.DIVIDER:
			_draw_divider(font)
		_:
			_draw_entry(font)


func _draw_entry(font: Font) -> void:
	if focused:
		draw_rect(Rect2(Vector2.ZERO, size), FOCUS_BG)
		draw_rect(Rect2(0, 0, 2, size.y), FOCUS_EDGE)
	elif kind == GameLog.Kind.CHAT:
		draw_rect(Rect2(Vector2.ZERO, size), CHAT_BG)
	# One rail per level, joined row to row so a cause's lines hang together.
	for level in range(indent):
		var x := GUTTER + level * STEP + ICON_SIZE * 0.5
		draw_line(Vector2(x, 0), Vector2(x, size.y), RAIL, 1.0)
	if kind == GameLog.Kind.CHAT:
		draw_rect(Rect2(GUTTER + ICON_SIZE * 0.5 - 1.0, 2, 2, size.y - 4), _accent)
	var line_h := font.get_height(_font_size)
	var icon_pos := Vector2(GUTTER + indent * STEP, 2 + (line_h - ICON_SIZE) * 0.5)
	if _icon and kind != GameLog.Kind.CHAT:
		draw_texture_rect(_icon, Rect2(icon_pos, Vector2(ICON_SIZE, ICON_SIZE)), false, _accent)
	if depth > GameLogLayout.MAX_INDENT:
		var small := maxi(7, _font_size - 3)
		var w := float(BADGE_WIDTH) - 2.0
		var r := Rect2(size.x - w - 2.0, 3, w, font.get_height(small) + 1)
		draw_style_box(_pill(Color(1, 1, 1, 0.1)), r)
		var number := str(depth)
		var arrow_size := float(small)
		var number_w := font.get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
		var x := r.position.x + (w - arrow_size - number_w) * 0.5
		draw_texture_rect(NESTED_ICON, Rect2(x, r.position.y + (r.size.y - arrow_size) * 0.5,
				arrow_size, arrow_size), false, DIM)
		draw_string(font, Vector2(x + arrow_size, r.position.y + font.get_ascent(small) + 0.5), number,
				HORIZONTAL_ALIGNMENT_LEFT, -1, small, DIM)


func _draw_banner(font: Font) -> void:
	var top := 6.0
	var r := Rect2(0, top, size.x, size.y - top)
	draw_rect(r, Color(_accent, 0.12))
	draw_rect(Rect2(0, top, 4, r.size.y), _accent)
	draw_line(Vector2(0, top), Vector2(size.x, top), Color(_accent, 0.45), 1.0)
	var baseline := top + (r.size.y - font.get_height(_font_size)) * 0.5 + font.get_ascent(_font_size)
	draw_string(font, Vector2(GUTTER + 7, baseline), _title, HORIZONTAL_ALIGNMENT_LEFT,
			size.x - GUTTER - 11, _font_size, _accent)
	# A faux-bold second pass: the theme ships one weight.
	draw_string(font, Vector2(GUTTER + 7.6, baseline), _title, HORIZONTAL_ALIGNMENT_LEFT,
			size.x - GUTTER - 11, _font_size, _accent)


func _draw_divider(font: Font) -> void:
	var mid := size.y * 0.5 + 1.0
	var text_w := font.get_string_size(_title, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size).x
	var x0 := GUTTER + ICON_SIZE * 0.5
	var lead := 10.0
	var ink := Color(_accent, 0.75)
	draw_line(Vector2(x0, mid), Vector2(x0 + lead, mid), Color(_accent, 0.35), 1.0)
	var baseline := mid - font.get_height(_font_size) * 0.5 + font.get_ascent(_font_size)
	draw_string(font, Vector2(x0 + lead + 5, baseline), _title, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size, ink)
	var tail := x0 + lead + 10 + text_w
	if tail < size.x - 4:
		draw_line(Vector2(tail, mid), Vector2(size.x - 4, mid), Color(_accent, 0.2), 1.0)


static func _pill(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(6)
	return box
