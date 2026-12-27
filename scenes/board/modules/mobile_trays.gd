class_name MobileTrays
extends Node

## The mobile layout's slide-out trays, public as `GameBoard.mobile.trays`
## (hunterdurbin/godzilla-sim-issue-tracker#310): the log with its unread
## chat badge and the counter-power / threat figures on the left, the turn
## tracker on the right, each behind a tab on the screen's edge.
##
## Built by MobileLayout, one by one between its other chrome, which the
## trays sit among as its children (tree order decides which takes a press).
## `notify_chat_message` and `sync_cp` do nothing on desktop; the open
## setters are for the mobile layout only.
##
## The board members it may touch are capped
## (scripts/tools/check_board_member_caps.py).

var _board: Node
var _layout: MobileLayout
## The board's session and table (BoardModule.find_*, kept from _ready).
var _session: GameSession
var _table: TableView
var _log_open: bool = false
var _log_toggle_btn: Button = null
var _log_tween: Tween = null
var _log_badge: Label = null
var _log_unread: int = 0
var _tracker_open: bool = false
var _tracker_toggle_btn: Button = null
var _tracker_tween: Tween = null
var _tracker_panel: PanelContainer = null
var _cp_open: bool = false
var _cp_toggle_btn: Button = null
var _cp_tween: Tween = null
var _cp_panel: PanelContainer = null
var _cp_panel_w: float = 180.0
var _cp_opp_cp_label: Label = null
var _cp_opp_threat_label: Label = null
var _cp_local_cp_label: Label = null
var _cp_local_threat_label: Label = null


func _ready() -> void:
	_layout = get_parent() as MobileLayout
	_board = get_parent().get_parent()
	_session = BoardModule.find_session(self)
	_table = BoardModule.find_table(self)


## Turns the desktop log panel into the left tray, with its tab and unread
## badge. Once, as the mobile layout applies, as `build_cp` and
## `build_tracker`.
func build_log() -> void:
	var log_panel := _board.get_node("LogPanel") as PanelContainer
	var log_bg := StyleBoxFlat.new()
	log_bg.bg_color = Color(0.08, 0.08, 0.12, 0.95)
	log_bg.corner_radius_top_right = 10
	log_bg.corner_radius_bottom_right = 10
	log_panel.add_theme_stylebox_override("panel", log_bg)
	# Position log panel as a left-side tray that slides in/out
	log_panel.anchor_left = 0.0
	log_panel.anchor_right = 0.0
	log_panel.anchor_top = 0.1
	log_panel.anchor_bottom = 0.85
	log_panel.offset_left = 0.0
	log_panel.offset_right = 320.0
	log_panel.offset_top = 0.0
	log_panel.offset_bottom = 0.0
	log_panel.z_index = BoardZ.TOAST
	# Start hidden off-screen to the left
	log_panel.position.x = -320.0
	log_panel.visible = true

	# Toggle button pinned to the left edge
	_log_toggle_btn = Button.new()
	_log_toggle_btn.text = tr("STR_GB_LOG")
	_log_toggle_btn.custom_minimum_size = Vector2(50, 75)
	_log_toggle_btn.anchor_left = 0.0
	_log_toggle_btn.anchor_right = 0.0
	_log_toggle_btn.anchor_top = 0.5
	_log_toggle_btn.anchor_bottom = 0.5
	var log_pad_l := maxf(4.0, _layout.safe_area.left)
	_log_toggle_btn.offset_left = log_pad_l
	_log_toggle_btn.offset_top = -38.0
	_log_toggle_btn.offset_right = log_pad_l + 50.0
	_log_toggle_btn.offset_bottom = 37.0
	_log_toggle_btn.grow_vertical = Control.GROW_DIRECTION_BOTH
	_log_toggle_btn.add_theme_font_size_override("font_size", 15)
	_log_toggle_btn.z_index = BoardZ.TOAST_TOGGLE
	_log_toggle_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_apply_tab_style(_log_toggle_btn, "left")
	_log_toggle_btn.pressed.connect(_toggle_log)
	_layout.add_child(_log_toggle_btn)

	# Unread chat badge (red circle with count, hidden by default)
	_log_badge = Label.new()
	_log_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_log_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_log_badge.custom_minimum_size = Vector2(25, 25)
	_log_badge.add_theme_font_size_override("font_size", 14)
	_log_badge.add_theme_color_override("font_color", Color.WHITE)
	var badge_bg := StyleBoxFlat.new()
	badge_bg.bg_color = Color(0.85, 0.15, 0.15)
	badge_bg.corner_radius_top_left = 12
	badge_bg.corner_radius_top_right = 12
	badge_bg.corner_radius_bottom_left = 12
	badge_bg.corner_radius_bottom_right = 12
	badge_bg.content_margin_left = 5
	badge_bg.content_margin_right = 5
	_log_badge.add_theme_stylebox_override("normal", badge_bg)
	_log_badge.anchor_left = 1.0
	_log_badge.anchor_top = 0.0
	_log_badge.offset_left = -8.0
	_log_badge.offset_top = -6.0
	_log_badge.offset_right = 12.0
	_log_badge.offset_bottom = 14.0
	_log_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log_badge.visible = false
	_log_toggle_btn.add_child(_log_badge)


func _toggle_log() -> void:
	var log_panel := _board.get_node("LogPanel") as PanelContainer
	_log_open = not _log_open
	if not _log_open and _board.log_view:
		_board.log_view.clear_hover() # its board outline goes with the tray (hunterdurbin/godzilla-sim-issue-tracker#131)

	if _log_tween and _log_tween.is_valid():
		_log_tween.kill()
	_log_tween = create_tween()
	_log_tween.set_ease(Tween.EASE_OUT)
	_log_tween.set_trans(Tween.TRANS_CUBIC)

	var log_pad := maxf(4.0, _layout.safe_area.left)
	if _log_open:
		_clear_log_badge()
		_log_tween.tween_property(log_panel, "position:x", 0.0, 0.25)
		_log_tween.parallel().tween_property(_log_toggle_btn, "offset_left", 320.0 + log_pad, 0.25)
		_log_tween.parallel().tween_property(_log_toggle_btn, "offset_right", 370.0 + log_pad, 0.25)
	else:
		_log_tween.tween_property(log_panel, "position:x", -320.0, 0.25)
		_log_tween.parallel().tween_property(_log_toggle_btn, "offset_left", log_pad, 0.25)
		_log_tween.parallel().tween_property(_log_toggle_btn, "offset_right", log_pad + 50.0, 0.25)


## Idempotent tray control for the controller bumpers (LB = log, RB =
## tracker): open/close only when the state actually changes, reusing the
## exact toggle tweens the tab buttons drive.
func set_log_open(open: bool) -> void:
	if _log_open != open:
		_toggle_log()


func is_log_open() -> bool:
	return _log_open


## Counts a chat message on the closed log tray's unread badge: on each
## received chat line. A no-op on desktop and while the tray is open.
func notify_chat_message() -> void:
	if not _layout.is_mobile_layout or _log_open:
		return
	_log_unread += 1
	if _log_badge:
		_log_badge.text = str(_log_unread)
		_log_badge.visible = true


func _clear_log_badge() -> void:
	_log_unread = 0
	if _log_badge:
		_log_badge.visible = false


## The counter-power and threat tray, its tab above the log's.
func build_cp() -> void:
	# Panel container for CP/Threat display
	_cp_panel = PanelContainer.new()
	var safe_pad := maxf(0.0, _layout.safe_area.left)
	_cp_panel_w = 180.0 + safe_pad
	var cp_bg := StyleBoxFlat.new()
	cp_bg.bg_color = Color(0.08, 0.08, 0.12, 0.95)
	cp_bg.corner_radius_top_right = 10
	cp_bg.corner_radius_bottom_right = 10
	cp_bg.content_margin_left = 12 + safe_pad
	cp_bg.content_margin_right = 12
	cp_bg.content_margin_top = 10
	cp_bg.content_margin_bottom = 10
	_cp_panel.add_theme_stylebox_override("panel", cp_bg)
	_cp_panel.anchor_left = 0.0
	_cp_panel.anchor_right = 0.0
	_cp_panel.anchor_top = 0.5
	_cp_panel.anchor_bottom = 0.5
	_cp_panel.offset_left = 0.0
	_cp_panel.offset_right = _cp_panel_w
	_cp_panel.offset_top = -135.0
	_cp_panel.offset_bottom = -25.0
	_cp_panel.z_index = BoardZ.TOAST
	_cp_panel.position.x = -_cp_panel_w
	_layout.add_child(_cp_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_cp_panel.add_child(vbox)

	# Opponent row (top: CP | Threat)
	var opp_row := HBoxContainer.new()
	_cp_opp_cp_label = Label.new()
	_cp_opp_cp_label.text = "0"
	_cp_opp_cp_label.add_theme_font_size_override("font_size", 14)
	_cp_opp_cp_label.add_theme_color_override("font_color", Color(0.4, 0.8, 1.0))
	_cp_opp_cp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cp_opp_cp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	opp_row.add_child(_cp_opp_cp_label)
	_cp_opp_threat_label = Label.new()
	_cp_opp_threat_label.text = "0"
	_cp_opp_threat_label.add_theme_font_size_override("font_size", 14)
	_cp_opp_threat_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.3))
	_cp_opp_threat_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cp_opp_threat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	opp_row.add_child(_cp_opp_threat_label)
	vbox.add_child(opp_row)

	# Separator
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 6)
	vbox.add_child(sep)

	# Local player row (bottom — Threat | CP, mirrored from opponent)
	var local_row := HBoxContainer.new()
	_cp_local_threat_label = Label.new()
	_cp_local_threat_label.text = "0"
	_cp_local_threat_label.add_theme_font_size_override("font_size", 14)
	_cp_local_threat_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.3))
	_cp_local_threat_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cp_local_threat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	local_row.add_child(_cp_local_threat_label)
	_cp_local_cp_label = Label.new()
	_cp_local_cp_label.text = "0"
	_cp_local_cp_label.add_theme_font_size_override("font_size", 14)
	_cp_local_cp_label.add_theme_color_override("font_color", Color(0.4, 0.8, 1.0))
	_cp_local_cp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cp_local_cp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	local_row.add_child(_cp_local_cp_label)
	vbox.add_child(local_row)

	# Toggle button above Log button
	_cp_toggle_btn = Button.new()
	_cp_toggle_btn.text = tr("STR_GB_CP")
	_cp_toggle_btn.custom_minimum_size = Vector2(50, 75)
	_cp_toggle_btn.anchor_left = 0.0
	_cp_toggle_btn.anchor_right = 0.0
	_cp_toggle_btn.anchor_top = 0.5
	_cp_toggle_btn.anchor_bottom = 0.5
	var cp_pad_l := maxf(4.0, _layout.safe_area.left)
	_cp_toggle_btn.offset_left = cp_pad_l
	_cp_toggle_btn.offset_top = -117.0
	_cp_toggle_btn.offset_right = cp_pad_l + 50.0
	_cp_toggle_btn.offset_bottom = -42.0
	_cp_toggle_btn.grow_vertical = Control.GROW_DIRECTION_BOTH
	_cp_toggle_btn.add_theme_font_size_override("font_size", 15)
	_cp_toggle_btn.z_index = BoardZ.TOAST_TOGGLE
	_cp_toggle_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_apply_tab_style(_cp_toggle_btn, "left")
	_cp_toggle_btn.pressed.connect(_toggle_cp)
	_layout.add_child(_cp_toggle_btn)


func _toggle_cp() -> void:
	_cp_open = not _cp_open

	if _cp_tween and _cp_tween.is_valid():
		_cp_tween.kill()
	_cp_tween = create_tween()
	_cp_tween.set_ease(Tween.EASE_OUT)
	_cp_tween.set_trans(Tween.TRANS_CUBIC)

	var cp_pad := maxf(4.0, _layout.safe_area.left)
	if _cp_open:
		_cp_tween.tween_property(_cp_panel, "position:x", 0.0, 0.25)
		_cp_tween.parallel().tween_property(_cp_toggle_btn, "offset_left", _cp_panel_w + cp_pad, 0.25)
		_cp_tween.parallel().tween_property(_cp_toggle_btn, "offset_right", _cp_panel_w + 50.0 + cp_pad, 0.25)
	else:
		_cp_tween.tween_property(_cp_panel, "position:x", -_cp_panel_w, 0.25)
		_cp_tween.parallel().tween_property(_cp_toggle_btn, "offset_left", cp_pad, 0.25)
		_cp_tween.parallel().tween_property(_cp_toggle_btn, "offset_right", cp_pad + 50.0, 0.25)


## Refreshes the CP tray's counter-power and threat figures: on every board
## sync while the mobile layout shows. `displays`:
## the session's MatchView.seat_displays() from the caller's sync, asked here
## when not passed.
func sync_cp(displays: Array[MatchView.SeatDisplay] = []) -> void:
	if not _cp_opp_cp_label:
		return
	if displays.is_empty():
		displays = _session.match.seat_displays()
	var lid: int = _table.viewer()
	# Head-to-head only (an All Together table has no mobile layout); -1
	# before the view is bound, which must not wrap to the last seat.
	var oid: int = _table.head_to_head_opponent_seat(lid)
	if lid >= 0 and lid < displays.size() and displays[lid].player:
		_cp_local_cp_label.text = NumberFormat.thousands(displays[lid].cp_total())
		_cp_local_threat_label.text = NumberFormat.thousands(displays[lid].threat_total())
	if oid >= 0 and oid < displays.size() and displays[oid].player:
		_cp_opp_cp_label.text = NumberFormat.thousands(displays[oid].cp_total())
		_cp_opp_threat_label.text = NumberFormat.thousands(displays[oid].threat_total())


## Moves the turn tracker from the hidden right column into the right tray.
func build_tracker() -> void:
	# Move the TurnTracker out of the hidden RightSpacer into a right-side tray
	var tracker := _board.get_node("VBoxContainer/BoardArea/RightSpacer/TurnTracker") as VBoxContainer
	var turn_label_margin := _board.get_node("VBoxContainer/BoardArea/RightSpacer/TurnLabelMargin")

	# Create a panel to hold the tracker
	var panel := PanelContainer.new()
	panel.name = "MobileTrackerPanel"
	var panel_bg := StyleBoxFlat.new()
	panel_bg.bg_color = Color(0.08, 0.08, 0.12, 0.95)
	panel_bg.corner_radius_top_left = 10
	panel_bg.corner_radius_bottom_left = 10
	panel.add_theme_stylebox_override("panel", panel_bg)
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.05
	panel.anchor_bottom = 0.85
	panel.offset_left = -140.0
	panel.offset_right = 0.0
	panel.z_index = BoardZ.TOAST
	# Start off-screen: shift offsets right by 140px
	panel.offset_left = 0.0
	panel.offset_right = 140.0
	_layout.add_child(panel)
	_tracker_panel = panel

	# VBox inside the panel to stack turn label + tracker
	var vbox := VBoxContainer.new()
	panel.add_child(vbox)

	# Move turn label into the vbox first
	turn_label_margin.get_parent().remove_child(turn_label_margin)
	vbox.add_child(turn_label_margin)

	# Move tracker into the vbox
	tracker.get_parent().remove_child(tracker)
	vbox.add_child(tracker)
	tracker.visible = true

	# Toggle button pinned to the right edge
	_tracker_toggle_btn = Button.new()
	_tracker_toggle_btn.text = tr("STR_GB_TURNS")
	_tracker_toggle_btn.custom_minimum_size = Vector2(50, 75)
	_tracker_toggle_btn.anchor_left = 1.0
	_tracker_toggle_btn.anchor_right = 1.0
	_tracker_toggle_btn.anchor_top = 0.5
	_tracker_toggle_btn.anchor_bottom = 0.5
	var trk_pad_r := maxf(4.0, _layout.safe_area.right)
	_tracker_toggle_btn.offset_left = - (trk_pad_r + 50.0)
	_tracker_toggle_btn.offset_top = -38.0
	_tracker_toggle_btn.offset_right = - trk_pad_r
	_tracker_toggle_btn.offset_bottom = 37.0
	_tracker_toggle_btn.grow_vertical = Control.GROW_DIRECTION_BOTH
	_tracker_toggle_btn.add_theme_font_size_override("font_size", 12)
	_tracker_toggle_btn.z_index = BoardZ.TOAST_TOGGLE
	_tracker_toggle_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_apply_tab_style(_tracker_toggle_btn, "right")
	_tracker_toggle_btn.pressed.connect(_toggle_tracker)
	_layout.add_child(_tracker_toggle_btn)


func _toggle_tracker() -> void:
	var panel := _tracker_panel
	if not panel:
		return
	_tracker_open = not _tracker_open

	if _tracker_tween and _tracker_tween.is_valid():
		_tracker_tween.kill()
	_tracker_tween = create_tween()
	_tracker_tween.set_ease(Tween.EASE_OUT)
	_tracker_tween.set_trans(Tween.TRANS_CUBIC)

	var trk_pad := maxf(4.0, _layout.safe_area.right)
	if _tracker_open:
		# Slide panel on-screen: offsets go to normal position
		_tracker_tween.tween_property(panel, "offset_left", - (140.0 + trk_pad), 0.25)
		_tracker_tween.parallel().tween_property(panel, "offset_right", -trk_pad, 0.25)
		_tracker_tween.parallel().tween_property(_tracker_toggle_btn, "offset_left", - (190.0 + trk_pad), 0.25)
		_tracker_tween.parallel().tween_property(_tracker_toggle_btn, "offset_right", - (140.0 + trk_pad), 0.25)
	else:
		# Slide panel off-screen to the right
		_tracker_tween.tween_property(panel, "offset_left", 0.0, 0.25)
		_tracker_tween.parallel().tween_property(panel, "offset_right", 140.0, 0.25)
		_tracker_tween.parallel().tween_property(_tracker_toggle_btn, "offset_left", - (trk_pad + 50.0), 0.25)
		_tracker_tween.parallel().tween_property(_tracker_toggle_btn, "offset_right", -trk_pad, 0.25)


func set_tracker_open(open: bool) -> void:
	if _tracker_open != open:
		_toggle_tracker()


func is_tracker_open() -> bool:
	return _tracker_open


func cp_toggle_button() -> Button:
	return _cp_toggle_btn


func log_toggle_button() -> Button:
	return _log_toggle_btn


func tracker_toggle_button() -> Button:
	return _tracker_toggle_btn


## Keeps the tabs clear of the safe area's sides, an open tray's included:
## when the insets arrive after the trays were built. A no-op before that.
func place() -> void:
	# Log toggle button
	var log_pad := maxf(4.0, _layout.safe_area.left)
	if _log_toggle_btn:
		if not _log_open:
			_log_toggle_btn.offset_left = log_pad
			_log_toggle_btn.offset_right = log_pad + 50.0
		else:
			_log_toggle_btn.offset_left = 320.0 + log_pad
			_log_toggle_btn.offset_right = 370.0 + log_pad
	# CP toggle button (above log button)
	if _cp_toggle_btn:
		if not _cp_open:
			_cp_toggle_btn.offset_left = log_pad
			_cp_toggle_btn.offset_right = log_pad + 50.0
		else:
			_cp_toggle_btn.offset_left = _cp_panel_w + log_pad
			_cp_toggle_btn.offset_right = _cp_panel_w + 50.0 + log_pad
	# Tracker toggle button
	var trk_pad := maxf(4.0, _layout.safe_area.right)
	if _tracker_toggle_btn:
		if not _tracker_open:
			_tracker_toggle_btn.offset_left = - (trk_pad + 50.0)
			_tracker_toggle_btn.offset_right = - trk_pad
		else:
			_tracker_toggle_btn.offset_left = - (190.0 + trk_pad)
			_tracker_toggle_btn.offset_right = - (140.0 + trk_pad)


func _apply_tab_style(btn: Button, edge_side: String) -> void:
	var bg_color := Color(0.2, 0.3, 0.5, 0.85)
	var hover_color := Color(0.25, 0.35, 0.55, 0.85)
	var pressed_color := Color(0.15, 0.25, 0.45, 0.85)
	var radius := 14
	var flush_on_left: bool = edge_side == "left"

	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		match state_name:
			"normal": sb.bg_color = bg_color
			"hover": sb.bg_color = hover_color
			"pressed": sb.bg_color = pressed_color
		# Rounded on the side facing inward (where content expands from)
		sb.corner_radius_top_left = 0 if flush_on_left else radius
		sb.corner_radius_bottom_left = 0 if flush_on_left else radius
		sb.corner_radius_top_right = radius if flush_on_left else 0
		sb.corner_radius_bottom_right = radius if flush_on_left else 0
		btn.add_theme_stylebox_override(state_name, sb)
	var sb_disabled := StyleBoxFlat.new()
	sb_disabled.bg_color = Color(0.3, 0.3, 0.3, 0.5)
	sb_disabled.corner_radius_top_left = 0 if flush_on_left else radius
	sb_disabled.corner_radius_bottom_left = 0 if flush_on_left else radius
	sb_disabled.corner_radius_top_right = radius if flush_on_left else 0
	sb_disabled.corner_radius_bottom_right = radius if flush_on_left else 0
	btn.add_theme_stylebox_override("disabled", sb_disabled)
