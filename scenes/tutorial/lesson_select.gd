class_name LessonSelect
extends Node

## The tutorial's lesson-select screen (hunterdurbin/godzilla-sim-issue-tracker#159;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 9, 10, 12, 22, 23;
## GLOSSARY § Learning), opened by the main menu's Tutorial button. Lists
## every lesson of the course (`LessonCourse.LESSONS`) in the recommended
## order, all open (row 10), each with its saved completion checkmark
## (LessonProgress, row 9). A lesson whose file has not landed yet is listed
## as "Coming soon" and disabled.
##
## It hosts the lesson it starts: a LessonScene child over the hidden
## screen, so it routes the lesson's ends itself (scenes/tutorial/README.md
## § Starting a lesson). Completion (`LessonRunner.completed`) records the
## checkmark; Lesson complete's Continue starts the next available lesson
## (absent on the last), Lessons and Exit come back here with the focus on
## that lesson. Exit records nothing (row 23).
##
## Controller: a focus context over an explicit mesh (rows column-major in
## COLUMNS columns, Back below); A starts, B = Back to the main menu.

const SCENE_PATH := "res://scenes/tutorial/LessonSelect.tscn"
const MAIN_MENU := "res://scenes/menus/MainMenu.tscn"
const LESSON_SCENE := preload("res://scenes/tutorial/LessonScene.tscn")
const COLUMNS := 2
## Row metrics, desktop and mobile (bigger touch targets; the list scrolls).
const ROW_METRICS := {
	false: {"height": 50.0, "number_width": 96.0, "number_font": 16, "title_font": 19, "status_font": 15},
	true: {"height": 76.0, "number_width": 110.0, "number_font": 20, "title_font": 24, "status_font": 18},
}
const GOLD := Color(0.95, 0.75, 0.25)
const DONE_GREEN := Color(0.45, 0.85, 0.45)
const MUTED := Color(0.6, 0.6, 0.6)

## The course shown, in order. A test may replace it before `_ready`.
var lessons: Array[Dictionary] = LessonCourse.LESSONS
## Where checkmarks are read and saved. Null before `_ready` = the
## player's store (`LessonProgress.DEFAULT_PATH`).
var progress: LessonProgress
## One button per lesson, in course order.
var rows: Array[Button] = []
## The lesson being played, or null on the list.
var lesson_scene: LessonScene

var _checks: Array[Control] = []
var _statuses: Array[Label] = []
## The row of the lesson last started: focus returns there.
var _last_index: int = -1
var _hint_row: OverlayHintRow

@onready var screen: Control = $Screen
@onready var back_button: Button = $Screen/Margin/VBox/Footer/BackButton
@onready var _columns: HBoxContainer = $Screen/Margin/VBox/Scroll/Columns


func _ready() -> void:
	if progress == null:
		progress = LessonProgress.new()
	back_button.pressed.connect(_on_back_pressed)
	_build_rows()
	_wire_pad_mesh()
	_build_hint_row()
	GamepadHelper.push_focus_context(self, _focus_target)


func _exit_tree() -> void:
	GamepadHelper.pop_focus_context(self)


## True when row `index` shows its completion checkmark.
func is_checked(index: int) -> bool:
	return _checks[index].visible


## Row `index`'s status text key (STR_TUTORIAL_COMING_SOON), or empty.
func status_text(index: int) -> String:
	return _statuses[index].text if _statuses[index].visible else ""


## Start lesson `index` on the real board, hosted under this screen.
## Nothing happens for a lesson whose file has not landed.
func start_lesson(index: int) -> void:
	if index < 0 or index >= lessons.size() or not LessonCourse.is_available(lessons[index]):
		return
	_close_lesson()
	_last_index = index
	var entry: Dictionary = lessons[index]
	screen.visible = false
	lesson_scene = LESSON_SCENE.instantiate()
	add_child(lesson_scene)
	# Deferred: each is emitted inside the press of a button the lesson owns.
	lesson_scene.exit_requested.connect(_on_lesson_left, CONNECT_DEFERRED)
	lesson_scene.lessons_requested.connect(_on_lesson_left, CONNECT_DEFERRED)
	lesson_scene.continue_requested.connect(_on_lesson_continue, CONNECT_DEFERRED)
	var has_next := LessonCourse.next_available(lessons, index) >= 0
	if not lesson_scene.start(str(entry.path), index + 1, lessons.size(), has_next):
		_on_lesson_left() # a broken lesson file: back to the list (start reported it)
		return
	progress.track(lesson_scene.runner, str(entry.id))


# --- Rows ---

func _build_rows() -> void:
	var metrics: Dictionary = ROW_METRICS[GameSettings.use_mobile_layout]
	var per_column := ceili(float(lessons.size()) / COLUMNS)
	var column: VBoxContainer = null
	for i in range(lessons.size()):
		if i % per_column == 0:
			column = VBoxContainer.new()
			column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			column.add_theme_constant_override("separation", 6)
			_columns.add_child(column)
		var row := _make_row(i, metrics)
		column.add_child(row)
		rows.append(row)
	_refresh_rows()


func _make_row(index: int, metrics: Dictionary) -> Button:
	var entry: Dictionary = lessons[index]
	var row := Button.new()
	row.name = "Lesson%02d" % (index + 1)
	row.custom_minimum_size = Vector2(0, metrics.height)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.focus_mode = Control.FOCUS_ALL # a Coming soon row still takes the pad's focus
	row.pressed.connect(_on_row_pressed.bind(index))
	var box := HBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 14
	box.offset_right = -14
	box.add_theme_constant_override("separation", 12)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(box)
	var number := Label.new()
	number.text = tr("STR_TUTORIAL_LESSON_NUMBER_FMT").replace("{N}", str(index + 1))
	number.custom_minimum_size = Vector2(metrics.number_width, 0)
	number.add_theme_color_override("font_color", GOLD)
	number.add_theme_font_size_override("font_size", metrics.number_font)
	number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(number)
	var title := Label.new()
	title.text = str(entry.title) # auto-translated: follows a locale change
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", metrics.title_font)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(title)
	var status := Label.new()
	status.text = "STR_TUTORIAL_COMING_SOON"
	status.add_theme_color_override("font_color", MUTED)
	status.add_theme_font_size_override("font_size", metrics.status_font)
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(status)
	_statuses.append(status)
	var check := Control.new()
	check.custom_minimum_size = Vector2(28, 28)
	check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	check.mouse_filter = Control.MOUSE_FILTER_IGNORE
	check.draw.connect(_draw_check.bind(check))
	box.add_child(check)
	_checks.append(check)
	return row


## A drawn checkmark: no font glyph to go missing.
func _draw_check(check: Control) -> void:
	var s := check.size
	var points := PackedVector2Array([
		Vector2(s.x * 0.15, s.y * 0.55), Vector2(s.x * 0.42, s.y * 0.8), Vector2(s.x * 0.88, s.y * 0.22)])
	check.draw_polyline(points, DONE_GREEN, 4.0, true)


func _refresh_rows() -> void:
	for i in range(rows.size()):
		var available := LessonCourse.is_available(lessons[i])
		rows[i].disabled = not available
		_statuses[i].visible = not available
		_checks[i].visible = progress.is_completed(str(lessons[i].id))


# --- Controller ---

## Rows column-major in their columns: ↑/↓ within a column (Back below
## its last row), ←/→ to the same line of the next column (clamped);
## outer edges self-loop. Back: ↑ to the first column's last row.
func _wire_pad_mesh() -> void:
	if rows.is_empty():
		_link(back_button, back_button, back_button, back_button, back_button)
		return
	var per_column := ceili(float(rows.size()) / COLUMNS)
	for i in range(rows.size()):
		@warning_ignore("integer_division")
		var col := i / per_column
		var line := i % per_column
		var up := rows[i - 1] if line > 0 else rows[i]
		var down: Control = rows[i + 1] if line < per_column - 1 and i + 1 < rows.size() else back_button
		var left := rows[_row_index_at(col - 1, line, per_column)] if col > 0 else rows[i]
		var right := rows[_row_index_at(col + 1, line, per_column)] if (col + 1) * per_column < rows.size() else rows[i]
		_link(rows[i], left, right, up, down)
	_link(back_button, back_button, back_button, rows[mini(per_column, rows.size()) - 1], back_button)


## The row at `line` of column `col`, clamped to the list's end.
func _row_index_at(col: int, line: int, per_column: int) -> int:
	return mini(col * per_column + line, rows.size() - 1)


func _link(from: Control, left: Control, right: Control, up: Control, down: Control) -> void:
	from.focus_neighbor_left = from.get_path_to(left)
	from.focus_neighbor_right = from.get_path_to(right)
	from.focus_neighbor_top = from.get_path_to(up)
	from.focus_neighbor_bottom = from.get_path_to(down)


## Pad focus: the lesson last played, else the first available lesson not
## yet completed, else the first available, else Back. None while a lesson
## plays.
func _focus_target() -> Control:
	if lesson_scene != null:
		return null
	if _last_index >= 0:
		return rows[_last_index]
	var first := -1
	for i in range(rows.size()):
		if rows[i].disabled:
			continue
		if first < 0:
			first = i
		if not _checks[i].visible:
			return rows[i]
	return rows[first] if first >= 0 else back_button


func _build_hint_row() -> void:
	_hint_row = OverlayHintRow.new()
	screen.add_child(_hint_row)
	_hint_row.set_anchors_and_offsets_preset(
			Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 10)
	_hint_row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint_row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var hints: Array[Dictionary] = [
		{"action": &"pad_confirm", "text": tr("STR_MENU_HINT_CONFIRM")},
		{"action": &"pad_cancel", "text": tr("STR_GENERIC_BACK")},
	]
	_hint_row.set_hints(hints)


func _unhandled_input(event: InputEvent) -> void:
	# Pad B (leading pad_cancel) / keyboard Esc: back to the main menu. A
	# lesson's board and layer are contexts above this one.
	if lesson_scene != null:
		return
	if event.is_action_pressed("pad_cancel") or event.is_action_pressed("ui_cancel"):
		if GamepadHelper.is_swallowed_cancel(event):
			get_viewport().set_input_as_handled()
			return
		if not GamepadHelper.is_top_context(self):
			return
		get_viewport().set_input_as_handled()
		GamepadHelper.swallow_cancel_twins()
		_on_back_pressed()


# --- Flow ---

func _on_row_pressed(index: int) -> void:
	SfxManager.play("ui_click")
	# After the press returns: the press's own events must not reach the board.
	start_lesson.call_deferred(index)


func _on_back_pressed() -> void:
	SfxManager.play("ui_click")
	NetworkManager.change_scene(MAIN_MENU)


## Exit or Lessons: the lesson is torn down; back to the list.
func _on_lesson_left() -> void:
	_close_lesson()
	_refresh_rows()
	screen.visible = true
	GamepadHelper.refocus()


## Continue: the next available lesson (Lesson complete offers it only
## when there is one).
func _on_lesson_continue() -> void:
	var next := LessonCourse.next_available(lessons, _last_index)
	if next < 0:
		_on_lesson_left()
		return
	_close_lesson()
	start_lesson(next)


## Drop the hosted LessonScene now (its _exit_tree restores the network
## mode before another lesson sets it).
func _close_lesson() -> void:
	if lesson_scene == null:
		return
	var old := lesson_scene
	lesson_scene = null
	if old.is_inside_tree():
		remove_child(old)
	old.queue_free()
