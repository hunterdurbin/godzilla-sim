class_name PadRowList
extends ScrollContainer
## The scrolling rows of a list popup, walked with the pad: ←/→ wraps within
## a row, ↑/↓ changes rows at the clamped column and reaches the toolbar above
## and Cancel below. The focused row scrolls into view, and the pad cursor
## keeps its row and column when the rows are rebuilt.

var _rows := VBoxContainer.new()
var _toolbar: Array[Control]
var _cancel: Button
var _landing_column: int


## `landing_column`: the button of the first row a pad lands on.
func _init(toolbar: Array[Control], cancel: Button, landing_column: int) -> void:
	_toolbar = toolbar
	_cancel = cancel
	_landing_column = landing_column
	custom_minimum_size = Vector2(0, 350)
	_rows.add_theme_constant_override("separation", 6)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_rows)


## Replaces every row. Call it with the toolbar, this list and Cancel in the
## tree: the pad links are node paths.
func set_rows(rows: Array[Control]) -> void:
	# The pad cursor is a position, not a node: read it before the rows go.
	var cell := _focused_cell()
	for old in _rows.get_children():
		old.queue_free()
	for row in rows:
		_rows.add_child(row)
		_scroll_to_when_focused(row)
	_wire_pad()
	_focus_cell(cell)


## Where a pad lands: the landing column of the first row, else Cancel. The
## focus provider for GamepadHelper.register_modal.
func landing() -> Control:
	var rows := _live_rows()
	if not rows.is_empty():
		var buttons := _buttons_of(rows[0])
		if not buttons.is_empty():
			return buttons[clampi(_landing_column, 0, buttons.size() - 1)]
	return _cancel


## A row's buttons (its labels and spacers take no pad focus).
static func _buttons_of(row: Control) -> Array[Control]:
	var buttons: Array[Control] = []
	for child in row.get_children():
		if child is Button and not child.is_queued_for_deletion():
			buttons.append(child)
	return buttons


## The rows that are not queued for deletion.
func _live_rows() -> Array[Control]:
	var rows: Array[Control] = []
	for child in _rows.get_children():
		if child is Control and not child.is_queued_for_deletion():
			rows.append(child)
	return rows


func _wire_pad() -> void:
	var bands: Array[Dictionary] = [{"row": _toolbar}]
	for row in _live_rows():
		bands.append({"row": _buttons_of(row)})
	bands.append({"row": [_cancel] as Array[Control]})
	OverlayGridUtil.wire_band_stack(bands)


## (row, column) of the pad focus among the rows, (-1, -1) if elsewhere.
func _focused_cell() -> Vector2i:
	var focus_owner := GamepadHelper.gui_focus_owner()
	if focus_owner == null:
		return Vector2i(-1, -1)
	var rows := _live_rows()
	for r in range(rows.size()):
		var column := _buttons_of(rows[r]).find(focus_owner)
		if column >= 0:
			return Vector2i(r, column)
	return Vector2i(-1, -1)


## Focuses the cell again (gamepad mode only), clamped to the rows there are,
## Cancel when there are none. Deferred: the old rows are still in the tree.
func _focus_cell(cell: Vector2i) -> void:
	if cell.x < 0 or not GamepadHelper.is_using_gamepad():
		return
	(func() -> void:
		if not is_inside_tree():
			return
		var rows := _live_rows()
		if rows.is_empty():
			if is_instance_valid(_cancel) and _cancel.is_visible_in_tree():
				_cancel.grab_focus()
			return
		var buttons := _buttons_of(rows[clampi(cell.x, 0, rows.size() - 1)])
		if not buttons.is_empty():
			buttons[clampi(cell.y, 0, buttons.size() - 1)].grab_focus()
	).call_deferred()


func _scroll_to_when_focused(row: Control) -> void:
	for button in _buttons_of(row):
		button.focus_entered.connect(func() -> void:
			if is_instance_valid(row):
				ensure_control_visible(row)
		)
