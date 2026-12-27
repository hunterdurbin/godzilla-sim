class_name MobileLayout
extends Node

## The phone layout: a runtime restyle of the desktop GameBoard. This is the
## composer (hunterdurbin/godzilla-sim-issue-tracker#310): it widens the
## board, builds its parts in order and keeps what is left over, the "..."
## menu, the board-view toggle, the phase label, the hand button stacks and
## the overlays' touch sizes. The parts are its child nodes, and callers
## call them directly (`GameBoard.mobile.fab.set_shown(vis)`), never through
## a forwarder here:
##   fab        MobileFab       the "+" and the action buttons
##   trays      MobileTrays     the log, CP and tracker trays
##   chat_bar   MobileChatBar   the chat field above the on-screen keyboard
##   safe_area  MobileSafeArea  the insets chrome keeps clear of
##
## The bridge below resolves the board widgets it restyles. All the chrome
## built at runtime, the parts' too, sits directly under this node, in the
## order `apply_mobile_layout` builds it: GUI picking is tree order
## (tests/ui/MobileChromeTest). The eventual end state (phase 2) is a
## dedicated MobileGameBoard.tscn variant scene replacing this restyling.

@onready var fab: MobileFab = $MobileFab
@onready var trays: MobileTrays = $MobileTrays
@onready var chat_bar: MobileChatBar = $MobileChatBar
@onready var safe_area: MobileSafeArea = $MobileSafeArea

var _board: Node
var _table: TableView

# --- Mobile state ---
## Whether this board shows the phone layout: the one answer to "is this
## the mobile layout?". Set once while the board readies, before the deferred
## `apply_mobile_layout`; false at an All Together table.
var is_mobile_layout: bool = false
var _mobile_phase_label: Label = null
enum MobileBoardView {LOCAL_ENLARGED, OPPONENT_ENLARGED, BALANCED}
var _mobile_board_view: int = MobileBoardView.LOCAL_ENLARGED
var _mobile_view_toggle_btn: Button = null
var _mobile_menu_btn: Button = null
var _mobile_menu_panel: Control = null
var _mobile_menu_backdrop: ColorRect = null
var _mobile_menu_open: bool = false
var _mobile_sound_button: Button = null
var _mobile_music_button: Button = null


func _ready() -> void:
	_board = get_parent()
	_table = BoardModule.find_table(self)


# --- Board bridge: state/helpers still owned elsewhere ---
var btn_bug_report: Button:
	get: return _board.btn_bug_report
var btn_concede: Button:
	get: return _board.btn_concede
var btn_main_menu: Button:
	get: return _board.btn_main_menu
var btn_sound_toggle: Button:
	get: return _board.btn_sound_toggle
var btn_music_toggle: Button:
	get: return _board.btn_music_toggle
var btn_export_log: Button:
	get: return _board.btn_export_log
var btn_rematch: Button:
	get: return _board.btn_rematch
var btn_end_menu: Button:
	get: return _board.btn_end_menu
var hand_toggle_button: Button:
	get: return _board.hand_toggle_button
var sort_hand_button: Button:
	get: return _board.sort_hand_button
var opponent_hand_toggle_button: Button:
	get: return _board.opponent_hand_toggle_button
var opponent_sort_hand_button: Button:
	get: return _board.opponent_sort_hand_button
var deck_search_skip: Button:
	get: return _board.deck_search_skip
var deck_search_dont_evolve: Button:
	get: return _board.deck_search_dont_evolve
var deck_search_show_all: CheckButton:
	get: return _board.deck_search_show_all
var deck_search_stacked: CheckButton:
	get: return _board.deck_search_stacked
var deck_search_view_board: Button:
	get: return _board.deck_search_view_board
var deck_arrange_confirm: Button:
	get: return _board.deck_arrange_confirm
var deck_arrange_view_board: Button:
	get: return _board.deck_arrange_view_board
var card_pool_select_skip: Button:
	get: return _board.card_pool_select_skip
var card_pool_select_confirm: Button:
	get: return _board.card_pool_select_confirm
var card_pool_select_show_all: CheckButton:
	get: return _board.card_pool_select_show_all
var card_pool_select_stacked: CheckButton:
	get: return _board.card_pool_select_stacked
var card_pool_select_view_board: Button:
	get: return _board.card_pool_select_view_board
var discard_view_close: Button:
	get: return _board.discard_view_close
var discard_view_stacked: CheckButton:
	get: return _board.discard_view_stacked
var monster_deck_view_close: Button:
	get: return _board.monster_deck_view_close
var monster_deck_view_stacked: CheckButton:
	get: return _board.monster_deck_view_stacked
var zone_stack_view_close: Button:
	get: return _board.zone_stack_view_close

# --- The phone layout: its build, the "..." menu, and the calls the board makes ---

## Restyles the desktop board into the phone layout. Once, deferred, after
## `is_mobile_layout` is set.
func apply_mobile_layout() -> void:
	# --- 1. Safe area insets (iOS notch/dynamic island, Android cutouts) ---
	# Must be computed FIRST so all button positioning can use safe_area.
	safe_area.apply()

	# --- 2. Expand board to use full width ---
	var left_spacer := _board.get_node("VBoxContainer/BoardArea/LeftSpacer")
	left_spacer.visible = false
	var right_spacer := _board.get_node("VBoxContainer/BoardArea/RightSpacer")
	right_spacer.visible = false
	var board_column := _board.get_node("VBoxContainer/BoardArea/BoardColumn")
	board_column.size_flags_stretch_ratio = 1.0

	# --- 3. Reserve bottom space for action panel, eliminate top spacer ---
	_board.get_node("VBoxContainer/TopSpacer").custom_minimum_size.y = 0
	_board.get_node("VBoxContainer/BottomSpacer").custom_minimum_size.y = 100

	# --- 3b. Constrain divider width to board content ---
	var divider := board_column.get_node("Divider") as ColorRect
	divider.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_update_mobile_divider.call_deferred()
	# Mobile is Head-to-head only: All Together is hidden there
	# (hunterdurbin/godzilla-sim-issue-tracker#211 row 22).
	for pboard in _board.player_boards:
		pboard.resized.connect(_update_mobile_divider.call_deferred)

	# --- 4. Board view sizing + toggle button ---
	_apply_mobile_board_view()
	_setup_mobile_view_toggle()

	# --- 5. Log panel as slide-out tray on the left ---
	trays.build_log()

	# --- 5a. Floating chat input bar that docks above the on-screen keyboard ---
	chat_bar.build()

	# --- 5b. CP/Threat tray above log button ---
	trays.build_cp()

	# --- 6. Hide card hover preview (mobile uses tap-to-zoom) ---
	_board.look.hide_card_preview()

	# --- 7. Touch-friendly action panel (full width at bottom) ---
	fab.build()

	# --- 8. Compact utility buttons into menu popup ---
	_apply_mobile_utility_buttons()

	# --- 9. Reposition hand button stacks ---
	_apply_mobile_hand_button_stacks()

	# --- 10. Widen overlay panels ---
	_apply_mobile_overlays()

	# --- 11. Phase indicator in top-right + turn tracker tray on right ---
	_create_mobile_phase_label()
	trays.build_tracker()

	# --- 12. Reposition action prompt ---
	_apply_mobile_action_prompt()

	# --- 13. Re-position hands for wider board ---
	_board.layout.position_hands()

	# --- 14. Retry safe area after a brief delay ---
	# DisplayServer may not report safe area until the display is fully initialized.
	# If we got zeros, retry shortly so floating buttons get repositioned.
	if safe_area.is_unset():
		get_tree().create_timer(0.2).timeout.connect(_retry_safe_area_insets, CONNECT_ONE_SHOT)


func _apply_split_pill_style(left_btn: Button, right_btn: Button, height: float, radius: float) -> void:
	var bg_color := Color(0.2, 0.3, 0.5, 0.9)
	var hover_color := Color(0.25, 0.35, 0.55, 0.9)
	var pressed_color := Color(0.15, 0.25, 0.45, 0.9)

	for btn: Button in [left_btn, right_btn]:
		var is_left: bool = btn == left_btn
		btn.custom_minimum_size.y = height
		for state_name in ["normal", "hover", "pressed"]:
			var sb := StyleBoxFlat.new()
			match state_name:
				"normal": sb.bg_color = bg_color
				"hover": sb.bg_color = hover_color
				"pressed": sb.bg_color = pressed_color
			sb.corner_radius_top_left = int(radius) if is_left else 0
			sb.corner_radius_bottom_left = int(radius) if is_left else 0
			sb.corner_radius_top_right = 0 if is_left else int(radius)
			sb.corner_radius_bottom_right = 0 if is_left else int(radius)
			btn.add_theme_stylebox_override(state_name, sb)


func _apply_mobile_utility_buttons() -> void:
	# Hide individual utility buttons — replaced by a single menu popup
	btn_bug_report.visible = false
	btn_concede.visible = false
	btn_main_menu.visible = false
	btn_sound_toggle.visible = false
	btn_music_toggle.visible = false
	btn_export_log.visible = false
	var restart: Button = _board.system_menu.restart_lesson_button
	if restart:
		restart.visible = false

	# Create a styled menu button in the top-right corner
	_mobile_menu_btn = Button.new()
	_mobile_menu_btn.text = "..."
	_mobile_menu_btn.anchor_left = 1.0
	_mobile_menu_btn.anchor_right = 1.0
	_mobile_menu_btn.anchor_top = 0.0
	_mobile_menu_btn.anchor_bottom = 0.0
	var menu_pad_r := maxf(20.0, safe_area.right + 4.0)
	var menu_pad_t := maxf(40.0, safe_area.top + 24.0)
	_mobile_menu_btn.offset_left = - (menu_pad_r + 58.0)
	_mobile_menu_btn.offset_top = menu_pad_t
	_mobile_menu_btn.offset_right = - menu_pad_r
	_mobile_menu_btn.offset_bottom = menu_pad_t + 55.0
	_mobile_menu_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_mobile_menu_btn.custom_minimum_size.y = 55
	_mobile_menu_btn.add_theme_font_size_override("font_size", 20)
	_mobile_menu_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_mobile_menu_btn.z_index = BoardZ.MOBILE_CHROME
	_apply_mobile_menu_pill_style(_mobile_menu_btn)
	_mobile_menu_btn.pressed.connect(_toggle_mobile_menu)
	add_child(_mobile_menu_btn)

	# Backdrop: dims screen when menu is open
	_mobile_menu_backdrop = ColorRect.new()
	_mobile_menu_backdrop.color = Color(0, 0, 0, 0.4)
	_mobile_menu_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mobile_menu_backdrop.z_index = BoardZ.HUD
	_mobile_menu_backdrop.visible = false
	_mobile_menu_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_mobile_menu_backdrop.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			_close_mobile_menu()
	)
	add_child(_mobile_menu_backdrop)

	# Panel with large option buttons
	_mobile_menu_panel = VBoxContainer.new()
	_mobile_menu_panel.anchor_left = 1.0
	_mobile_menu_panel.anchor_right = 1.0
	_mobile_menu_panel.anchor_top = 0.0
	_mobile_menu_panel.anchor_bottom = 0.0
	var panel_w := 200.0
	var btn_h := 55.0
	var gap := 6.0
	var panel_top := menu_pad_t + 55.0 + 8.0
	_mobile_menu_panel.offset_left = - (menu_pad_r + panel_w)
	_mobile_menu_panel.offset_right = - menu_pad_r
	_mobile_menu_panel.offset_top = panel_top
	_mobile_menu_panel.offset_bottom = panel_top + (btn_h + gap) * 4.0
	_mobile_menu_panel.add_theme_constant_override("separation", int(gap))
	_mobile_menu_panel.z_index = BoardZ.CHOICE
	_mobile_menu_panel.visible = false
	_mobile_menu_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_mobile_menu_panel)

	var sys: SystemMenuController = _board.system_menu
	# The match's or a lesson's items (SystemMenuController.menu_items).
	for item: Array in sys.menu_items():
		var btn := Button.new()
		btn.text = item[0]
		btn.custom_minimum_size.y = btn_h
		btn.add_theme_font_size_override("font_size", 18)
		btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		_apply_mobile_menu_pill_style(btn)
		if item[1] == sys.on_main_menu_pressed:
			sys.add_leave_button(btn)
		btn.pressed.connect(func():
			# Leaving an online match can wait: the menu stays up, since
			# its button says what for.
			if item[1] != sys.on_main_menu_pressed or not _board.session.table.has_remote_seats():
				_close_mobile_menu()
			(item[1] as Callable).call()
		)
		_mobile_menu_panel.add_child(btn)

	# Sound toggle in mobile menu
	var sound_btn := Button.new()
	sound_btn.text = sys.sound_label()
	sound_btn.custom_minimum_size.y = btn_h
	sound_btn.add_theme_font_size_override("font_size", 18)
	sound_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_apply_mobile_menu_pill_style(sound_btn)
	sound_btn.pressed.connect(sys.on_sound_toggle_pressed)
	_mobile_menu_panel.add_child(sound_btn)
	_mobile_sound_button = sound_btn

	# Music toggle in mobile menu
	var music_btn := Button.new()
	music_btn.text = sys.music_label()
	music_btn.custom_minimum_size.y = btn_h
	music_btn.add_theme_font_size_override("font_size", 18)
	music_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_apply_mobile_menu_pill_style(music_btn)
	music_btn.pressed.connect(sys.on_music_toggle_pressed)
	_mobile_menu_panel.add_child(music_btn)
	_mobile_music_button = music_btn

	# Expand panel height for the extra buttons
	_mobile_menu_panel.offset_bottom += (btn_h + gap) * 2

	# Controller: the open panel is a modal focus context (the board cursor
	# parks while it is up and returns to sys_menu on close) with a fully
	# pinned vertical wrap mesh — left/right self-loop so the geometric
	# auto-neighbor can't escape onto board chrome.
	GamepadHelper.register_modal(_mobile_menu_panel)
	var menu_opts: Array[Button] = []
	for child in _mobile_menu_panel.get_children():
		if child is Button:
			menu_opts.append(child)
	for i in menu_opts.size():
		var opt := menu_opts[i]
		GamepadHelper.make_pad_focusable(opt)
		var prev := menu_opts[(i - 1 + menu_opts.size()) % menu_opts.size()]
		var next := menu_opts[(i + 1) % menu_opts.size()]
		opt.focus_neighbor_top = opt.get_path_to(prev)
		opt.focus_neighbor_bottom = opt.get_path_to(next)
		opt.focus_previous = opt.get_path_to(prev)
		opt.focus_next = opt.get_path_to(next)
		opt.focus_neighbor_left = opt.get_path_to(opt)
		opt.focus_neighbor_right = opt.get_path_to(opt)

	# Hand toggle/sort buttons — fire on touch-down
	for btn: Button in [hand_toggle_button, sort_hand_button,
			opponent_hand_toggle_button, opponent_sort_hand_button]:
		btn.custom_minimum_size.y = 60
		btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS

	# Minimize chip — fire on touch-down (sizing/clearance handled in show_chip)
	_board.look.minimize_chip.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS

	# End game buttons
	btn_rematch.custom_minimum_size.y = 60
	btn_rematch.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn_end_menu.custom_minimum_size.y = 60
	btn_end_menu.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS


func _apply_mobile_menu_pill_style(btn: Button) -> void:
	var bg_color := Color(0.2, 0.3, 0.5, 0.9)
	var hover_color := Color(0.25, 0.35, 0.55, 0.9)
	var pressed_color := Color(0.15, 0.25, 0.45, 0.9)
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		match state_name:
			"normal": sb.bg_color = bg_color
			"hover": sb.bg_color = hover_color
			"pressed": sb.bg_color = pressed_color
		sb.corner_radius_top_left = 15
		sb.corner_radius_top_right = 15
		sb.corner_radius_bottom_left = 15
		sb.corner_radius_bottom_right = 15
		btn.add_theme_stylebox_override(state_name, sb)


func _toggle_mobile_menu() -> void:
	if _mobile_menu_open:
		_close_mobile_menu()
	else:
		_open_mobile_menu()


## B/ESC closes the "..." menu. Acts on the LEADING face of the cancel press
## (raw button / pad_cancel / ui_cancel — whichever lands first) and swallows
## the twins so the board's ui_cancel ladder can't also fire; the swallow
## check runs before the open gate so a twin arriving after the close still
## dies here instead of leaking to the ladder.
func _input(event: InputEvent) -> void:
	if not is_mobile_layout:
		return
	# Unconditional: the twin of the press that closed the menu arrives after
	# _mobile_menu_open is already false (scene _input runs BEFORE the
	# GamepadHelper autoload's root-stage kill, so it must die here).
	if GamepadHelper.is_swallowed_cancel(event):
		get_viewport().set_input_as_handled()
		return
	if not _mobile_menu_open:
		return
	if not GamepadHelper.is_cancel_press(event):
		return
	GamepadHelper.swallow_cancel_twins()
	_close_mobile_menu()
	get_viewport().set_input_as_handled()


func _open_mobile_menu() -> void:
	_mobile_menu_open = true
	_mobile_menu_backdrop.visible = true
	_mobile_menu_panel.visible = true


func _close_mobile_menu() -> void:
	_mobile_menu_open = false
	_mobile_menu_backdrop.visible = false
	_mobile_menu_panel.visible = false


func _update_mobile_divider() -> void:
	var divider := _board.get_node("VBoxContainer/BoardArea/BoardColumn/Divider") as ColorRect
	# Use the wider of the two boards' LayoutContainer widths
	var lc1 := _board.board_for(0).get_node("LayoutContainer") as Control
	var lc2 := _board.board_for(1).get_node("LayoutContainer") as Control
	var w := maxf(lc1.size.x, lc2.size.x)
	if w > 0.0:
		divider.custom_minimum_size.x = w


## The enlarged / balanced split of the two boards; their labels scale
## with the heights it gives them (PlayerBoard, BoardTextScale).
func _apply_mobile_board_view() -> void:
	var local_board: Control = _board.board_for(_table.viewer())
	# Head-to-head only: an All Together table has no mobile layout.
	var opponent_board: Control = _board.board_for(_table.head_to_head_opponent_seat())
	match _mobile_board_view:
		MobileBoardView.LOCAL_ENLARGED:
			local_board.size_flags_stretch_ratio = 0.62
			opponent_board.size_flags_stretch_ratio = 0.38
		MobileBoardView.OPPONENT_ENLARGED:
			local_board.size_flags_stretch_ratio = 0.38
			opponent_board.size_flags_stretch_ratio = 0.62
		MobileBoardView.BALANCED:
			local_board.size_flags_stretch_ratio = 0.5
			opponent_board.size_flags_stretch_ratio = 0.5


func _setup_mobile_view_toggle() -> void:
	_mobile_view_toggle_btn = Button.new()
	_mobile_view_toggle_btn.custom_minimum_size = Vector2(55, 60)
	# Anchored to bottom-left — positioned dynamically in BoardLayoutController.position_hands()
	_mobile_view_toggle_btn.anchor_left = 0.0
	_mobile_view_toggle_btn.anchor_right = 0.0
	_mobile_view_toggle_btn.anchor_top = 1.0
	_mobile_view_toggle_btn.anchor_bottom = 1.0
	_mobile_view_toggle_btn.z_index = BoardZ.MOBILE_VIEW_TOGGLE
	_mobile_view_toggle_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_mobile_view_toggle_btn.pressed.connect(_cycle_mobile_board_view)
	add_child(_mobile_view_toggle_btn)
	# Apply pill style matching the hand buttons
	var bg_color := Color(0.2, 0.3, 0.5, 0.9)
	var hover_color := Color(0.25, 0.35, 0.55, 0.9)
	var pressed_color := Color(0.15, 0.25, 0.45, 0.9)
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		match state_name:
			"normal": sb.bg_color = bg_color
			"hover": sb.bg_color = hover_color
			"pressed": sb.bg_color = pressed_color
		sb.corner_radius_top_left = 15
		sb.corner_radius_top_right = 15
		sb.corner_radius_bottom_left = 15
		sb.corner_radius_bottom_right = 15
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		_mobile_view_toggle_btn.add_theme_stylebox_override(state_name, sb)
	# Draw the icon via a custom draw callback
	_mobile_view_toggle_btn.draw.connect(_draw_board_view_icon)
	_mobile_view_toggle_btn.queue_redraw()


func _cycle_mobile_board_view() -> void:
	_mobile_board_view = (_mobile_board_view + 1) % 3
	_apply_mobile_board_view()
	_mobile_view_toggle_btn.queue_redraw()


func _draw_board_view_icon() -> void:
	var btn := _mobile_view_toggle_btn
	if not btn:
		return
	var w := btn.size.x
	var h := btn.size.y
	var pad := 12.0
	var gap := 3.0
	var box_w := w - pad * 2.0
	var total_h := h - pad * 2.0
	var top_ratio: float
	var bot_ratio: float
	match _mobile_board_view:
		MobileBoardView.LOCAL_ENLARGED:
			top_ratio = 0.35 # opponent = small
			bot_ratio = 0.65 # you = large
		MobileBoardView.OPPONENT_ENLARGED:
			top_ratio = 0.65 # opponent = large
			bot_ratio = 0.35 # you = small
		_:
			top_ratio = 0.5
			bot_ratio = 0.5
	var top_h := (total_h - gap) * top_ratio
	var bot_h := (total_h - gap) * bot_ratio
	var x := pad
	var color := Color(0.85, 0.85, 0.85)
	# Top box (opponent)
	btn.draw_rect(Rect2(x, pad, box_w, top_h), color, false, 1.5)
	# Bottom box (you)
	btn.draw_rect(Rect2(x, pad + top_h + gap, box_w, bot_h), color, false, 1.5)


func _apply_mobile_hand_button_stacks() -> void:
	# Stacks are dynamically positioned in BoardLayoutController.position_hands() on mobile,
	# placed to the left of the hand / opponent board. Set anchors to 0,0
	# for absolute offset positioning.
	var hand_stack := _board.get_node("HandButtonStack") as HBoxContainer
	hand_stack.anchor_left = 0.0
	hand_stack.anchor_right = 0.0
	hand_stack.anchor_top = 0.0
	hand_stack.anchor_bottom = 0.0
	hand_stack.grow_horizontal = Control.GROW_DIRECTION_END
	hand_stack.z_index = BoardZ.CHOICE
	hand_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var opp_stack := _board.get_node("OpponentHandButtonStack") as HBoxContainer
	opp_stack.anchor_left = 0.0
	opp_stack.anchor_right = 0.0
	opp_stack.anchor_top = 0.0
	opp_stack.anchor_bottom = 0.0
	opp_stack.grow_horizontal = Control.GROW_DIRECTION_END
	opp_stack.z_index = BoardZ.CHOICE
	opp_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Apply split-pill styling: [▲|Sort] / [▼|Sort]
	_apply_split_pill_style(hand_toggle_button, sort_hand_button, 60.0, 15.0)
	_apply_split_pill_style(opponent_hand_toggle_button, opponent_sort_hand_button, 60.0, 15.0)


func _apply_mobile_action_prompt() -> void:
	# Position action prompt in bottom-left, capped at 25% screen width.
	# Grows vertically upward if text wraps.
	var prompt := _board.get_node("ActionPrompt") as PanelContainer
	var pad_l := maxf(20.0, safe_area.left + 4.0)
	prompt.anchor_left = 0.0
	prompt.anchor_right = 0.25
	prompt.anchor_top = 1.0
	prompt.anchor_bottom = 1.0
	prompt.offset_left = pad_l
	prompt.offset_top = -186.0
	prompt.offset_right = 0.0
	prompt.offset_bottom = -160.0
	prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	prompt.z_index = BoardZ.CHOICE


func _apply_mobile_overlays() -> void:
	# Increase scroll deadzone so touch scrolling doesn't accidentally tap cards
	for scroll_path in [
		"DeckSearchOverlay/DeckSearchPanel/VBox/ScrollContainer",
		"DiscardViewOverlay/DiscardViewPanel/VBox/ScrollContainer",
		"MonsterDeckViewOverlay/MonsterDeckViewPanel/VBox/ScrollContainer",
		"ZoneStackViewOverlay/ZoneStackViewPanel/VBox/ScrollContainer",
		"CardSelectOverlay/CardSelectPanel/VBox/ContentContainer/PoolPanel/PoolVBox/ScrollContainer",
		"CardSelectOverlay/CardSelectPanel/VBox/ContentContainer/SelectionPanel/SelectionVBox/ScrollContainer",
	]:
		var sc: ScrollContainer = get_node_or_null(scroll_path)
		if sc:
			sc.scroll_deadzone = 40

	# Touch-friendly close/skip/confirm buttons
	for btn: Button in [deck_search_skip, deck_search_dont_evolve, discard_view_close, monster_deck_view_close,
			zone_stack_view_close, deck_arrange_confirm, deck_arrange_view_board,
			deck_search_view_board, card_pool_select_skip, card_pool_select_confirm,
			card_pool_select_view_board]:
		btn.custom_minimum_size.y = 55
		btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS

	# Touch-friendly CheckButton toggles
	for cb: CheckButton in [deck_search_show_all, deck_search_stacked,
			discard_view_stacked, monster_deck_view_stacked,
			card_pool_select_show_all, card_pool_select_stacked]:
		cb.custom_minimum_size.y = 55
		cb.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS


func _create_mobile_phase_label() -> void:
	_mobile_phase_label = Label.new()
	_mobile_phase_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mobile_phase_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_mobile_phase_label.add_theme_font_size_override("font_size", 13)
	_mobile_phase_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3, 1.0))
	# Top-right corner
	_mobile_phase_label.anchor_left = 0.5
	_mobile_phase_label.anchor_right = 1.0
	_mobile_phase_label.anchor_top = 0.0
	_mobile_phase_label.anchor_bottom = 0.0
	var phase_pad_r := maxf(60.0, safe_area.right + 50.0) # Leave room for "..." menu button
	var phase_pad_t := maxf(20.0, safe_area.top + 4.0)
	_mobile_phase_label.offset_left = 0.0
	_mobile_phase_label.offset_top = phase_pad_t
	_mobile_phase_label.offset_right = - phase_pad_r
	_mobile_phase_label.offset_bottom = phase_pad_t + 18.0
	_mobile_phase_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mobile_phase_label.z_index = BoardZ.MOBILE_CHROME
	add_child(_mobile_phase_label)


func _retry_safe_area_insets() -> void:
	safe_area.apply()
	if safe_area.is_unset():
		return # Still no safe area data — nothing to update
	# Reposition all floating elements with the now-available safe area insets
	var pad_l := maxf(20.0, safe_area.left + 4.0)
	fab.place()
	trays.place()
	# Board view toggle button — positioned dynamically in BoardLayoutController.position_hands()
	# Menu button + panel (top-right)
	if _mobile_menu_btn:
		var menu_pad := maxf(20.0, safe_area.right + 4.0)
		var menu_pad_t := maxf(40.0, safe_area.top + 24.0)
		_mobile_menu_btn.offset_left = - (menu_pad + 58.0)
		_mobile_menu_btn.offset_right = - menu_pad
		_mobile_menu_btn.offset_top = menu_pad_t
		_mobile_menu_btn.offset_bottom = menu_pad_t + 55.0
	if _mobile_menu_panel:
		var menu_pad2 := maxf(20.0, safe_area.right + 4.0)
		var menu_pad_t2 := maxf(40.0, safe_area.top + 24.0)
		var panel_top := menu_pad_t2 + 55.0 + 8.0
		_mobile_menu_panel.offset_left = - (menu_pad2 + 200.0)
		_mobile_menu_panel.offset_right = - menu_pad2
		_mobile_menu_panel.offset_top = panel_top
	# Phase label (top-right)
	if _mobile_phase_label:
		var phase_pad := maxf(60.0, safe_area.right + 50.0)
		var phase_pad_t := maxf(20.0, safe_area.top + 4.0)
		_mobile_phase_label.offset_right = - phase_pad
		_mobile_phase_label.offset_top = phase_pad_t
	# Action prompt — width capped at 25% via anchor_right
	var prompt := get_node_or_null("ActionPrompt") as PanelContainer
	if prompt:
		prompt.offset_left = pad_l
		prompt.offset_right = 0.0
	# Hand button stacks update via BoardLayoutController.position_hands
	_board.layout.position_hands()


## Puts the board-view toggle just above `hand_stack`, left-aligned with it:
## whenever the mobile hand button stack moves. A no-op before the mobile
## layout builds the toggle.
func place_view_toggle_above(hand_stack: Control) -> void:
	if _mobile_view_toggle_btn == null:
		return
	var view_gap := 16.0
	var view_w := 55.0
	var view_h := 60.0
	_mobile_view_toggle_btn.offset_left = hand_stack.offset_left
	_mobile_view_toggle_btn.offset_right = hand_stack.offset_left + view_w
	_mobile_view_toggle_btn.offset_bottom = hand_stack.offset_top - view_gap
	_mobile_view_toggle_btn.offset_top = _mobile_view_toggle_btn.offset_bottom - view_h


## Sets the compact phase label's text (turn, player, phase): on each phase
## change. A no-op before the mobile layout builds the label.
func set_phase_text(text: String) -> void:
	if _mobile_phase_label:
		_mobile_phase_label.text = text


## The menu panel's Sound button text: after each sound volume change. A
## no-op before the mobile menu is built.
func set_sound_label(text: String) -> void:
	if _mobile_sound_button:
		_mobile_sound_button.text = text


## The menu panel's Music button text: after each music volume change. A
## no-op before the mobile menu is built.
func set_music_label(text: String) -> void:
	if _mobile_music_button:
		_mobile_music_button.text = text


# Runtime-built chrome buttons, resolved by BoardTargets.ui_button for
# the sys_* nav ids (mobile layout only).
func menu_button() -> Button:
	return _mobile_menu_btn


func view_toggle_button() -> Button:
	return _mobile_view_toggle_btn


