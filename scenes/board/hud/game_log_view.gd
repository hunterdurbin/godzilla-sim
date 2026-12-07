class_name GameLogView
extends Control

## The game log, one row per entry (hunterdurbin/godzilla-sim-issue-tracker#123
## row 11): the board's LogPanel (and with it the mobile tray) and the
## ReplayViewer host one each. GameLogLayout decides depth, `⤷ from`
## captions and phase-divider visibility; GameLogRow draws a row.
##
## - Rows nest under their cause with drawn rails; indentation stops at 4
##   levels and deeper rows show a depth badge.
## - Turn banners ("Turn 5 · You"), phase dividers only once their phase has
##   an entry, chat at depth 0 (rows 9, 13).
## - `viewer_seat` reads "You" (row 10); replays leave it at GameLog.NO_VIEWER.
## - Cards that moved hidden → hidden show as a count (row 16); a replay sets
##   `names_hidden` and shows them as dimmed hidden chips (row 18).
## - Card chips preview on hover and on pad focus; no click action (row 15).
##   Other links (the reshuffle snapshot) arrive as `link_clicked`.
## - Auto-scroll stays pinned only while at the bottom; scrolled up, a
##   "latest" pill jumps back (row 14).

signal card_hovered(card_id: String)
signal card_unhovered
signal link_clicked(meta: String)

## Below this many pixels from the end the view counts as at the bottom.
const PIN_SLACK := 4.0

@export var font_size: int = 12

## The seat that reads "You"; GameLog.NO_VIEWER names both players.
var viewer_seat: int = GameLog.NO_VIEWER
## A replay: name hidden cards as hidden chips instead of counting them.
var names_hidden: bool = false
## Turns a legacy String entry into BBCode (the board translates STR keys;
## pass the same to GameLog.render_plain_lines); unset, it shows as-is.
var string_resolver: Callable = Callable()

var _layout := GameLogLayout.new()
var _entries: Array = []
var _rows: Array[GameLogRow] = []
var _pinned := true
## Pad focus: row index (-1 none) and chip within it.
var _pad_row := -1
var _pad_chip := -1

@onready var _scroll: ScrollContainer = $Scroll
@onready var _list: VBoxContainer = $Scroll/Rows
@onready var _latest: Button = $LatestPill


func _ready() -> void:
	var bar := _scroll.get_v_scroll_bar()
	bar.changed.connect(_on_scroll_range_changed)
	bar.value_changed.connect(_on_scroll_value_changed)
	_latest.text = tr("STR_LOG_LATEST")
	_latest.visible = false
	_latest.pressed.connect(scroll_to_latest)
	_latest.add_theme_stylebox_override("normal", _pill_style(Color("2a3146f0")))
	_latest.add_theme_stylebox_override("hover", _pill_style(Color("3a4360f0")))
	_latest.add_theme_stylebox_override("pressed", _pill_style(Color("3a4360f0")))
	_latest.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_latest.add_theme_color_override("font_color", GameLogRow.FOCUS_EDGE)
	_latest.add_theme_color_override("font_hover_color", GameLogRow.FOCUS_EDGE)
	_latest.add_theme_font_size_override("font_size", maxi(9, font_size - 1))
	_latest.focus_mode = Control.FOCUS_NONE


# --- Entries -----------------------------------------------------------------

func append(entry: Variant) -> void:
	_entries.append(entry)
	for row in _layout.add(entry):
		_add_row(row)


func append_all(entries: Array) -> void:
	for entry: Variant in entries:
		append(entry)


func clear() -> void:
	_entries.clear()
	_layout = GameLogLayout.new()
	for row in _rows:
		row.queue_free()
	_rows.clear()
	_pad_row = -1
	_pad_chip = -1
	_pinned = true
	_latest.visible = false
	card_unhovered.emit()


## Entries added (shown or held back).
func entry_count() -> int:
	return _entries.size()


## The shown rows as plain text, one per row (scenario log_tail, tests).
func plain_lines() -> PackedStringArray:
	var out := PackedStringArray()
	for row in _rows:
		out.append(row.plain_text())
	return out


func _add_row(layout_row: GameLogLayout.Row) -> void:
	var row := GameLogRow.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var entry: Variant = layout_row.entry
	if typeof(entry) != TYPE_DICTIONARY:
		var text := str(entry)
		if string_resolver.is_valid():
			text = str(string_resolver.call(text))
		row.setup_entry(layout_row, GameLog.Kind.SYSTEM, text, "", font_size)
	else:
		var token: Dictionary = entry
		match str(token.get("type", "")):
			"turn_start":
				var seat := int(token.get("player_id", 0))
				# Replays: seat 0 takes the "mine" accent.
				var mine := GameLog.is_viewer(seat, viewer_seat if viewer_seat != GameLog.NO_VIEWER else 0)
				row.setup_banner(GameLog.turn_banner_text(token, viewer_seat), mine, font_size)
			"phase_start":
				row.setup_divider(CardEnums.phase_to_string(int(token.get("phase", -1)) as CardEnums.GamePhase),
						font_size)
			"turn_end":
				row.setup_divider(GameLog.render_plain(token, viewer_seat), font_size)
			_:
				var kind := GameLog.kind_of(token)
				var bbcode := GameLog.render(token, viewer_seat, names_hidden)
				if kind == GameLog.Kind.ABILITY:
					bbcode = bbcode.trim_prefix("✦ ") # the kind icon is the ✦
				var caption := "" if layout_row.from_entry.is_empty() \
						else GameLog.from_caption(layout_row.from_entry, viewer_seat, names_hidden)
				row.setup_entry(layout_row, kind, bbcode, caption, font_size)
	row.chip_hovered.connect(func(card_id: String) -> void: card_hovered.emit(card_id))
	row.chip_unhovered.connect(func() -> void: card_unhovered.emit())
	row.link_clicked.connect(func(meta: String) -> void: link_clicked.emit(meta))
	_list.add_child(row)
	_rows.append(row)


# --- Scrolling ---------------------------------------------------------------

## Scroll by `pixels` (negative = up), clamped like the wheel.
func scroll_by(pixels: float) -> void:
	_scroll.get_v_scroll_bar().value += pixels


func line_height() -> float:
	var font := get_theme_default_font()
	return font.get_height(font_size) + 4.0 if font else 20.0


func scroll_to_latest() -> void:
	_pinned = true
	var bar := _scroll.get_v_scroll_bar()
	bar.value = bar.max_value
	_latest.visible = false


func _on_scroll_range_changed() -> void:
	if _pinned:
		var bar := _scroll.get_v_scroll_bar()
		bar.value = bar.max_value
	_update_latest()


func _on_scroll_value_changed(_value: float) -> void:
	_pinned = _at_bottom()
	_update_latest()


func _at_bottom() -> bool:
	var bar := _scroll.get_v_scroll_bar()
	return bar.value + bar.page >= bar.max_value - PIN_SLACK


func _update_latest() -> void:
	_latest.visible = not _pinned and not _at_bottom()


static func _pill_style(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(10)
	box.border_color = Color(GameLogRow.FOCUS_EDGE, 0.5)
	box.set_border_width_all(1)
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 2
	box.content_margin_bottom = 3
	return box


# --- Pad focus (GamepadBoardNav: LB on the log panel) ------------------------

## Step the focused row by `delta` (up = -1). The first step lands on the
## newest row. Rows are the focus stops; the row's first chip previews.
func pad_step_row(delta: int) -> void:
	var stops := _focus_stops()
	if stops.is_empty():
		return
	var at := stops.find(_pad_row)
	if at == -1:
		at = stops.size() - 1
	else:
		at = clampi(at + delta, 0, stops.size() - 1)
	_set_pad_focus(stops[at], 0 if not _rows[stops[at]].chip_metas().is_empty() else -1)


## Step between the focused row's chips; false at either end (the caller
## leaves the panel or ignores the press).
func pad_step_chip(delta: int) -> bool:
	if _pad_row < 0:
		return false
	var count := _rows[_pad_row].chip_metas().size()
	var next := _pad_chip + delta
	if count < 2 or next < 0 or next >= count:
		return false
	_set_pad_focus(_pad_row, next)
	return true


## The card id the pad focus is on ("" for none).
func pad_card_id() -> String:
	if _pad_row < 0 or _pad_row >= _rows.size():
		return ""
	return _rows[_pad_row].chip_card_id(_pad_chip)


func has_pad_focus() -> bool:
	return _pad_row >= 0


func pad_clear() -> void:
	if _pad_row >= 0 and _pad_row < _rows.size():
		_rows[_pad_row].set_focused(false)
	_pad_row = -1
	_pad_chip = -1


## The focused row (null for none). The cursor ring stays on the panel; the
## row draws its own focus edge.
func pad_focus_control() -> Control:
	return _rows[_pad_row] if _pad_row >= 0 and _pad_row < _rows.size() else null


## Rows the pad focus can land on (entry rows; not banners or dividers).
func focus_stop_count() -> int:
	return _focus_stops().size()


func _focus_stops() -> Array[int]:
	var out: Array[int] = []
	for i in range(_rows.size()):
		if _rows[i].mode == GameLogRow.Mode.ENTRY:
			out.append(i)
	return out


func _set_pad_focus(row_index: int, chip: int) -> void:
	if _pad_row >= 0 and _pad_row < _rows.size() and _pad_row != row_index:
		_rows[_pad_row].set_focused(false)
	_pad_row = row_index
	_pad_chip = chip
	var row := _rows[row_index]
	row.set_focused(true, chip)
	_scroll.ensure_control_visible(row) # value_changed re-pins / unpins
	_update_latest()
