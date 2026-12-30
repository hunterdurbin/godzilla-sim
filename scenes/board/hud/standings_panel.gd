class_name StandingsPanel
extends PanelContainer

## The All Together standings (hunterdurbin/godzilla-sim-issue-tracker#233;
## shared with the replay viewer, hunterdurbin/godzilla-sim-issue-tracker#346
## Q294): a title and one row per seat in seat order (clockwise: the turn
## order) — ▶ the turn seat (* the first player), the seat's name, the
## counter opponent's "VS" in a counter phase (AT-5.4.1) and its counter
## points out of the 10 that win (AT-3.2.1); an isolated seat dimmed
## (AT-5.4.2). It only draws: each caller feeds it its own entries
## (TurnTrackerModule from MatchView, the replay viewer from
## ReplaySeats.standings) and greys its own boards.

const WIDTH := 210.0
const FONT := 12
const SMALL_FONT := 10
const ACTIVE_COLOR := Color(1.0, 0.9, 0.3, 1.0)
const NAME_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const DIM_NAME_COLOR := Color(0.6, 0.6, 0.7, 1.0)
const ISOLATED_NAME_COLOR := Color(0.4, 0.4, 0.45, 1.0)
const COUNTER_OPPONENT_COLOR := Color(1.0, 0.45, 0.35, 1.0)


## One seat's row.
class Row extends RefCounted:
	var marker: Label
	var seat_name: Label
	var tag: Label
	var points: Label

## The rows by seat (`build`).
var rows: Array[Row] = []


## The panel's style and a row for each of `seats` seats, empty until
## `show_standings`.
func build(seats: int) -> void:
	name = "TableStandings"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(WIDTH, 0.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.05, 0.07, 0.8)
	style.border_color = Color(0.35, 0.35, 0.45, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 1)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	var title := _label("STR_GB_COUNTER_POINTS_TITLE", SMALL_FONT, DIM_NAME_COLOR)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	column.add_child(title)
	rows.clear()
	for _seat in range(seats):
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_theme_constant_override("separation", 4)
		var row := Row.new()
		row.marker = _label("", FONT, ACTIVE_COLOR)
		row.marker.custom_minimum_size.x = 12.0
		row.seat_name = _label("", FONT, NAME_COLOR)
		row.seat_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.seat_name.clip_text = true
		row.seat_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.tag = _label("STR_GB_COUNTER_OPPONENT_TAG", SMALL_FONT, COUNTER_OPPONENT_COLOR)
		row.tag.visible = false
		row.points = _label("", FONT, NAME_COLOR)
		row.points.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.points.custom_minimum_size.x = 44.0
		for part: Label in [row.marker, row.seat_name, row.tag, row.points]:
			line.add_child(part)
		column.add_child(line)
		rows.append(row)


## Draw `entries`, one per seat: {seat, name, points, turn, first,
## counter_opponent, isolated} (ReplaySeats.standings' shape). A seat past
## the rows is skipped.
func show_standings(entries: Array[Dictionary]) -> void:
	for entry: Dictionary in entries:
		var seat := int(entry.get("seat", -1))
		if seat < 0 or seat >= rows.size():
			continue
		var row := rows[seat]
		var turn := bool(entry.get("turn", false))
		var isolated := bool(entry.get("isolated", false))
		row.marker.text = "▶" if turn else ("*" if bool(entry.get("first", false)) else "")
		row.seat_name.text = str(entry.get("name", ""))
		row.seat_name.add_theme_color_override("font_color", NAME_COLOR if turn
				else ISOLATED_NAME_COLOR if isolated else DIM_NAME_COLOR)
		row.tag.visible = bool(entry.get("counter_opponent", false))
		row.points.text = tr("STR_GB_COUNTER_POINTS_FMT") \
				.replace("{N}", str(int(entry.get("points", 0)))) \
				.replace("{GOAL}", str(CounterResolver.COUNTER_POINTS_TO_WIN))
		row.points.add_theme_color_override("font_color", ISOLATED_NAME_COLOR if isolated else NAME_COLOR)


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
