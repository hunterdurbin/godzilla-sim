class_name ChoicePanel
extends PanelContainer

## The choice prompt's panel (ChoiceAsk, through AskContext.show_choice_panel
## and SelectionController.open_choice_panel): one unified panel on the
## right edge, its prompt header inside, a button per option (with the
## option's card thumb) in a column that scrolls when there are more options
## than fit, and the controller's Select hint row. Presentation only: a
## button press, hover and unhover are signalled with the option's index; a
## press is the open ask's gesture (BoardInputRouter.choice_option_pressed),
## and SelectionController turns a hover into its feedback from the option's
## card and board location (`card_id`, `source_ref`), held here for it
## (hunterdurbin/godzilla-sim-issue-tracker#259).
##
## Built hidden from no scene: `build` once, then add it to the tree. Node
## names (`ChoiceInner/ChoiceHeader`, `ChoiceContainer`, `SelectHintRow`)
## are read by ChoicePanelGeometryTest; BoardTargets resolves the panel as
## `ChoicePanel`.

## Option `index` was pressed (a click; the pad presses through
## SelectionController.press_choice_button).
signal option_pressed(index: int)
## The pointer or the controller cursor (which synthesizes the button's
## mouse_entered) rests on option `index`, or real focus reached it.
signal option_hovered(index: int)
signal option_unhovered(index: int)

const PANEL_WIDTH := 380.0 # 360 scroll + 20 stylebox margins
const PANEL_MARGINS := 20.0
const HEADER_EST := 30.0
const PER_BUTTON_EST := 64.0

## The option buttons, in option order.
var buttons: Array[Button] = []
## The column holding the buttons.
var container: VBoxContainer = null
## The Select-toggle glyph hint (self-hides in pointer / mobile mode).
var hint_row: OverlayHintRow = null

var _scroll: ScrollContainer = null
var _card_ids: Array[String] = []
var _source_refs: Array = []
var _bottom_y: float = 0.0
var _max_height: float = 0.0
var _hint_target: String = "?" # last rendered select-toggle target


## Builds the panel: `prompt` and `option_texts` as shown (translated),
## `card_ids` each option's card ("" for none), `source_refs` each option's
## board location (card_location_ref dict, {} for none), its bottom edge at
## `bottom_y` (canvas y), the touch-sized buttons of the mobile layout when
## `mobile`.
func build(prompt: String, option_texts: Array[String], card_ids: Array[String], source_refs: Array,
		bottom_y: float, mobile: bool) -> void:
	name = "ChoicePanel"
	_card_ids = card_ids.duplicate()
	_source_refs = source_refs.duplicate()
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.06, 0.07, 0.10, 0.9)
	panel_style.set_corner_radius_all(8)
	panel_style.content_margin_left = 10
	panel_style.content_margin_right = 10
	panel_style.content_margin_top = 10
	panel_style.content_margin_bottom = 10
	add_theme_stylebox_override("panel", panel_style)
	z_index = BoardZ.CHOICE

	# Explicitly position the rect with its BOTTOM edge at bottom_y — do not
	# rely on grow directions (a min-size overflow expands DOWNWARD from the
	# anchor point, which is how the panel ended up over/below the screen).
	_bottom_y = bottom_y
	_max_height = bottom_y - 120.0 # room for the header + top margin
	var est_height: float = minf(option_texts.size() * PER_BUTTON_EST + 12.0, _max_height)
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = -6.0 - PANEL_WIDTH
	offset_right = -6.0
	offset_top = bottom_y - (est_height + HEADER_EST + PANEL_MARGINS)
	offset_bottom = bottom_y

	var inner := VBoxContainer.new()
	inner.name = "ChoiceInner"
	inner.add_theme_constant_override("separation", 6)
	add_child(inner)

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

	for i in range(option_texts.size()):
		var btn := Button.new()
		btn.text = option_texts[i]
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.custom_minimum_size.x = 340
		btn.custom_minimum_size.y = 60 if mobile else 0
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if mobile:
			btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		# Card art thumb (deck-list-style top crop; strategy = upright center
		# square) so the player can see WHICH card each ability belongs to.
		if i < card_ids.size() and not card_ids[i].is_empty():
			var thumb := OverlayGridUtil.get_choice_thumb(card_ids[i])
			if thumb:
				btn.icon = thumb
				btn.expand_icon = true
				btn.add_theme_constant_override("icon_max_width", 48)
				btn.custom_minimum_size.y = maxf(btn.custom_minimum_size.y, 56.0)
		# Preview retarget + board attention pulse follow the hovered/focused
		# option (both no-op when the option has no card/location behind it).
		btn.mouse_entered.connect(option_hovered.emit.bind(i))
		btn.focus_entered.connect(option_hovered.emit.bind(i))
		btn.mouse_exited.connect(option_unhovered.emit.bind(i))
		btn.focus_exited.connect(option_unhovered.emit.bind(i))
		btn.pressed.connect(option_pressed.emit.bind(i))
		container.add_child(btn)
		buttons.append(btn)


func _ready() -> void:
	# After the first layout pass, shrink-wrap to the buttons' real (wrapped)
	# height — no gap under the last button — and re-pin the bottom edge.
	# Armed at the end of this frame, so the fit runs on the NEXT frame's
	# process_frame: a panel opened from an RPC (MultiplayerAPI polls before
	# this frame's process_frame) would otherwise measure its buttons
	# before any layout, at zero width (wrapped tall).
	_arm_fit.call_deferred()


func _arm_fit() -> void:
	if not is_inside_tree():
		return # Closed in the frame it opened
	# One-shot: a panel freed first drops the connection.
	get_tree().process_frame.connect(_fit, CONNECT_ONE_SHOT)


## Enables the options at `offered`, disables the rest.
func offer(offered: Array[int]) -> void:
	for i in range(buttons.size()):
		buttons[i].disabled = i not in offered


## Option `index`'s card (base id), "" for none.
func card_id(index: int) -> String:
	return _card_ids[index] if index >= 0 and index < _card_ids.size() else ""


## Option `index`'s board location (card_location_ref dict), {} for none.
func source_ref(index: int) -> Dictionary:
	if index < 0 or index >= _source_refs.size():
		return {}
	var ref: Variant = _source_refs[index]
	return ref if ref is Dictionary else {}


## The option `btn` answers, -1 for a button not this panel's.
func option_of(btn: BaseButton) -> int:
	return buttons.find(btn)


## Keeps the Select glyph naming its DESTINATION (`target`:
## GamepadBoardNav.select_toggle_target — "board" from the choice column,
## "effects" while roaming, "" when the toggle is unavailable). Fired on
## every nav move — only rebuilds the row when the destination flips.
func show_select_hint(target: String) -> void:
	if hint_row == null or not is_instance_valid(hint_row) or target == _hint_target:
		return
	_hint_target = target
	if target.is_empty():
		hint_row.set_hints([] as Array[Dictionary])
		hint_row.visible = false
		return
	var key := "STR_GB_HINT_BOARD" if target == "board" else "STR_GB_HINT_EFFECTS"
	hint_row.set_hints([{"action": &"pad_chat", "text": tr(key)}] as Array[Dictionary])


## Next frame: match the scroll viewport to the laid-out button column so the
## panel hugs its content (capped at the max height — beyond that it
## scrolls), keeping the BOTTOM edge pinned so the panel grows upward.
func _fit() -> void:
	# After a layout pass the buttons have real (wrapped) sizes; the
	# combined minimum size is the floor in case layout hasn't settled.
	if is_queued_for_deletion():
		return
	var measured: float = maxf(container.size.y, container.get_combined_minimum_size().y)
	var content_h: float = minf(measured + 2.0, _max_height)
	_scroll.custom_minimum_size.y = content_h
	# Panel height = header + scroll content + margins/separation, all covered
	# by the PanelContainer's combined minimum once the scroll min is set.
	var panel_h: float = get_combined_minimum_size().y
	offset_top = _bottom_y - panel_h
	offset_bottom = _bottom_y
