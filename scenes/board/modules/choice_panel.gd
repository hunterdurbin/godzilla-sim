class_name ChoicePanel
extends Node

## The choice prompt's panel (ChoiceAsk, through AskContext), public as
## `GameBoard.choice_panel`: one unified panel on the right edge, its prompt
## header inside, a button per option (with the option's card thumb) in a
## column that scrolls when there are more options than fit, and the
## controller's Select hint row. `open` puts it up and `close` takes it
## down, with what the board does around it: the action button rows hide,
## the log dims, the card behind an option is previewed (CardPreviews) and
## its place on the board pulses while the option is hovered. Presentation
## only: a button press is the open ask's gesture
## (BoardInputRouter.choice_option_pressed).
##
## The panel control is built new for each choice. BoardTargets resolves it
## as `ChoicePanel` (`control`).

const PANEL_WIDTH := 380.0 # 360 scroll + 20 stylebox margins
const PANEL_MARGINS := 20.0
const HEADER_EST := 30.0
const PER_BUTTON_EST := 64.0

## The open choice's option buttons, in option order; [] with none open.
var buttons: Array[Button] = []
## The column holding the buttons; null with none open.
var container: VBoxContainer = null
## The Select-toggle glyph hint (self-hides in pointer / mobile mode); null
## with none open.
var hint_row: OverlayHintRow = null

var _board: Node
## The panel on the board; null with none open.
var _panel: PanelContainer = null
var _scroll: ScrollContainer = null
## Each option's card (base id, "" for none) and board location
## (card_location_ref dict, {} for none), for the hover feedback.
var _card_ids: Array[String] = []
var _source_refs: Array = []
var _bottom_y: float = 0.0
var _max_height: float = 0.0
var _hint_target: String = "?" # last rendered select-toggle target


func _ready() -> void:
	_board = get_parent()
	# Sibling module: its _ready order is not guaranteed relative to ours.
	_connect_nav.call_deferred()


func _connect_nav() -> void:
	var nav: Node = _board.get_node_or_null("GamepadBoardNav")
	if nav:
		nav.nav_state_changed.connect(_refresh_select_hint)


## Shows the panel for `options` under the header `prompt` (as the
## player reads them), in place of an open one: `card_ids` each option's card (""
## for none), `source_refs` each option's board location (card_location_ref
## dict, {} for none). The action button rows hide so only the options
## show; the prompt row stays the caller's (the header is in the panel).
func open(options: Array[String], prompt: String, card_ids: Array[String], source_refs: Array) -> void:
	close()
	_board.set_action_buttons_visible(false)
	_bottom_y = _bottom_edge()
	_card_ids = card_ids.duplicate()
	_source_refs = source_refs.duplicate()

	# Small preview above the prompt panel of the card the choice belongs to,
	# following the hovered / focused option.
	var first_card_id := ""
	for cid in card_ids:
		if not cid.is_empty():
			first_card_id = cid
			break
	_board.card_previews.show_option(first_card_id)

	_build(prompt, options)
	add_child(_panel)
	# After the first layout pass, shrink-wrap to the buttons' real (wrapped)
	# height — no gap under the last button — and re-pin the bottom edge.
	# Armed at the end of this frame, so the fit runs on the NEXT frame's
	# process_frame: a panel opened from an RPC (MultiplayerAPI polls before
	# this frame's process_frame) would otherwise measure its buttons
	# before any layout, at zero width (wrapped tall).
	_arm_fit.call_deferred(_panel.get_instance_id())
	_board.log_chat.set_prompt_dim(true)


## Takes the panel down and brings the action button rows back; nothing
## when none is open.
func close() -> void:
	if _panel == null:
		return
	# Out of the tree now, so a choice opened in the same frame starts clean.
	remove_child(_panel)
	_panel.queue_free()
	_panel = null
	_scroll = null
	container = null
	hint_row = null
	buttons = []
	_hint_target = "?"
	_board.card_previews.clear_row()
	_board.action_prompt_panel.visible = false
	_board.highlights.set_card_attention({}, false)
	_board.log_chat.set_prompt_dim(false)
	_board.set_action_buttons_visible(true)


## The panel control, null with none open.
func control() -> Control:
	return _panel


## Enables the options at `offered`, disables the rest.
func offer(offered: Array[int]) -> void:
	for i in range(buttons.size()):
		buttons[i].disabled = i not in offered


## The option `btn` answers, -1 for a button not this panel's.
func option_of(btn: BaseButton) -> int:
	return buttons.find(btn)


## The panel's bottom edge (canvas y): clear of the mobile bottom bar and
## always above the hand toggle / sort buttons. Reads the BUTTONS
## themselves: the desktop layout hides HandButtonStack and reparents them
## to the board root, so the container's rect says nothing about where they
## are.
func _bottom_edge() -> float:
	var viewport_h: float = _board.get_viewport_rect().size.y
	var bottom_y := viewport_h - (130.0 if _board.mobile.is_mobile_layout else 12.0)
	for btn: Button in [_board.hand_toggle_button, _board.sort_hand_button]:
		if btn and btn.visible:
			bottom_y = minf(bottom_y, btn.get_global_rect().position.y - 8.0)
	return bottom_y


## Builds `_panel`, its bottom edge at `_bottom_y`, the buttons touch-sized
## at the mobile layout.
func _build(prompt: String, options: Array[String]) -> void:
	var mobile: bool = _board.mobile.is_mobile_layout
	_panel = PanelContainer.new()
	_panel.name = "Panel"
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.06, 0.07, 0.10, 0.9)
	panel_style.set_corner_radius_all(8)
	panel_style.content_margin_left = 10
	panel_style.content_margin_right = 10
	panel_style.content_margin_top = 10
	panel_style.content_margin_bottom = 10
	_panel.add_theme_stylebox_override("panel", panel_style)
	_panel.z_index = BoardZ.CHOICE

	# Explicitly position the rect with its BOTTOM edge at _bottom_y — do not
	# rely on grow directions (a min-size overflow expands DOWNWARD from the
	# anchor point, which is how the panel ended up over/below the screen).
	_max_height = _bottom_y - 120.0 # room for the header + top margin
	var est_height: float = minf(options.size() * PER_BUTTON_EST + 12.0, _max_height)
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 0.0
	_place_right_edge(-6.0)
	_panel.offset_top = _bottom_y - (est_height + HEADER_EST + PANEL_MARGINS)
	_panel.offset_bottom = _bottom_y

	var inner := VBoxContainer.new()
	inner.name = "ChoiceInner"
	inner.add_theme_constant_override("separation", 6)
	_panel.add_child(inner)

	var header := Label.new()
	header.name = "ChoiceHeader"
	header.text = prompt
	header.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_theme_font_size_override("font_size", 15)
	header.add_theme_color_override("font_color", Color(1.0, 1.0, 0.5))
	inner.add_child(header)

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(360.0, est_height)
	inner.add_child(_scroll)

	# Controller affordance: Select cycles the cursor between the choice
	# column and the board (self-hides in pointer/mobile mode).
	hint_row = OverlayHintRow.new()
	hint_row.name = "SelectHintRow"
	inner.add_child(hint_row)

	container = VBoxContainer.new()
	container.name = "ChoiceContainer"
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.add_theme_constant_override("separation", 4)
	_scroll.add_child(container)

	for i in range(options.size()):
		var btn := Button.new()
		btn.text = options[i]
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.custom_minimum_size.x = 340
		btn.custom_minimum_size.y = 60 if mobile else 0
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if mobile:
			btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		# Card art thumb (deck-list-style top crop; strategy = upright center
		# square) so the player can see WHICH card each ability belongs to.
		if i < _card_ids.size() and not _card_ids[i].is_empty():
			var thumb := OverlayGridUtil.get_choice_thumb(_card_ids[i])
			if thumb:
				btn.icon = thumb
				btn.expand_icon = true
				btn.add_theme_constant_override("icon_max_width", 48)
				btn.custom_minimum_size.y = maxf(btn.custom_minimum_size.y, 56.0)
		# Preview retarget + board attention pulse follow the hovered/focused
		# option (both no-op when the option has no card/location behind it).
		btn.mouse_entered.connect(_on_option_hovered.bind(i))
		btn.focus_entered.connect(_on_option_hovered.bind(i))
		btn.mouse_exited.connect(_on_option_unhovered.bind(i))
		btn.focus_exited.connect(_on_option_unhovered.bind(i))
		btn.pressed.connect(_board.input_router.choice_option_pressed.bind(i))
		container.add_child(btn)
		buttons.append(btn)


## The pointer or the controller cursor (which synthesizes the button's
## mouse_entered) rests on option `index`, or real focus reached it.
func _on_option_hovered(index: int) -> void:
	if _panel == null:
		return
	if index < _card_ids.size():
		_board.card_previews.follow_option(_card_ids[index])
	var ref := _source_ref(index)
	if not ref.is_empty():
		_board.highlights.set_card_attention(ref, true)


func _on_option_unhovered(index: int) -> void:
	if _panel == null:
		return
	var ref := _source_ref(index)
	if not ref.is_empty():
		_board.highlights.set_card_attention(ref, false)


## Option `index`'s board location, {} for none.
func _source_ref(index: int) -> Dictionary:
	if index >= _source_refs.size():
		return {}
	var ref: Variant = _source_refs[index]
	return ref if ref is Dictionary else {}


## Keeps the Select glyph naming its DESTINATION
## (GamepadBoardNav.select_toggle_target: "board" from the choice column,
## "effects" while roaming, "" when the toggle is unavailable). Fired on
## every nav move; only rebuilds the row when the destination flips.
func _refresh_select_hint() -> void:
	if _panel == null:
		return
	var nav: Node = _board.get_node_or_null("GamepadBoardNav")
	var target: String = nav.select_toggle_target() if nav else ""
	if target == _hint_target:
		return
	_hint_target = target
	if target.is_empty():
		hint_row.set_hints([] as Array[Dictionary])
		hint_row.visible = false
		return
	var key := "STR_GB_HINT_BOARD" if target == "board" else "STR_GB_HINT_EFFECTS"
	hint_row.set_hints([{"action": &"pad_chat", "text": tr(key)}] as Array[Dictionary])


## Arms the next frame's fit of the panel `panel_id` (its instance id).
func _arm_fit(panel_id: int) -> void:
	if _is_open_panel(panel_id): # else closed in the frame it opened
		get_tree().process_frame.connect(_fit.bind(panel_id), CONNECT_ONE_SHOT)


## Whether the panel of instance id `panel_id` is still the open one.
func _is_open_panel(panel_id: int) -> bool:
	return _panel != null and _panel.get_instance_id() == panel_id


## Next frame: match the scroll viewport to the laid-out button column so the
## panel hugs its content (capped at the max height — beyond that it
## scrolls), keeping the BOTTOM edge pinned so the panel grows upward. One
## that grows up to the mobile layout's "Turns" tab, drawn over it, moves
## left of the tab.
func _fit(panel_id: int) -> void:
	if not _is_open_panel(panel_id):
		return
	# After a layout pass the buttons have real (wrapped) sizes; the
	# combined minimum size is the floor in case layout hasn't settled.
	var measured: float = maxf(container.size.y, container.get_combined_minimum_size().y)
	var content_h: float = minf(measured + 2.0, _max_height)
	_scroll.custom_minimum_size.y = content_h
	# Panel height = header + scroll content + margins/separation, all covered
	# by the PanelContainer's combined minimum once the scroll min is set.
	var panel_h: float = _panel.get_combined_minimum_size().y
	_panel.offset_top = _bottom_y - panel_h
	_panel.offset_bottom = _bottom_y
	var tab: Button = _board.mobile.trays.tracker_toggle_button() if _board.mobile.is_mobile_layout else null
	if tab != null and tab.is_visible_in_tree() and tab.get_global_rect().end.y > _panel.offset_top:
		_place_right_edge(tab.get_global_rect().position.x - _board.get_viewport_rect().size.x - 6.0)


## The panel's right edge, as an offset from the screen's; its width stays.
func _place_right_edge(offset: float) -> void:
	_panel.offset_left = offset - PANEL_WIDTH
	_panel.offset_right = offset
