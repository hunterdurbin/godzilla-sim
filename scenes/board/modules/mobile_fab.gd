class_name MobileFab
extends Node

## The mobile layout's floating action button, public as
## `GameBoard.mobile.fab` (hunterdurbin/godzilla-sim-issue-tracker#310): the
## "+" bottom right that fans out the five play buttons over a dimmed board,
## with End Main, Confirm and Cancel as pills above it. The buttons are the
## board's own, moved here from the desktop action panel: their enables stay
## ActionOffers' and BoardAsks', and a press goes through
## BoardInputRouter as on desktop.
##
## Built by MobileLayout, which its controls sit under (`_layout.add_child`:
## tree order decides which chrome takes a press). `is_action_button`,
## `redraw_icons` and `set_shown` are asked on desktop too, and do nothing
## there.
##
## The board members it may touch are capped
## (scripts/tools/check_board_member_caps.py).

## The grid opened or closed: GamepadBoardNav jails its cursor onto the
## expanded grid (the buttons never take real focus).
signal toggled(expanded: bool)

const BTN_SIZE := 85.0
const COL_GAP := 12.0
const ROW_GAP := 8.0
const LABEL_H := 18.0
const CELL_H := BTN_SIZE + LABEL_H + 2.0 # 105
const GRID_COLS := 3
const GRID_W := BTN_SIZE * GRID_COLS + COL_GAP * (GRID_COLS - 1) # 279
const CONTAINER_W := GRID_W + 20.0 # 299
const CONTAINER_H := CELL_H * 2.0 + ROW_GAP + BTN_SIZE + 8.0 # 311
## End Main, Confirm and Cancel.
const PILL_SIZE := Vector2(138.0, 55.0)
const PILL_GAP := 10.0

var _board: Node
var _layout: MobileLayout
var _main_btn: Button = null
var _backdrop: ColorRect = null
var _container: Control = null
var _expanded: bool = false
## What set_shown last asked for, kept for a build that comes after it.
var _shown: bool = true
var _action_btns: Array[Button] = []
var _labels: Array[Label] = []
var _tween: Tween = null


func _ready() -> void:
	_layout = get_parent() as MobileLayout
	_board = get_parent().get_parent()


## Moves the action buttons out of the desktop action panel into the FAB.
## Once, as the mobile layout applies; hidden if the action rows are by then
## (a loaded match can open a choice first).
func build() -> void:
	# Hide the default VBoxContainer panel — FAB replaces it
	_board.action_panel.visible = false

	# --- Backdrop: full-screen dim overlay when FAB is expanded ---
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0, 0, 0, 0.4)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.z_index = BoardZ.CHOICE
	_backdrop.visible = false
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_layout.add_child(_backdrop)
	_backdrop.gui_input.connect(_on_backdrop_input)

	# --- FAB container: holds the 5 action buttons + labels ---
	_container = Control.new()
	_container.anchor_left = 1.0
	_container.anchor_right = 1.0
	_container.anchor_top = 1.0
	_container.anchor_bottom = 1.0
	_container.z_index = BoardZ.MOBILE_FAB
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_child(_container)

	# --- Main FAB button (always visible, bottom-right of container) ---
	_main_btn = Button.new()
	_main_btn.custom_minimum_size = Vector2(BTN_SIZE, BTN_SIZE)
	_main_btn.size = Vector2(BTN_SIZE, BTN_SIZE)
	_main_btn.pivot_offset = Vector2(BTN_SIZE / 2.0, BTN_SIZE / 2.0)
	_main_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_main_btn.clip_contents = true
	_main_btn.pressed.connect(_toggle)
	_main_btn.draw.connect(_draw_main_icon)
	_apply_circle_style(_main_btn, Color(0.2, 0.45, 0.8))
	_container.add_child(_main_btn)

	# --- btn_end_main: standalone pill button, always visible alongside FAB ---
	_board.btn_end_main.get_parent().remove_child(_board.btn_end_main)
	_board.btn_end_main.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_container.add_child(_board.btn_end_main)
	# --- btn_confirm / btn_cancel: standalone pill buttons, hidden by default ---
	_board.btn_confirm.get_parent().remove_child(_board.btn_confirm)
	_board.btn_confirm.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_board.btn_confirm.disabled = true
	_container.add_child(_board.btn_confirm)
	_board.btn_cancel.get_parent().remove_child(_board.btn_cancel)
	_board.btn_cancel.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_board.btn_cancel.disabled = true
	_container.add_child(_board.btn_cancel)
	_setup_standalone_buttons()
	place()

	# --- Reparent 5 action buttons into the FAB grid ---
	# Row 0: Battle, Monster, Strategy (3 cols)
	# Row 1: Rage, Invade (2 cols, centered)
	var btn_order: Array[Button] = [
		_board.btn_play_battle, _board.btn_play_monster, _board.btn_play_strategy,
		_board.btn_gain_rage, _board.btn_invade
	]
	var btn_labels_text: Array = [
		tr("STR_TYPE_BATTLE"), tr("STR_TYPE_MONSTER"), tr("STR_TYPE_STRATEGY"),
		tr("STR_TYPE_RAGE"), tr("STR_GB_INVADE")
	]
	var btn_textures: Array[Texture2D] = [
		load("res://assets/ui/buttons/battle.png"),
		load("res://assets/ui/buttons/monster.png"),
		load("res://assets/ui/buttons/strategy.png"),
		load("res://assets/ui/buttons/rage.png"),
		load("res://assets/ui/buttons/invasion.png"),
	]

	var grid_left := (CONTAINER_W - GRID_W) / 2.0
	var fab_center := _main_btn.position + Vector2(BTN_SIZE / 2.0, BTN_SIZE / 2.0)

	_action_btns.clear()
	_labels.clear()

	for i in range(5):
		var btn: Button = btn_order[i]
		var target_x: float
		var target_y: float
		if i < 3:
			# Row 0: 3 buttons evenly spaced
			target_x = grid_left + i * (BTN_SIZE + COL_GAP)
			target_y = 0.0
		else:
			# Row 1: 2 buttons centered under row 0
			var row1_offset := (GRID_W - (BTN_SIZE * 2 + COL_GAP)) / 2.0
			target_x = grid_left + row1_offset + (i - 3) * (BTN_SIZE + COL_GAP)
			target_y = CELL_H + ROW_GAP

		btn.get_parent().remove_child(btn)
		btn.custom_minimum_size = Vector2(BTN_SIZE, BTN_SIZE)
		btn.size = Vector2(BTN_SIZE, BTN_SIZE)
		btn.text = ""
		btn.clip_contents = true
		btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		btn.pivot_offset = Vector2(BTN_SIZE / 2.0, BTN_SIZE / 2.0)
		btn.position = fab_center - Vector2(BTN_SIZE / 2.0, BTN_SIZE / 2.0)
		btn.scale = Vector2.ZERO
		btn.visible = false
		btn.set_meta("fab_target_pos", Vector2(target_x, target_y))
		_apply_circle_style(btn, Color(0.2, 0.3, 0.5, 0.9))
		btn.draw.connect(_draw_btn_texture.bind(btn, btn_textures[i]))
		btn.pressed.connect(collapse_instant)
		_container.add_child(btn)
		_action_btns.append(btn)

		# Label below button
		var lbl := Label.new()
		lbl.text = btn_labels_text[i]
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color.WHITE)
		lbl.custom_minimum_size = Vector2(BTN_SIZE + 8.0, LABEL_H)
		lbl.size = Vector2(BTN_SIZE + 8.0, LABEL_H)
		lbl.position = Vector2(target_x - 4.0, target_y + BTN_SIZE + 2.0)
		lbl.visible = false
		_container.add_child(lbl)
		_labels.append(lbl)

	if not _shown:
		set_shown(false)


## Keeps the FAB clear of the safe area's bottom-right corner: once built,
## and again when the insets arrive late. A no-op before it is built.
func place() -> void:
	if _container == null:
		return
	var pad_r := maxf(20.0, _layout.safe_area.right + 4.0)
	var pad_b := maxf(20.0, _layout.safe_area.bottom + 4.0)
	_container.offset_left = - (pad_r + CONTAINER_W)
	_container.offset_right = - pad_r
	_container.offset_top = - (pad_b + CONTAINER_H)
	_container.offset_bottom = - pad_b
	_main_btn.position = Vector2(CONTAINER_W - BTN_SIZE, CONTAINER_H - BTN_SIZE)
	_place_standalone_buttons()


## Stacks End Main, Confirm and Cancel upwards from the "+", centred on it
## unless that takes them past the safe area or within 4 px of the screen's
## edge: they are wider than it.
func _place_standalone_buttons() -> void:
	var edge := CONTAINER_W - _container.offset_right - maxf(4.0, _layout.safe_area.right)
	var x := minf(_main_btn.position.x + (BTN_SIZE - PILL_SIZE.x) / 2.0, edge - PILL_SIZE.x)
	var y := _main_btn.position.y
	for btn: Button in [_board.btn_end_main, _board.btn_confirm, _board.btn_cancel]:
		y -= PILL_SIZE.y + PILL_GAP
		btn.position = Vector2(x, y)


func _create_circle_stylebox(bg_color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.corner_radius_top_left = 28
	sb.corner_radius_top_right = 28
	sb.corner_radius_bottom_left = 28
	sb.corner_radius_bottom_right = 28
	return sb


func _apply_circle_style(btn: Button, base_color: Color = Color(0.2, 0.3, 0.5, 0.9)) -> void:
	btn.add_theme_stylebox_override("normal", _create_circle_stylebox(base_color))
	btn.add_theme_stylebox_override("hover", _create_circle_stylebox(base_color.lightened(0.1)))
	btn.add_theme_stylebox_override("pressed", _create_circle_stylebox(base_color.darkened(0.15)))
	btn.add_theme_stylebox_override("disabled", _create_circle_stylebox(Color(0.3, 0.3, 0.3, 0.5)))


## End Main, Confirm and Cancel as pill-shaped text buttons above the FAB.
func _setup_standalone_buttons() -> void:
	for btn: Button in [_board.btn_end_main, _board.btn_confirm, _board.btn_cancel]:
		_apply_pill_style(btn)
	_place_standalone_buttons()


func _apply_pill_style(btn: Button) -> void:
	btn.custom_minimum_size = PILL_SIZE
	btn.size = PILL_SIZE
	btn.scale = Vector2.ONE
	btn.pivot_offset = Vector2.ZERO
	btn.add_theme_font_size_override("font_size", 18)
	var pill_sb := StyleBoxFlat.new()
	pill_sb.bg_color = Color(0.2, 0.3, 0.5, 0.9)
	pill_sb.corner_radius_top_left = 15
	pill_sb.corner_radius_top_right = 15
	pill_sb.corner_radius_bottom_left = 15
	pill_sb.corner_radius_bottom_right = 15
	btn.add_theme_stylebox_override("normal", pill_sb)
	var pill_hover := pill_sb.duplicate()
	pill_hover.bg_color = Color(0.25, 0.35, 0.55, 0.9)
	btn.add_theme_stylebox_override("hover", pill_hover)
	var pill_pressed := pill_sb.duplicate()
	pill_pressed.bg_color = Color(0.15, 0.25, 0.45, 0.9)
	btn.add_theme_stylebox_override("pressed", pill_pressed)
	var pill_disabled := pill_sb.duplicate()
	pill_disabled.bg_color = Color(0.3, 0.3, 0.3, 0.5)
	btn.add_theme_stylebox_override("disabled", pill_disabled)


func _toggle() -> void:
	if _expanded:
		_collapse()
	else:
		_expand()


func _expand() -> void:
	if _expanded:
		return
	_expanded = true

	_backdrop.visible = true
	_backdrop.modulate.a = 0.0

	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.set_parallel(true)

	# Fade in backdrop
	_tween.tween_property(_backdrop, "modulate:a", 1.0, 0.2)

	# Rotate FAB "+" to "×" (45°)
	_tween.tween_property(_main_btn, "rotation", deg_to_rad(45.0), 0.25) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

	var fab_center := _main_btn.position + Vector2(BTN_SIZE / 2.0, BTN_SIZE / 2.0)

	var count := _action_btns.size()
	for i in range(count):
		var btn: Button = _action_btns[i]
		var lbl: Label = _labels[i]
		var target_pos: Vector2 = btn.get_meta("fab_target_pos")
		var stagger := (count - 1 - i) * 0.03

		btn.visible = true
		btn.position = fab_center - Vector2(BTN_SIZE / 2.0, BTN_SIZE / 2.0)
		btn.scale = Vector2.ZERO
		btn.custom_minimum_size = Vector2(BTN_SIZE, BTN_SIZE)
		btn.size = Vector2(BTN_SIZE, BTN_SIZE)
		btn.text = ""
		btn.pivot_offset = Vector2(BTN_SIZE / 2.0, BTN_SIZE / 2.0)
		_apply_circle_style(btn, Color(0.2, 0.3, 0.5, 0.9))

		_tween.tween_property(btn, "position", target_pos, 0.25) \
			.set_delay(stagger) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		_tween.tween_property(btn, "scale", Vector2.ONE, 0.25) \
			.set_delay(stagger) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

		lbl.visible = true
		lbl.modulate.a = 0.0
		_tween.tween_property(lbl, "modulate:a", 1.0, 0.15) \
			.set_delay(stagger + 0.15)

	# Hide standalone pills while FAB is expanded
	_board.btn_end_main.visible = false
	_board.btn_confirm.visible = false
	_board.btn_cancel.visible = false

	_main_btn.queue_redraw()

	# Controller: GamepadBoardNav jails its cursor onto the expanded grid
	# (row 0: Battle|Monster|Strategy, row 1: Rage|Invade — BoardNavGraph's
	# mobile edges); the buttons never take real focus.
	toggled.emit(true)


func _collapse() -> void:
	if not _expanded:
		return
	_expanded = false

	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.set_parallel(true)

	_tween.tween_property(_backdrop, "modulate:a", 0.0, 0.15)
	_tween.tween_property(_main_btn, "rotation", 0.0, 0.2) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BACK)

	var fab_center := _main_btn.position + Vector2(BTN_SIZE / 2.0, BTN_SIZE / 2.0)

	var count := _action_btns.size()
	for i in range(count):
		var btn: Button = _action_btns[i]
		var lbl: Label = _labels[i]
		var stagger := i * 0.02

		lbl.visible = false

		_tween.tween_property(btn, "position",
			fab_center - Vector2(BTN_SIZE / 2.0, BTN_SIZE / 2.0), 0.2) \
			.set_delay(stagger) \
			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		_tween.tween_property(btn, "scale", Vector2.ZERO, 0.2) \
			.set_delay(stagger) \
			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)

	_tween.chain().tween_callback(func():
		for btn: Button in _action_btns:
			btn.visible = false
		_backdrop.visible = false
		_setup_standalone_buttons()
		_board.btn_end_main.visible = true
		_board.btn_confirm.visible = true
		_board.btn_cancel.visible = true
		toggled.emit(false)
	)

	_main_btn.queue_redraw()


## Closes the FAB grid without its tween: when a FAB action button is
## pressed (a click or the pad), on B / Esc while the grid is open, and when
## the action buttons hide (`set_shown`).
func collapse_instant() -> void:
	if not _expanded and not _action_btns.is_empty() and not _action_btns[0].visible:
		# Already collapsed — just ensure standalone button positions
		if _container:
			_setup_standalone_buttons()
		return
	_expanded = false
	if _tween and _tween.is_valid():
		_tween.kill()
	for i in range(_action_btns.size()):
		_action_btns[i].visible = false
		_action_btns[i].scale = Vector2.ZERO
		if i < _labels.size():
			_labels[i].visible = false
	if _backdrop:
		_backdrop.visible = false
	if _main_btn:
		_main_btn.rotation = 0.0
		_main_btn.queue_redraw()
	_setup_standalone_buttons()
	_board.btn_end_main.visible = true
	_board.btn_confirm.visible = true
	_board.btn_cancel.visible = true
	toggled.emit(false)


func is_expanded() -> bool:
	return _expanded


## Whether `control` is one of the buttons the FAB grid fans out (Play
## Battle, Strategy, Rage, Monster, Invade); always false on desktop.
func is_action_button(control: Control) -> bool:
	return control is Button and _action_btns.has(control)


## Redraws the FAB grid's icons, which draw greyed while disabled: whenever
## the action buttons' enables change. A no-op on desktop.
func redraw_icons() -> void:
	for btn: Button in _action_btns:
		btn.queue_redraw()


## Shows or hides the FAB with the End Main / Confirm / Cancel buttons it
## carries, whenever the action rows show or hide; hiding collapses the grid.
## Enables are the action buttons' owner's, not this. Before the build it is
## only remembered; a no-op on desktop.
func set_shown(vis: bool) -> void:
	_shown = vis
	if _main_btn == null:
		return
	if not vis:
		collapse_instant() # first: it brings End Main, Confirm and Cancel back
	_main_btn.visible = vis
	_board.btn_end_main.visible = vis
	_board.btn_confirm.visible = vis
	_board.btn_cancel.visible = vis


func main_button() -> Button:
	return _main_btn


func container() -> Control:
	return _container


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_collapse()
		get_viewport().set_input_as_handled()


func _draw_btn_texture(btn: Button, tex: Texture2D) -> void:
	if not btn or not tex:
		return
	var s := btn.size
	var pad := 12.0
	var available := Vector2(s.x - pad * 2, s.y - pad * 2)
	var tex_size := tex.get_size()
	var tex_scale := minf(available.x / tex_size.x, available.y / tex_size.y)
	var draw_size := tex_size * tex_scale
	var pos := Vector2((s.x - draw_size.x) / 2.0, (s.y - draw_size.y) / 2.0)
	var color := Color.WHITE if not btn.disabled else Color(0.6, 0.6, 0.6)
	btn.draw_texture_rect(tex, Rect2(pos, draw_size), false, color)


func _draw_main_icon() -> void:
	var btn := _main_btn
	if not btn:
		return
	var s := btn.size
	var cx := s.x / 2.0
	var cy := s.y / 2.0
	var arm := 10.0
	var color := Color.WHITE
	# "+" shape — rotation tween makes it look like "×" when expanded
	btn.draw_line(Vector2(cx - arm, cy), Vector2(cx + arm, cy), color, 3.0)
	btn.draw_line(Vector2(cx, cy - arm), Vector2(cx, cy + arm), color, 3.0)
