class_name MobileChatBar
extends Node

## The mobile layout's floating chat bar, public as
## `GameBoard.mobile.chat_bar` (hunterdurbin/godzilla-sim-issue-tracker#310):
## a text field that docks above the on-screen keyboard, in place of the log
## tray's own field, which the keyboard would cover. What is sent goes to
## LogChat. Built by MobileLayout, under which it sits, and only where the OS
## has an on-screen keyboard; every call is a no-op without the bar.
##
## The board members it may touch are capped
## (scripts/tools/check_board_member_caps.py).

const BAR_HEIGHT := 64.0
## From the strip's sides, and its top and bottom, to what is in it.
const PADDING := Vector2(10, 8)

var _board: Node
var _layout: MobileLayout
var _bar: PanelContainer = null
var _bar_bg := StyleBoxFlat.new()
var _field: LineEdit = null
var _char_count: Label = null
var _lift: float = 0.0
## The controller was the active device as the input event now on its way,
## a pointer's on the open bar, came in (close_on_outside_press).
var _pointer_takes_over: bool = false


func _ready() -> void:
	_layout = get_parent() as MobileLayout
	_board = get_parent().get_parent()
	set_process(false) # Only while the bar is open (open)


func _process(_delta: float) -> void:
	_pointer_takes_over = false # that event is over
	_follow_keyboard()


## Builds the bar, closed, and makes the log tray's field open it. Once, as
## the mobile layout applies.
func build() -> void:
	# Only worth doing where the OS shows a virtual keyboard that would cover the
	# in-tray chat field. With a hardware keyboard (or the mobile layout forced on
	# desktop), leave the tray field editable and skip the floating bar entirely.
	if not _has_keyboard():
		return

	# An editable chat field at the bottom of the tray would sit behind the OS
	# keyboard, so on mobile the in-tray field becomes a tap target that opens a
	# floating input bar which docks just above the keyboard instead.
	_board.chat_input.editable = false
	_board.chat_input.gui_input.connect(_on_tray_chat_tapped)
	_build_bar()


func _build_bar() -> void:
	_bar = PanelContainer.new()
	_bar_bg.bg_color = Color(0.08, 0.08, 0.12, 0.98)
	_bar_bg.content_margin_top = PADDING.y
	_bar.add_theme_stylebox_override("panel", _bar_bg)
	# Full-width strip pinned to the bottom edge, growing upward.
	_bar.anchor_left = 0.0
	_bar.anchor_right = 1.0
	_bar.anchor_top = 1.0
	_bar.anchor_bottom = 1.0
	_bar.offset_left = 0.0
	_bar.offset_right = 0.0
	_set_lift(0.0)
	_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bar.z_index = BoardZ.MOBILE_CHAT
	_bar.visible = false
	_layout.add_child(_bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_bar.add_child(row)

	_field = LineEdit.new()
	_field.placeholder_text = tr("STR_GB_CHAT_PLACEHOLDER")
	_field.max_length = LogChat.CHAT_MAX_LENGTH
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_field.text_submitted.connect(_on_submitted)
	_field.text_changed.connect(_on_text_changed)
	_field.focus_exited.connect(_on_focus_exited)
	row.add_child(_field)

	_char_count = Label.new()
	_char_count.text = str(_field.max_length)
	_char_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_char_count.add_theme_font_size_override("font_size", 13)
	_char_count.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	row.add_child(_char_count)


func _on_tray_chat_tapped(event: InputEvent) -> void:
	var tapped := false
	if event is InputEventScreenTouch and event.pressed:
		tapped = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		tapped = true
	if tapped:
		open()


## Opens the floating chat bar and focuses it (bringing up the OS keyboard)
## whenever the player asks to chat on mobile. A no-op before the mobile
## layout builds it.
func open() -> void:
	if _bar == null:
		return
	set_process(true) # Track the keyboard height while open
	_field.text = ""
	_char_count.text = str(_field.max_length)
	_set_lift(0.0)
	_bar.visible = true
	_field.grab_focus()  # triggers the OS keyboard


func _close() -> void:
	if _bar == null or not _bar.visible:
		return
	_bar.visible = false
	set_process(false)
	if _field.has_focus():
		_field.release_focus()


## Whether the open bar is at `point`.
func covers(point: Vector2) -> bool:
	return _bar != null and _bar.visible and _bar.get_global_rect().has_point(point)


## The bar closes with the field's focus, but not where a press or a move on
## the bar itself makes the pointer the active device: GamepadHelper then takes
## the focus from whatever holds it, and the field takes it back.
func _on_focus_exited() -> void:
	if _pointer_takes_over and _bar.visible and not GamepadHelper.is_using_gamepad():
		_pointer_takes_over = false
		_field.grab_focus()
		return
	_close()


## Closes the floating chat bar when `event` is a press outside it; asked
## of every board input event, ahead of GamepadHelper. The press itself goes on.
func close_on_outside_press(event: InputEvent) -> void:
	_pointer_takes_over = GamepadHelper.is_using_gamepad() and _is_pointer_on_bar(event)
	if _bar == null or not _bar.visible:
		return
	if event is InputEventMouseButton and event.pressed \
			and not _bar.get_global_rect().has_point(event.global_position):
		_close()


## Whether `event` is a press on the open bar, by mouse or finger: the board
## leaves those alone, since it hit-tests some presses ahead of GUI picking.
func takes_press(event: InputEvent) -> bool:
	return (event is InputEventMouseButton or event is InputEventScreenTouch) \
			and event.pressed and _is_pointer_on_bar(event)


func _is_pointer_on_bar(event: InputEvent) -> bool:
	if event is InputEventMouse:
		return covers(event.global_position)
	return (event is InputEventScreenTouch or event is InputEventScreenDrag) and covers(event.position)


func _on_submitted(text: String) -> void:
	_board.log_chat.dispatch_chat(text)
	_field.clear()
	_char_count.text = str(_field.max_length)
	# The field keeps the focus, so the bar stays open; submitting ends its
	# editing, which hides the on-screen keyboard.


func _on_text_changed(new_text: String) -> void:
	_char_count.text = str(_field.max_length - new_text.length())


func _follow_keyboard() -> void:
	if _bar == null or not _bar.visible:
		return
	var kb_native := _keyboard_height()
	var kb_view := 0.0
	if kb_native > 0:
		var viewport_size := get_viewport().get_visible_rect().size
		var screen_size := _screen_size()
		kb_view = float(kb_native)
		if screen_size.y > 0:
			kb_view = kb_native * (viewport_size.y / float(screen_size.y))
	if absf(_lift - kb_view) < 1.0:
		_set_lift(kb_view)
	else:
		_set_lift(lerpf(_lift, kb_view, 0.3))


## Puts the strip's lower edge `lift` above the screen's bottom edge, and what
## is in it clear of the safe area: where the home bar reaches above that edge
## the strip is as much taller, below the field. By the offsets, which count
## from the anchors at the bottom; `position` counts from the top.
func _set_lift(lift: float) -> void:
	_lift = lift
	var area := _layout.safe_area
	var below := maxf(area.bottom - lift, 0.0)
	_bar.offset_top = -BAR_HEIGHT - below - lift
	_bar.offset_bottom = -lift
	_bar_bg.content_margin_left = PADDING.x + area.left
	_bar_bg.content_margin_right = PADDING.x + area.right
	_bar_bg.content_margin_bottom = PADDING.y + below


## Whether there is an on-screen keyboard, its height and the display's size,
## in the display's own pixels (tests stand in for a phone here: headless has
## none of them).
func _has_keyboard() -> bool:
	return DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD)


func _keyboard_height() -> int:
	return DisplayServer.virtual_keyboard_get_height()


func _screen_size() -> Vector2i:
	return DisplayServer.screen_get_size()
