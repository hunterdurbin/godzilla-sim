class_name CardZoomOverlayUI
extends ColorRect

## Full-screen card zoom overlay with touch pinch-to-zoom / drag-to-pan,
## trackpad magnify, and click/tap dismiss. Its screen (the board through
## LookController, the replay viewer) delegates _input events here via
## handle_input() so the dismissal/blocking semantics keep their exact
## priority over the rest of that screen's input handling.

const CARD_SCENE: PackedScene = preload("res://scenes/cards/Card.tscn")
const PINCH_MAX_SCALE: float = 3.0
const ZOOM_DRAG_DEADZONE: float = 20.0

# Analog stick pan/zoom (left stick pans, right stick up/down zooms, R3
# rotates 90°). Polled from raw controller_* actions in _process —
# GamepadInput suppresses the left-stick pad_nav_* injection while the
# overlay is visible (dpad still browses the modifier rows).
const STICK_PAN_SPEED: float = 900.0 # screen px/s at full deflection
const STICK_ZOOM_RATE: float = 1.8 # scale multiplier per second at full deflection
const STICK_DEADZONE: float = 0.25 # analog deadzone (finer than the action's 0.5)
const ROTATE_TWEEN_SEC: float = 0.15

@onready var _container: CenterContainer = $CardContainer
@onready var _sources_panel: PanelContainer = $ModifierSourcesPanel
@onready var _sources_header: Label = $ModifierSourcesPanel/Margin/Layout/Header
@onready var _sources_scroll: ScrollContainer = $ModifierSourcesPanel/Margin/Layout/Scroll
@onready var _sources_list: VBoxContainer = $ModifierSourcesPanel/Margin/Layout/Scroll/ModifierList

const SOURCE_PREVIEW_SIZE := Vector2(72, 101)
const PANEL_BG := Color(0.06, 0.07, 0.10, 0.9)
const ROW_BG := Color(1.0, 1.0, 1.0, 0.04)
const ROW_BG_OPPONENT := Color(0.5, 0.3, 0.7, 0.22)
const HEADER_COLOR := Color(0.85, 0.85, 0.9)
const SECTION_COLOR := Color(0.55, 0.58, 0.68)
## Controller row-highlight border (matches the card attention highlight).
const HIGHLIGHT_BORDER := Color(0.25, 0.85, 1.0)
const NAME_COLOR := Color(0.72, 0.72, 0.8)
const NAME_COLOR_OPPONENT := Color(0.78, 0.62, 0.95)
const AMOUNT_GOOD := Color(0.4, 0.9, 0.5)
const AMOUNT_BAD := Color(0.95, 0.45, 0.4)
const AMOUNT_NEUTRAL := Color(0.88, 0.88, 0.93)

## Sections in display order: [tr key, stats included].
const SECTIONS := [
	["STR_ZOOM_MOD_SEC_POWER", ["cp_no_engage", "cp_var_base", "cp", "cp_double"]],
	# A battle card's "add … counter power to your total" (EBP05-022): the
	# total's, not this card's counter power, so not under Power.
	["STR_ZOOM_MOD_SEC_TOTAL", ["cp_total"]],
	["STR_ZOOM_MOD_SEC_COST", ["play_rank", "zone_play_rank"]],
	["STR_ZOOM_MOD_SEC_RANK", ["field_rank"]],
	["STR_ZOOM_MOD_SEC_THREAT", ["threat_var_base", "threat"]],
]

## Variable-base rows ("this card's counter power/threat level X is ..."):
## rendered unsigned and neutral (they state the base value, not a delta),
## labeled by stat instead of source, no source-card thumbnail. Cards with a
## fixed printed stat get no base row — that value is on the card art.
const BASE_STATS := {
	"cp_var_base": "STR_ZOOM_MOD_BASE_POWER",
	"threat_var_base": "STR_ZOOM_MOD_BASE_THREAT",
}

## Set by the board: called with a source template id when a modifier row is
## clicked, so the zoom can re-target onto the source card.
var on_source_clicked: Callable = Callable()

# Row hitboxes for manual click routing (the panel is MOUSE_FILTER_IGNORE so
# the overlay's dismiss/pinch input priority stays untouched).
var _source_rows: Array = [] # of {"control": Control, "source": String, "style": StyleBoxFlat}

# Controller cursor over _source_rows (-1 = none); same manual-routing style
# as the mouse hitboxes — rows never take real focus, so the grid card behind
# the zoom keeps its focus for when the zoom closes.
var _row_highlight: int = -1

## Set by the board: called after the zoom closes (resets slot input state
## so no timers or pending clicks carry over).
var on_hidden: Callable = Callable()

# Badge-hide toggle: an eyeball button above the "Active modifiers" panel
# that clears the on-card badges (play cost, base power/threat) so the
# printed card text stays readable. Resets to visible on every new zoom.
# The sources panel itself is unaffected.
const EYE_OPEN_ICON: Texture2D = preload("res://assets/icons/eye_open.svg")
const EYE_CLOSED_ICON: Texture2D = preload("res://assets/icons/eye_closed.svg")
var _badge_toggle: PanelContainer
var _badge_toggle_icon: TextureRect
var _badges_hidden: bool = false
var _zoomed_card: Control = null

# Pinch-to-zoom / pan state (touch only)
var _pinch_active: bool = false
var _pinch_used: bool = false # True after any pinch — suppress dismiss until next fresh tap
var _pinch_start_distance: float = 0.0
var _pinch_start_scale: float = 1.0
var _pinch_touches: Dictionary = {} # index → position
var _shown_frame: int = -1 # Frame when overlay was shown (ignore dismiss for 2 frames)
var _dragging: bool = false # Single-finger drag active
var _drag_start: Vector2 = Vector2.ZERO # Touch start position for deadzone check

# R3 rotation state: quarter turns accumulate; the tween chases the target.
var _rotation_deg: float = 0.0
var _rotation_tween: Tween


var _hints: OverlayHintRow


func _ready() -> void:
	visible = false
	z_index = BoardZ.CARD_ZOOM
	set_process(false)
	# Visibility (not show_card/hide_zoom) drives the stick polling and the
	# nav suppression: the board also hides the overlay by setting visible
	# directly, which would leak a claim keyed to hide_zoom().
	visibility_changed.connect(_on_visibility_changed)
	gui_input.connect(_on_gui_input)
	BoardModule.bind_match_reset(self, _on_match_reset)
	_hints = OverlayHintRow.new()
	_hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hints)
	# Panel styling matches the effect-stack/choice panels (dark navy, radius 8).
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.set_corner_radius_all(8)
	_sources_panel.add_theme_stylebox_override("panel", style)
	_sources_header.add_theme_font_size_override("font_size", 15)
	_sources_header.add_theme_color_override("font_color", HEADER_COLOR)
	_build_badge_toggle()


## A rematch (the session's match_reset): hidden, the zoom closed.
func _on_match_reset() -> void:
	hide()


func _on_visibility_changed() -> void:
	var vis := is_visible_in_tree()
	set_process(vis)
	GamepadInput.set_stick_nav_suppressed(vis)


func _notification(what: int) -> void:
	# Safety net: never leave the left stick claimed if the overlay is freed
	# while visible (scene teardown mid-zoom).
	if what == NOTIFICATION_EXIT_TREE:
		GamepadInput.set_stick_nav_suppressed(false)


## Analog stick pan/zoom while the overlay is visible (set_process tracks
## visibility). Raw-axis polling: works with no pad connected (axes read 0)
## and doesn't ride the board's handle_input delegation.
func _process(delta: float) -> void:
	var pan := Input.get_vector(&"controller_lstick_left", &"controller_lstick_right",
			&"controller_lstick_up", &"controller_lstick_down", STICK_DEADZONE)
	if pan != Vector2.ZERO:
		# Grab-style, matching touch drag: the stick drags the card itself,
		# so stick right slides the card right.
		_container.position += pan * STICK_PAN_SPEED * delta
	var zoom := Input.get_vector(&"controller_rstick_left", &"controller_rstick_right",
			&"controller_rstick_up", &"controller_rstick_down", STICK_DEADZONE).y
	if zoom != 0.0:
		# Stick up (negative y) zooms in; exponential so the rate stays
		# proportional to the current scale.
		_apply_zoom(pow(STICK_ZOOM_RATE, -zoom * delta))
	if Input.is_action_just_pressed(&"controller_stick_press_r"):
		_rotate_card()


## R3: quarter-turn the whole zoomed view clockwise. Rotation lives on the
## container (like scale/pan), so it composes with a strategy card's baked
## -90° wrapper and pan stays screen-aligned. The target angle accumulates
## unnormalized (rapid presses keep spinning the same way; hide resets it).
func _rotate_card() -> void:
	_rotation_deg += 90.0
	_container.pivot_offset = _container.size / 2.0
	if _rotation_tween != null and _rotation_tween.is_valid():
		_rotation_tween.kill()
	_rotation_tween = create_tween()
	_rotation_tween.tween_property(_container, "rotation_degrees", _rotation_deg, ROTATE_TWEEN_SEC) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## Eyeball pill that toggles the zoomed card's badges. MOUSE_FILTER_IGNORE
## like the rest of the overlay — presses are routed manually (see
## _handle_toggle_press) so the dismiss/pinch input priority stays untouched.
func _build_badge_toggle() -> void:
	_badge_toggle = PanelContainer.new()
	_badge_toggle.visible = false
	_badge_toggle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	_badge_toggle.add_theme_stylebox_override("panel", style)
	_badge_toggle_icon = TextureRect.new()
	_badge_toggle_icon.texture = EYE_OPEN_ICON
	_badge_toggle_icon.custom_minimum_size = Vector2(24, 24)
	_badge_toggle_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_badge_toggle_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_toggle.add_child(_badge_toggle_icon)
	add_child(_badge_toggle)


## Sit the eyeball directly above the "Active modifiers" panel (left-aligned
## with it); with no panel (badges but no modifier entries), fall back to the
## panel's usual right-edge spot. Deferred from show_card so the panel's
## dynamic height has settled.
func _position_badge_toggle() -> void:
	if not _badge_toggle.visible:
		return
	_badge_toggle.reset_size()
	var tsize := _badge_toggle.size
	if _sources_panel.visible:
		var rect := _sources_panel.get_global_rect()
		_badge_toggle.global_position = Vector2(rect.position.x, rect.position.y - tsize.y - 8.0)
	else:
		_badge_toggle.global_position = Vector2(size.x - tsize.x - 20.0, (size.y - tsize.y) / 2.0)


func show_card(card_data: Dictionary, play_cost_modifier: int = 0, modifier_entries: Array = [], power_preview: int = 0, threat_preview: int = -1) -> void:
	OverlayGridUtil.ensure_full_rect(self)
	# Clear any existing zoomed card
	for child in _container.get_children():
		child.queue_free()
	_populate_modifier_sources(card_data, modifier_entries)
	var card: Control = CARD_SCENE.instantiate()
	if card.has_method("set_card_data_dict"):
		card.set_card_data_dict(card_data)
	if card.has_method("set_play_cost_modifier"):
		card.set_play_cost_modifier(play_cost_modifier)
	if card.has_method("set_power_preview"):
		card.set_power_preview(power_preview)
	if card.has_method("set_threat_preview"):
		card.set_threat_preview(threat_preview)
	card.is_selectable = false
	card.drag_enabled = false
	card.hover_scale = 1.0
	card.hover_lift = 0.0
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	var is_strategy: bool = card_data.get("card_type") == CardEnums.CardType.STRATEGY
	if is_strategy:
		# Strategy card: portrait 405x567 rotated -90° to appear as landscape 567x405.
		# Use a wrapper sized to the landscape dimensions so CenterContainer centers correctly.
		var portrait_size := Vector2(405, 567)
		var wrapper := Control.new()
		wrapper.custom_minimum_size = Vector2(portrait_size.y, portrait_size.x) # 567x405
		wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_container.add_child(wrapper)
		card.custom_minimum_size = Vector2.ZERO
		card.size = portrait_size
		card.pivot_offset = portrait_size / 2.0
		card.rotation = deg_to_rad(-90)
		# Center the portrait card within the landscape wrapper
		card.position = Vector2(
			(wrapper.custom_minimum_size.x - portrait_size.x) / 2.0,
			(wrapper.custom_minimum_size.y - portrait_size.y) / 2.0
		)
		wrapper.add_child(card)
	else:
		card.custom_minimum_size = Vector2(405, 567)
		_container.add_child(card)
	# Re-orient the badge after rotation was set above (strategy zoom rotates -90°).
	if card.has_method("update_play_cost_badge_layout"):
		card.update_play_cost_badge_layout()
	# Badge-hide toggle: fresh zooms always start with badges visible; only
	# offer the button when there is a badge to hide.
	_zoomed_card = card
	_badges_hidden = false
	_badge_toggle_icon.texture = EYE_OPEN_ICON
	_badge_toggle.visible = play_cost_modifier != 0 or power_preview != 0 or threat_preview >= 0
	call_deferred("_position_badge_toggle")
	_refresh_hints()
	visible = true
	_shown_frame = Engine.get_process_frames()


## The zoomed card's data; empty while no zoom shows.
func zoomed_card_data() -> Dictionary:
	return _zoomed_card.card_data if visible and is_instance_valid(_zoomed_card) else {}


## Contextual pad hints, pinned bottom-center over the dim layer.
func _refresh_hints() -> void:
	var hints: Array[Dictionary] = []
	hints.append({"action": &"pad_stick_pan", "text": tr("STR_GB_HINT_PAN")})
	hints.append({"action": &"pad_stick_zoom", "text": tr("STR_GB_HINT_ZOOM")})
	hints.append({"action": &"pad_stick_rotate", "text": tr("STR_GB_HINT_ROTATE")})
	if _sources_panel.visible:
		hints.append({"action": &"pad_confirm", "text": tr("STR_GB_HINT_SOURCE")})
	if _badge_toggle.visible:
		hints.append({"action": &"pad_inspect", "text": tr("STR_GB_HINT_BADGES")})
	hints.append({"action": &"pad_cancel", "text": tr("STR_GB_HINT_CLOSE")})
	_hints.set_hints(hints)
	_hints.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hints.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hints.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hints.offset_bottom = -16.0
	move_child(_hints, get_child_count() - 1)


func hide_zoom() -> void:
	visible = false
	_container.scale = Vector2.ONE
	_container.position = Vector2.ZERO
	if _rotation_tween != null and _rotation_tween.is_valid():
		_rotation_tween.kill()
	_rotation_deg = 0.0
	_container.rotation_degrees = 0.0
	_pinch_touches.clear()
	_pinch_active = false
	_pinch_used = false
	_dragging = false
	_zoomed_card = null
	_badge_toggle.visible = false
	for child in _container.get_children():
		child.queue_free()
	_clear_modifier_sources()
	if on_hidden.is_valid():
		on_hidden.call()


# --- Modifier sources panel ---

func _clear_modifier_sources() -> void:
	_sources_panel.visible = false
	_source_rows.clear()
	_row_highlight = -1
	for child in _sources_list.get_children():
		child.queue_free()


func _populate_modifier_sources(card_data: Dictionary, entries: Array) -> void:
	_clear_modifier_sources()
	if entries.is_empty():
		return
	var is_touch := TouchHelper.is_touch_device()
	if is_touch:
		# Bottom-center on touch so the panel doesn't fight the pinch-zoomed card.
		_sources_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_sources_panel.offset_top = -16.0
	var own_template: String = ModifierBreakdown.template_id(card_data)
	var row_count: int = 0
	var section_count: int = 0
	for section in SECTIONS:
		var groups := _grouped_section_entries(entries, section[1])
		if groups.is_empty():
			continue
		section_count += 1
		_sources_list.add_child(_make_section_header(section[0]))
		for group in groups:
			_sources_list.add_child(_make_modifier_row(group, own_template))
			row_count += 1
	# Cap the scrollable height so long lists don't overflow the screen.
	var max_h: float = get_viewport_rect().size.y * (0.4 if is_touch else 0.6)
	var est_h: float = row_count * (SOURCE_PREVIEW_SIZE.y + 14.0) + section_count * 22.0
	_sources_scroll.custom_minimum_size = Vector2(0, minf(est_h, max_h))
	_sources_scroll.scroll_vertical = 0
	_sources_panel.visible = true


## A section's entries as display groups: {stat, amount, source, source_name,
## opp, zones: Array[int]}. Every entry is its own row — each contribution
## (including multiple copies of the same card) must stay visible — EXCEPT
## zone_play_rank, where the per-zone entries are one card's alternative
## zone-specific costs, not cumulative, and merge into a single row.
func _grouped_section_entries(entries: Array, stats: Array) -> Array:
	var groups: Array = []
	var by_key: Dictionary = {}
	for e in entries:
		var stat: String = str(e.get("stat", ""))
		if not stat in stats:
			continue
		var zone: int = int(e.get("zone", -1))
		if stat == "zone_play_rank":
			var key := "%s|%s|%d" % [stat, e.get("source", ""), int(e.get("amount", 0))]
			if by_key.has(key):
				if zone >= 0:
					(by_key[key]["zones"] as Array).append(zone)
				continue
		var group := {
			"stat": stat,
			"amount": int(e.get("amount", 0)),
			"source": str(e.get("source", "")),
			"source_name": str(e.get("source_name", "")),
			"opp": bool(e.get("opp", false)),
			"src_loc": BoardLocation.read(e.get("src_loc")),
			"zones": [],
		}
		if zone >= 0:
			(group["zones"] as Array).append(zone)
		if stat == "zone_play_rank":
			by_key["%s|%s|%d" % [stat, e.get("source", ""), int(e.get("amount", 0))]] = group
		groups.append(group)
	return groups


func _make_section_header(tr_key: String) -> Label:
	var label := Label.new()
	label.text = tr(tr_key).to_upper()
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", SECTION_COLOR)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_modifier_row(group: Dictionary, own_template: String) -> Control:
	var row := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = ROW_BG_OPPONENT if group["opp"] else ROW_BG
	style.set_corner_radius_all(6)
	style.content_margin_left = 6
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	row.add_theme_stylebox_override("panel", style)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(hbox)

	var is_base_row: bool = BASE_STATS.has(str(group["stat"]))
	# "Does not engage" status row (5.16.1): no amount, no source preview.
	var is_no_engage: bool = str(group["stat"]) == "cp_no_engage"
	if not is_base_row and not is_no_engage:
		var preview := _make_source_preview(str(group["source"]))
		if preview:
			hbox.add_child(preview)

	var text_box := VBoxContainer.new()
	text_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_box.add_theme_constant_override("separation", 1)
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(text_box)

	var amount := Label.new()
	if is_no_engage:
		amount.text = tr("STR_ZOOM_MOD_NO_ENGAGE")
		amount.add_theme_color_override("font_color", AMOUNT_NEUTRAL)
	elif is_base_row:
		amount.text = "%d" % int(group["amount"])
		amount.add_theme_color_override("font_color", AMOUNT_NEUTRAL)
	else:
		amount.text = "%+d" % int(group["amount"])
		amount.add_theme_color_override("font_color",
			AMOUNT_GOOD if _is_beneficial(str(group["stat"]), int(group["amount"])) else AMOUNT_BAD)
	amount.add_theme_font_size_override("font_size", 16)
	amount.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.add_child(amount)

	var name_label := Label.new()
	if is_no_engage:
		name_label.text = tr("STR_ZOOM_MOD_NO_ENGAGE_DETAIL")
	elif is_base_row:
		name_label.text = tr(BASE_STATS[str(group["stat"])])
	elif str(group["source"]) == own_template:
		name_label.text = tr("STR_ZOOM_MOD_OWN_EFFECT")
	else:
		name_label.text = _tr_fallback("CARD_%s_NAME" % group["source"], str(group["source_name"]))
	name_label.add_theme_font_size_override("font_size", 12)
	name_label.add_theme_color_override("font_color",
		NAME_COLOR_OPPONENT if group["opp"] else NAME_COLOR)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.add_child(name_label)

	var detail := _row_detail_text(group)
	if not detail.is_empty():
		var detail_label := Label.new()
		detail_label.text = detail
		detail_label.add_theme_font_size_override("font_size", 10)
		detail_label.add_theme_color_override("font_color", SECTION_COLOR)
		detail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_box.add_child(detail_label)

	_source_rows.append({"control": row, "source": str(group["source"]), "style": style})
	return row


## Move the controller cursor to row `idx` (-1 clears): swap the row's panel
## stylebox for a bordered copy and keep it scrolled into view.
func _set_row_highlight(idx: int) -> void:
	if idx == _row_highlight:
		return
	if _row_highlight >= 0 and _row_highlight < _source_rows.size():
		var old: Dictionary = _source_rows[_row_highlight]
		(old["control"] as PanelContainer).add_theme_stylebox_override("panel", old["style"])
	_row_highlight = idx
	if idx < 0 or idx >= _source_rows.size():
		return
	var r: Dictionary = _source_rows[idx]
	var hl := (r["style"] as StyleBoxFlat).duplicate() as StyleBoxFlat
	hl.border_color = HIGHLIGHT_BORDER
	hl.set_border_width_all(2)
	(r["control"] as PanelContainer).add_theme_stylebox_override("panel", hl)
	_sources_scroll.ensure_control_visible(r["control"])


## Mini render of the source card next to its modifier (same pattern as the
## effect-prompt previews). Returns null when the template id is unknown.
func _make_source_preview(base_id: String) -> Control:
	var dict: Dictionary = CardData.get_card_by_id(base_id)
	if dict.is_empty():
		return null
	var card: Control = CARD_SCENE.instantiate()
	card.skip_effect_load = true
	card.drag_enabled = false
	card.is_selectable = false
	card.hover_scale = 1.0
	card.hover_lift = 0.0
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if card.has_method("set_card_data_dict"):
		card.set_card_data_dict(dict.duplicate(true))
	card.custom_minimum_size = SOURCE_PREVIEW_SIZE
	card.size = SOURCE_PREVIEW_SIZE
	return card


## Detail line under the source name: doubling tag, applicable-zone list for
## zone-specific costs, and the source card's board location.
func _row_detail_text(group: Dictionary) -> String:
	var parts: Array[String] = []
	if group["stat"] == "cp_double":
		parts.append(tr("STR_ZOOM_MOD_DOUBLED"))
	if group["stat"] == "cp_no_engage":
		return ""
	if group["stat"] in ["cp_var_base", "threat_var_base"]:
		# Variable printed base ("X") — resolved by the card's own effect.
		parts.append(tr("STR_ZOOM_MOD_OWN_EFFECT"))
		return " · ".join(parts)
	var zones: Array = group["zones"]
	if group["stat"] == "zone_play_rank" and not zones.is_empty():
		# Zones this cost applies in.
		if zones.size() == 1:
			parts.append(tr("STR_ZOOM_MOD_ZONE_FMT").format({"N": int(zones[0]) + 1}))
		else:
			var nums: Array[String] = []
			for z in zones:
				nums.append(str(int(z) + 1))
			parts.append(tr("STR_ZOOM_MOD_ZONES_FMT").format({"LIST": ", ".join(nums)}))
	var loc := _source_location_text(group["src_loc"])
	if not loc.is_empty():
		parts.append(loc)
	return " · ".join(parts)


## A source's BoardLocation -> localized board-location text ("" off the board).
func _source_location_text(src_loc: Dictionary) -> String:
	match BoardLocation.area_of(src_loc):
		BoardLocation.AREA_ZONE:
			return tr("STR_ZOOM_MOD_ZONE_FMT").format({"N": BoardLocation.index_of(src_loc) + 1})
		BoardLocation.AREA_MONSTER:
			return tr("STR_ZOOM_MOD_SRC_MONSTER")
		BoardLocation.AREA_STRATEGY:
			return tr("STR_ZOOM_MOD_SRC_STRATEGY")
	return ""


## Whether the modifier helps the zoomed card's owner (colors the amount).
## Cost reductions are good; power/threat/field-rank reductions are bad.
func _is_beneficial(stat: String, amount: int) -> bool:
	match stat:
		"play_rank", "zone_play_rank":
			return amount < 0
		_:
			return amount >= 0


## Route a click/tap at a screen position to a modifier row. Returns true when
## the point is inside the panel (the event is consumed either way so clicks
## on the panel never dismiss the zoom).
func _handle_panel_press(pos: Vector2) -> bool:
	if not _sources_panel.visible or not _sources_panel.get_global_rect().has_point(pos):
		return false
	for r in _source_rows:
		var control: Control = r["control"]
		if is_instance_valid(control) and control.get_global_rect().has_point(pos):
			if on_source_clicked.is_valid():
				on_source_clicked.call(r["source"])
			break
	return true


## Route a click/tap to the badge-hide toggle. Returns true when the point is
## on the pill (the press is consumed and never dismisses the zoom).
func _handle_toggle_press(pos: Vector2) -> bool:
	if not _badge_toggle.visible or not _badge_toggle.get_global_rect().has_point(pos):
		return false
	_toggle_badges()
	return true


func _toggle_badges() -> void:
	_badges_hidden = not _badges_hidden
	if is_instance_valid(_zoomed_card) and _zoomed_card.has_method("set_stat_badges_visible"):
		_zoomed_card.set_stat_badges_visible(not _badges_hidden)
	_badge_toggle_icon.texture = EYE_CLOSED_ICON if _badges_hidden else EYE_OPEN_ICON


static func _tr_fallback(key: String, fallback: String) -> String:
	var translated: String = TranslationServer.translate(key)
	return fallback if translated == key else translated


## Board _input hook. Returns true when the event was consumed (the board
## then marks it handled and stops processing).
func handle_input(event: InputEvent) -> bool:
	if not visible:
		return false

	# Controller path. Only GamepadInput-injected InputEventActions arrive
	# here (keyboard comes in as InputEventKey), so this branch is pad-only:
	# dpad up/down browses the modifier-source rows, A retargets the zoom
	# onto the highlighted source, Y toggles the badge eye. The pad_* twin
	# acts and the mirrored ui_* twin is swallowed — and directions are
	# consumed even when unused, because the grid card behind the zoom still
	# holds real focus and the ui_* mirror would crawl its mesh through the
	# zoom. B/ui_cancel is deliberately NOT consumed: the board's cancel
	# ladder is what closes the zoom (game_board._input).
	if event is InputEventAction and event.pressed:
		match event.action:
			&"pad_nav_up":
				if _sources_panel.visible and not _source_rows.is_empty():
					var prev := _source_rows.size() - 1 if _row_highlight < 0 else maxi(_row_highlight - 1, 0)
					_set_row_highlight(prev)
				return true
			&"pad_nav_down":
				if _sources_panel.visible and not _source_rows.is_empty():
					_set_row_highlight(mini(_row_highlight + 1, _source_rows.size() - 1))
				return true
			&"pad_confirm":
				if _row_highlight >= 0 and _row_highlight < _source_rows.size() \
						and on_source_clicked.is_valid():
					on_source_clicked.call(_source_rows[_row_highlight]["source"])
				return true
			&"pad_inspect":
				if _badge_toggle.visible:
					_toggle_badges()
				return true
			&"pad_nav_left", &"pad_nav_right", \
			&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_accept":
				return true

	var zoom_fresh := (Engine.get_process_frames() - _shown_frame) <= 2

	# Pinch-to-zoom and drag-to-pan on card zoom overlay (touch only)
	if event is InputEventScreenTouch:
		if event.pressed:
			if zoom_fresh:
				pass
			else:
				_pinch_touches[event.index] = event.position
				if _pinch_touches.size() == 1:
					_drag_start = event.position
					_dragging = false
				elif _pinch_touches.size() == 2:
					_dragging = false
					var points: Array = _pinch_touches.values()
					_pinch_start_distance = (points[0] as Vector2).distance_to(points[1] as Vector2)
					_pinch_start_scale = _container.scale.x
					_pinch_active = true
					_pinch_used = true
		else:
			if _pinch_touches.has(event.index):
				_pinch_touches.erase(event.index)
				if _pinch_active:
					_pinch_active = _pinch_touches.size() >= 2
				elif _pinch_touches.is_empty():
					if _pinch_used or _dragging:
						_pinch_used = false
						_dragging = false
					elif _handle_toggle_press(event.position):
						pass
					elif not _handle_panel_press(event.position):
						hide_zoom()
		return true

	if event is InputEventScreenDrag:
		var old_pos: Vector2 = _pinch_touches.get(event.index, event.position)
		_pinch_touches[event.index] = event.position
		if _pinch_active and _pinch_touches.size() >= 2:
			# Two-finger pinch zoom + pan simultaneously
			var points: Array = _pinch_touches.values()
			var keys: Array = _pinch_touches.keys()
			var other_idx: int = keys[0] if keys[1] == event.index else keys[1]
			var other_pos: Vector2 = _pinch_touches[other_idx]
			var old_midpoint: Vector2 = (old_pos + other_pos) / 2.0
			var new_midpoint: Vector2 = (_pinch_touches[event.index] + other_pos) / 2.0
			# Pan by midpoint delta
			_container.position += new_midpoint - old_midpoint
			# Zoom by distance change
			var dist: float = (points[0] as Vector2).distance_to(points[1] as Vector2)
			if _pinch_start_distance > 0.0:
				var new_scale: float = clampf(_pinch_start_scale * dist / _pinch_start_distance, 1.0, PINCH_MAX_SCALE)
				_container.scale = Vector2(new_scale, new_scale)
				_container.pivot_offset = _container.size / 2.0
		elif _pinch_touches.size() == 1:
			# Single-finger drag to pan (with deadzone)
			if not _dragging:
				if event.position.distance_to(_drag_start) > ZOOM_DRAG_DEADZONE:
					_dragging = true
			if _dragging:
				_container.position += event.position - old_pos
		return true

	# Magnify gesture (trackpad pinch) — scales card zoom
	if event is InputEventMagnifyGesture:
		_apply_zoom(event.factor)
		return true

	# Dismiss card zoom on any click (must be first — blocks input from reaching overlays behind)
	# Skip emulated mouse events on touch — ScreenTouch handler above covers dismiss
	if not zoom_fresh and event is InputEventMouseButton and event.pressed:
		# Wheel over the modifier panel scrolls it instead of dismissing.
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _sources_panel.visible and _sources_panel.get_global_rect().has_point(event.position):
				var dir: int = 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
				_sources_scroll.scroll_vertical += dir * 40
				return true
		# Clicks on the badge toggle or the modifier panel never dismiss.
		if _handle_toggle_press(event.position):
			return true
		if _handle_panel_press(event.position):
			return true
		if not TouchHelper.is_touch_device():
			hide_zoom()
		return true

	return false


func _apply_zoom(factor: float) -> void:
	var new_scale: float = clampf(_container.scale.x * factor, 1.0, PINCH_MAX_SCALE)
	_container.scale = Vector2(new_scale, new_scale)
	_container.pivot_offset = _container.size / 2.0


func _on_gui_input(event: InputEvent) -> void:
	if TouchHelper.is_touch_device():
		return # Touch dismiss handled by the board _input ScreenTouch hook
	if (Engine.get_process_frames() - _shown_frame) <= 2:
		return
	if event is InputEventMouseButton and event.pressed:
		if _handle_toggle_press(event.global_position):
			get_viewport().set_input_as_handled()
			return
		if _handle_panel_press(event.global_position):
			get_viewport().set_input_as_handled()
			return
		hide_zoom()
		get_viewport().set_input_as_handled()
