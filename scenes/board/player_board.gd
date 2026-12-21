@tool
extends Control

## Visual representation of one player's side of the board.
## Uses zones.svg as the background with anchor-based positioning matching the SVG layout.
## The LayoutContainer maintains the SVG's 1728:1008 aspect ratio within the available space.
## Mirroring for Player 2 flips all child anchors and the background texture.
##
## @tool: in the editor only _update_layout() runs (sizing LayoutContainer so the
## anchored zones resolve to visible rects — WYSIWYG). All runtime setup is skipped,
## and _apply_mirror() must NEVER run in the editor: saved flipped anchors would be
## flipped again at runtime. The editor preview always shows P1 orientation.

signal deck_clicked(player_id: int)
signal discard_clicked(player_id: int)
signal monster_deck_clicked(player_id: int)
signal zone_slot_clicked(zone_number: int, player_id: int)
signal zone_slot_right_clicked(zone_number: int, player_id: int)
signal strategy_slot_clicked(strategy_index: int, player_id: int)
signal strategy_slot_right_clicked(strategy_index: int, player_id: int)
signal card_preview_requested(data: Dictionary, play_cost_modifier: int, power_preview: int)
signal card_preview_cleared()

@export var player_id: int = 0
@export var is_mirrored: bool = false # True for player 2 (top of screen)
## Editor-only master switch for the WYSIWYG zone preview: runs the runtime
## layout in the editor so all anchored zones resolve to visible rects.
## Off restores the dormant .tscn state (zones collapse, outlines vanish).
## Ignored at runtime.
@export var editor_preview: bool = true:
	set(value):
		editor_preview = value
		if Engine.is_editor_hint() and is_node_ready():
			if editor_preview:
				_update_layout()
			else:
				_reset_editor_preview()

var card_scene: PackedScene = preload("res://scenes/cards/Card.tscn")

# SVG viewBox dimensions for aspect ratio calculation
const SVG_W := 1728.0
const SVG_H := 1008.0
## The drawn playmat's width over its height: the SVG's aspect over the
## content band `_update_layout` crops to (0.79 of the SVG's height, mirrored
## or not). A rect wider than this draws the board centred in it.
const VISIBLE_ASPECT := SVG_W / SVG_H / 0.79

## Compact density (hunterdurbin/godzilla-sim-issue-tracker#231): the font
## sizes of a board drawn small (an All Together table's shrunk opponents;
## AllTogetherLayout.COMPACT_WIDTH), by part. Values autofit down to
## COMPACT_MIN_FONT. The board's cards are card images (their names are in
## the art, no text to clip); a card's full face shows in the hover preview.
const COMPACT_FONT := {"title": 9, "value": 10, "rage": 16, "rage_threat": 11, "discard": 7, "zone": 11}
const COMPACT_MIN_FONT := 6
## The smallest font a CP / Threat value autofits down to at normal density.
const AUTOFIT_MIN_FONT := 8
var _compact: bool = false
## The scene's font size of each label compact density changes (read once
## the references are set up), and the value labels' autofit ceiling.
var _normal_fonts: Dictionary[Label, int] = {}
var _normal_value_font_size: int = 0

# Node references (set in _ready)
var zone_slots: Array[Slot] = []
var strategy_slots: Array[Slot] = []
var hand_manager: CardManager # Set externally by GameBoard
var monster_card: Control
var monster_card_zone: int = -1 # Zone index (0-7) where monster card is currently placed
var rage_label: Label
var rage_threat_label: Label
var rage_display: Control
var discard_display: Control
var monster_info_display: Control
var cp_label: Label
var threat_label: Label
## CP label tooltip naming the cards left out of the total (5.16.1) and the
## cards adding to it (EBP05-022), set by _sync_zones for _sync_info.
var _cp_total_tip: String = ""

# Card-based info displays
var _deck_display: Control = null
var _deck_card_backs: Array[Control] = []
var _deck_count_badge: Label = null
var _discard_card: Control = null
var _discard_empty_label: Label = null
var _discard_last_id: String = ""  # Track last shown card to avoid redundant updates
var _discard_count_badge: Label = null
var _monster_deck_card_backs: Array[Control] = []
var _monster_deck_count_badge: Label = null

# Card flights (FlightQueue; hunterdurbin/godzilla-sim-issue-tracker#239 row 11):
# the main deck's size in the last synced state, plus the cards the queue
# still holds on it (flights that have not left yet).
var _deck_size: int = 0
var _held_counts: Dictionary[String, int] = {}
## The discard pile in the last synced state, and the cards still flying to
## a pile (`hold_arrivals`): it shows neither until they land.
var _discard_pile: Array[Dictionary] = []
var _incoming_ids: Dictionary[String, Array] = {}
## The cards flights will take off the discard pile, not left yet
## (`hold_departures`): it keeps showing them until each takes off
## (hunterdurbin/godzilla-sim-issue-tracker#248).
var _leaving_cards: Array[Dictionary] = []
## The places flights leave and land on, by "area|index" (`flight_place`).
var _flight_places: Dictionary[String, FlightPlace] = {}
## Card backs of the deck moved by a shuffle's jostle (`jostle_deck`), and
## the jostle playing.
var _jostle: Tween = null
## Per strategy slot, the ids of the battle cards placed under its card in
## the last synced state (EBP05-058): its stack badge leaves out the ones
## still flying there (`hold_arrivals`, LogPlace.AREA_STRATEGY).
var _strategy_under_ids: Array[Array] = [[], [], []]
## Hand cards removed this frame (`_departed_frame`), as `claim_hand_departure`
## returns them: where a flight leaving the hand takes off on a board whose
## state applied before the flight arrived (a host or solo board).
var _departed_hand_cards: Array[Dictionary] = []
var _departed_frame: int = -1
## Hand cards created this frame (`_fresh_frame`) that no flight has claimed
## yet: the cards a flight arriving in this frame lands as.
var _fresh_hand_cards: Array[Control] = []
var _fresh_frame: int = -1
## Rage cards (GLOSSARY; hunterdurbin/godzilla-sim-issue-tracker#247): the
## rage in the last synced state, and the stack of rage-card faces showing
## it in the Rage slot (`_render_rage`).
var _synced_rage: int = 0
var _rage_stack: Control = null
var _rage_cards: Array[TextureRect] = []
## The ids still flying to each field place (`hold_arrivals`), by place
## (`_field_key`): a place hides only the cards flying to it, never a card
## of the same id elsewhere (a mirror match's monster cards share one id;
## hunterdurbin/godzilla-sim#373 review). A zone or strategy flight with no
## index holds its area's every place ("area|-1").
var _field_incoming: Dictionary[String, Array] = {}
## Held field arrivals (`"<place key>|<id>"`) whose place shows the card
## under them meanwhile, not nothing: a Showcase's play (`show_under`).
var _show_under_ids: Dictionary[String, bool] = {}
## Each field place's top card and the card right under it in the last
## synced state ("area|index" → [top, under]; {} for none): a place whose
## top card is still arriving shows the card under it meanwhile (an Evolve's
## base card, the monster a new one goes on).
var _field_cards: Dictionary[String, Array] = {}
## Meta on a field card control showing the card under its top card.
const _META_SHOWING_UNDER := &"showing_under"

# Active-turn glow (pulsing border around the playmat, color from settings)
## Meta on a hand card in flight: the mouse filter it had before it hid.
const _META_IN_FLIGHT := &"in_flight_mouse_filter"
## A rage card's face (3.4.2) and its width over its height.
const RAGE_CARD_TEXTURE := preload("res://assets/rage/default.png")
const RAGE_CARD_ASPECT := 460.0 / 642.0
## Rage cards drawn on the stack at most; the badge still counts every one.
const RAGE_STACK_LAYERS := 10
## A stack card's height over the Rage slot's, and each card's shift from
## the one under it (up and right, over the card's width).
const RAGE_CARD_HEIGHT := 0.62
const RAGE_CARD_STEP := 0.07
## Areas whose arriving cards hide on the field (`_render_field_holds`).
const FIELD_FLIGHT_AREAS: Array[String] = [LogPlace.AREA_ZONE, LogPlace.AREA_MONSTER, LogPlace.AREA_STRATEGY]
## Meta on a field card `_render_field_holds` hid (so it only shows its own).
const _META_FIELD_HOLD := &"field_flight_hold"
## Badge colour of a card that does not engage (its CP is not in the total).
const NO_ENGAGE_COLOR := Color(0.6, 0.6, 0.62, 1)
## Badge colour of a battle card's "add … to your total" (the monster CP blue).
const TOTAL_CP_COLOR := Color(0.3, 0.6, 1.0, 1)
## TotalCPBadge font size, and the floor _fit_total_cp_badge shrinks it to.
const TOTAL_CP_FONT_SIZE := 10
const TOTAL_CP_MIN_FONT_SIZE := 6
const GLOW_INSET := 6.0 # keeps the outward shadow inside the clipped rect
var _active_glow: Panel = null
var _glow_style: StyleBoxFlat = null
var _glow_tween: Tween = null

## The choose-opponent ring (OpponentChoiceAsk;
## hunterdurbin/godzilla-sim-issue-tracker#232): NONE, a CANDIDATE board the
## player may pick, or the candidate the pointer or the controller cursor is
## on (FOCUSED).
enum ChoiceRing { NONE, CANDIDATE, FOCUSED }
## The prototype's pick colour (all_together_layout_prototype `--hit`).
const CHOICE_RING_COLOR := Color(0.776, 0.957, 0.196)
var _choice_ring: Panel = null
var _choice_ring_style: StyleBoxFlat = null
## The playmat's drawn area in this board's own coordinates (the board keeps
## the playmat's aspect, centred: `_update_layout`).
var _playmat_rect := Rect2()

# "Radial" outline effect: a bright segment sweeping around the border.
# StyleBoxFlat can't vary alpha along its length, so a shader fades the drawn
# border pixels by their perimeter position (arc length, not angle — angle
# would make the highlight crawl through the corners of a wide rect) minus
# TIME. Each pixel maps to its nearest edge to get a 0..1 lap coordinate.
const _RADIAL_SHADER_CODE := "
shader_type canvas_item;
uniform float speed = 0.2;      // laps per second
uniform vec2 rect_size = vec2(1.0, 1.0);

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec2 p = local_pos;
	float w = rect_size.x;
	float h = rect_size.y;
	float m = min(min(p.y, w - p.x), min(h - p.y, p.x));
	float s;
	if (m == p.y) {
		s = p.x;                        // top edge, left-to-right
	} else if (m == w - p.x) {
		s = w + p.y;                    // right edge, downward
	} else if (m == h - p.y) {
		s = w + h + (w - p.x);          // bottom edge, right-to-left
	} else {
		s = 2.0 * w + h + (h - p.y);    // left edge, upward
	}
	float phase = fract(s / (2.0 * (w + h)) - TIME * speed);
	COLOR.a *= 0.7 + 0.3 * pow(1.0 - phase, 3.0);
}
"
static var _radial_shader: Shader = null

# Card back texture cache (shared across instances)
const _DEFAULT_CARD_BACK_PATH := "res://assets/cards/backs/default.jpeg"
static var _card_back_cache_loaded: bool = false
static var _default_card_back_tex: Texture2D = null
static var _custom_card_back_tex: Texture2D = null  # null = no custom file found


## The main-deck info control (a controller-cursor stop in BoardNavGraph).
func deck_display() -> Control:
	return _deck_display


func _ready() -> void:
	if Engine.is_editor_hint():
		# Editor preview: only the layout math — no autoloads, signals, or
		# node mutation beyond the offsets _update_layout computes.
		resized.connect(_update_layout)
		if editor_preview:
			_update_layout()
		return
	clip_contents = true
	_setup_references()
	_apply_custom_playmat()
	resized.connect(_update_layout)
	_update_layout()
	BoardModule.bind_match_reset(self, _on_match_reset)


func _update_layout() -> void:
	if Engine.is_editor_hint() and not editor_preview:
		return
	# Crop into the zone content area of the SVG, removing empty top/bottom space.
	# Non-mirrored: content at ~0.20-0.95 in SVG space (top is empty).
	# Mirrored: content at ~0.05-0.80 in SVG space (bottom is empty after flip).
	var content_top: float
	var content_bottom: float
	# In the editor anchors are never flipped (_apply_mirror is runtime-only),
	# so the non-mirrored band is the one that matches what's on screen.
	if is_mirrored and not Engine.is_editor_hint():
		content_top = 0.03
		content_bottom = 0.82
	else:
		content_top = 0.18
		content_bottom = 0.97

	var content_span := content_bottom - content_top
	var lc_height := size.y / content_span

	# Preserve SVG aspect ratio: constrain width or height so the board
	# never stretches in either direction.
	var lc_width := lc_height * (SVG_W / SVG_H)
	var actual_width := minf(lc_width, size.x)
	var x_offset := maxf(0.0, (size.x - actual_width) / 2.0)

	# When width-constrained (tall/narrow display), recalculate height from
	# the clamped width so zones and info areas keep their aspect ratio
	# instead of stretching vertically.
	if actual_width < lc_width:
		lc_height = actual_width / (SVG_W / SVG_H)

	# Center the visible content area vertically within the available space.
	var visible_height := content_span * lc_height
	var y_offset := (size.y - visible_height) / 2.0

	var lc := $LayoutContainer
	lc.offset_left = x_offset
	lc.offset_top = y_offset - content_top * lc_height
	lc.offset_right = x_offset + actual_width
	lc.offset_bottom = lc.offset_top + lc_height

	# Constrain playmat background and overlay to match the LayoutContainer width
	var board_bg := $BoardBg as TextureRect
	board_bg.anchor_left = 0.0
	board_bg.anchor_right = 0.0
	board_bg.anchor_top = 0.0
	board_bg.anchor_bottom = 1.0
	board_bg.offset_left = x_offset
	board_bg.offset_right = x_offset + actual_width

	var overlay := $GradientOverlay as ColorRect
	overlay.anchor_left = 0.0
	overlay.anchor_right = 0.0
	overlay.anchor_top = 0.0
	overlay.anchor_bottom = 1.0
	overlay.offset_left = x_offset
	overlay.offset_right = x_offset + actual_width

	_playmat_rect = Rect2(x_offset, 0.0, actual_width, size.y)
	if _choice_ring:
		_choice_ring.position = _playmat_rect.position
		_choice_ring.size = _playmat_rect.size
	if _active_glow:
		_active_glow.position = Vector2(x_offset + GLOW_INSET, GLOW_INSET)
		_active_glow.size = Vector2(actual_width - GLOW_INSET * 2.0, size.y - GLOW_INSET * 2.0)
		var glow_mat := _active_glow.material as ShaderMaterial
		if glow_mat:
			glow_mat.set_shader_parameter("rect_size", _active_glow.size)

	# On mobile, bump label font sizes so they're readable on smaller boards.
	# The LayoutContainer scales via anchors but font sizes are fixed pixels,
	# so we set explicit sizes that work at phone scale.
	if not Engine.is_editor_hint() and GameSettings.use_mobile_layout:
		_apply_mobile_labels()


## Editor-only: undo what _update_layout() set, back to the .tscn's dormant
## state — zero-size LayoutContainer (zones collapse, slot outlines vanish)
## and full-rect backgrounds.
func _reset_editor_preview() -> void:
	var lc := $LayoutContainer
	lc.offset_left = 0.0
	lc.offset_top = 0.0
	lc.offset_right = 0.0
	lc.offset_bottom = 0.0
	for node in [$BoardBg, $GradientOverlay]:
		var ctrl := node as Control
		ctrl.anchor_left = 0.0
		ctrl.anchor_top = 0.0
		ctrl.anchor_right = 1.0
		ctrl.anchor_bottom = 1.0
		ctrl.offset_left = 0.0
		ctrl.offset_top = 0.0
		ctrl.offset_right = 0.0
		ctrl.offset_bottom = 0.0


## Pulsing gold border marking this playmat as the active player's. The panel
## sits above the playmat art/gradient but below LayoutContainer (slots/cards)
## and ignores mouse input, so it can never cover a card or intercept a click.
func set_active_glow(on: bool) -> void:
	if not on:
		if _glow_tween:
			_glow_tween.kill()
			_glow_tween = null
		if _active_glow:
			_active_glow.visible = false
		return
	if _active_glow == null:
		_active_glow = Panel.new()
		_active_glow.name = "ActiveGlow"
		_active_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_glow_style = StyleBoxFlat.new()
		_glow_style.draw_center = false
		_glow_style.set_border_width_all(4)
		_glow_style.set_corner_radius_all(10)
		_glow_style.anti_aliasing = true
		_glow_style.shadow_size = 6
		_active_glow.add_theme_stylebox_override("panel", _glow_style)
		add_child(_active_glow)
		move_child(_active_glow, $GradientOverlay.get_index() + 1)
		_update_layout()
	var glow_color: Color = GameSettings.turn_indicator_color
	_glow_style.border_color = Color(glow_color, 0.9)
	_glow_style.shadow_color = Color(glow_color, 0.4)
	if _glow_tween:
		_glow_tween.kill()
		_glow_tween = null
	_active_glow.modulate.a = 1.0
	_active_glow.visible = true
	# 0-2=breath slow/med/fast, 3-5=radial slow/med/fast, 6=solid
	var effect: int = GameSettings.turn_outline_effect
	if effect >= 3 and effect <= 5:
		_apply_radial_glow([0.09, 0.18, 0.35][effect - 3])
	else:
		_active_glow.material = null
		if effect >= 0 and effect <= 2:
			var half_period: float = [4.8, 2.4, 1.2][effect]
			_glow_tween = create_tween().set_loops()
			_glow_tween.tween_property(_active_glow, "modulate:a", 0.55, half_period) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			_glow_tween.tween_property(_active_glow, "modulate:a", 1.0, half_period) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Rings the playmat for the choose-opponent prompt (`ChoiceRing`): a thin
## ring on a board the player may pick, a bold one on the board under the
## pointer or the controller cursor. Drawn over the cards; takes no input.
func set_choice_ring(ring: ChoiceRing) -> void:
	if ring == ChoiceRing.NONE:
		if _choice_ring:
			_choice_ring.visible = false
		return
	if _choice_ring == null:
		_choice_ring = Panel.new()
		_choice_ring.name = "ChoiceRing"
		_choice_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_choice_ring_style = StyleBoxFlat.new()
		_choice_ring_style.draw_center = false
		_choice_ring_style.set_corner_radius_all(10)
		_choice_ring_style.anti_aliasing = true
		_choice_ring.add_theme_stylebox_override("panel", _choice_ring_style)
		add_child(_choice_ring)
		_choice_ring.position = _playmat_rect.position
		_choice_ring.size = _playmat_rect.size
	var focused := ring == ChoiceRing.FOCUSED
	_choice_ring_style.set_border_width_all(6 if focused else 3)
	_choice_ring_style.border_color = Color(CHOICE_RING_COLOR, 1.0 if focused else 0.55)
	_choice_ring_style.bg_color = Color(CHOICE_RING_COLOR, 0.12)
	_choice_ring_style.draw_center = focused
	_choice_ring.visible = true


## The playmat's drawn area in canvas coordinates (the board's rect less the
## side margins its aspect leaves): where a click picks this board.
func playmat_global_rect() -> Rect2:
	return get_global_transform() * _playmat_rect


func _apply_radial_glow(speed: float) -> void:
	if _radial_shader == null:
		_radial_shader = Shader.new()
		_radial_shader.code = _RADIAL_SHADER_CODE
	var mat := _active_glow.material as ShaderMaterial
	if mat == null:
		mat = ShaderMaterial.new()
		mat.shader = _radial_shader
		_active_glow.material = mat
	mat.set_shader_parameter("speed", speed)
	mat.set_shader_parameter("rect_size", _active_glow.size)


var _mobile_labels_applied := false

# Cached label references for mobile font scaling
var _cp_title: Label
var _threat_title: Label
var _rage_title: Label
var _target_value_font_size: int = 14

func _apply_mobile_labels() -> void:
	if _mobile_labels_applied:
		return
	_mobile_labels_applied = true
	var lc := $LayoutContainer
	_cp_title = lc.find_child("CPTitle", true, false) as Label
	_threat_title = lc.find_child("ThreatTitle", true, false) as Label
	if _threat_title:
		_threat_title.text = tr("STR_PB_THREAT_SHORT")  # Abbreviate to save horizontal space
	if _cp_title:
		_cp_title.text = tr("STR_PB_CP")
	if cp_label:
		cp_label.custom_minimum_size.x = 0.0
		cp_label.clip_text = true
		cp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		cp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cp_label.resized.connect(func(): _apply_autofit(cp_label, AUTOFIT_MIN_FONT))
	if threat_label:
		threat_label.custom_minimum_size.x = 0.0
		threat_label.clip_text = true
		threat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		threat_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		threat_label.resized.connect(func(): _apply_autofit(threat_label, AUTOFIT_MIN_FONT))
	_rage_title = lc.find_child("RageTitle", true, false) as Label
	# Apply default (balanced) font sizes
	apply_mobile_label_scale(1.0)


## Update mobile label font sizes based on board scale.
## scale = 1.0 for balanced/enlarged, ~0.6 for shrunk board.
func apply_mobile_label_scale(label_scale: float) -> void:
	var title_size := maxi(10, int(14 * label_scale))
	var value_size := maxi(12, int(18 * label_scale))
	var rage_size := maxi(14, int(28 * label_scale))
	var rage_threat_size := maxi(10, int(18 * label_scale))
	if _cp_title:
		_cp_title.add_theme_font_size_override("font_size", title_size)
	if _threat_title:
		_threat_title.add_theme_font_size_override("font_size", title_size)
	_target_value_font_size = value_size
	if cp_label:
		cp_label.add_theme_font_size_override("font_size", value_size)
	if threat_label:
		threat_label.add_theme_font_size_override("font_size", value_size)
	if _rage_title:
		_rage_title.add_theme_font_size_override("font_size", title_size)
	if rage_label:
		rage_label.add_theme_font_size_override("font_size", rage_size)
	if rage_threat_label:
		rage_threat_label.add_theme_font_size_override("font_size", rage_threat_size)


## Compact density on or off (COMPACT_FONT): smaller titles, values, rage
## and zone labels, Threat shortened; off restores the scene's sizes
## (`_normal_fonts`). Only AllTogetherLayout sets it; a board never set
## stays as the scene draws it.
func set_compact(on: bool) -> void:
	if on == _compact:
		return
	_compact = on
	for label: Label in _normal_fonts:
		var part: String = label.get_meta(&"compact_part")
		if part == "zone" and not on:
			label.remove_theme_font_size_override("font_size") # the theme's size
		else:
			label.add_theme_font_size_override("font_size", COMPACT_FONT[part] if on else _normal_fonts[label])
	var threat_title := $LayoutContainer.find_child("ThreatTitle", true, false) as Label
	if threat_title:
		threat_title.text = tr("STR_PB_THREAT_SHORT") if on else tr("STR_PB_THREAT")
	_target_value_font_size = COMPACT_FONT["value"] if on else _normal_value_font_size
	for label: Label in [cp_label, threat_label]:
		if label:
			label.clip_text = on
			_apply_autofit(label, COMPACT_MIN_FONT if on else AUTOFIT_MIN_FONT)


## Whether compact density is on (`set_compact`).
func is_compact() -> bool:
	return _compact


## Reads the scene's font sizes compact density replaces (`set_compact`).
func _capture_normal_fonts() -> void:
	var lc := $LayoutContainer
	var parts := {"CPTitle": "title", "ThreatTitle": "title", "RageTitle": "title"}
	for node_name: String in parts:
		_note_normal_font(lc.find_child(node_name, true, false) as Label, parts[node_name])
	_note_normal_font(rage_label, "rage")
	_note_normal_font(rage_threat_label, "rage_threat")
	_note_normal_font(_discard_empty_label, "discard")
	for slot: Slot in zone_slots:
		if slot:
			_note_normal_font(slot.get_node_or_null("Label") as Label, "zone")
	_normal_value_font_size = _target_value_font_size


func _note_normal_font(label: Label, part: String) -> void:
	if label == null:
		return
	label.set_meta(&"compact_part", part)
	_normal_fonts[label] = label.get_theme_font_size("font_size")


func _setup_references() -> void:
	# Mirror for player 2: flip all child anchors and background
	if is_mirrored:
		_apply_mirror()

	# Determine if this is the local player's board
	var local_id := NetworkManager.get_local_player_id() if NetworkManager.is_multiplayer() else (NetworkManager.local_player_id if NetworkManager.local_player_id >= 0 else 0)
	var is_local := player_id == local_id

	var rage := $LayoutContainer.find_child("RageDisplay", false, false) as VBoxContainer
	if rage:
		if is_local:
			# Local player: move RageTitle to the bottom of the VBox
			var rage_title := rage.find_child("RageTitle", false, false)
			if rage_title:
				rage.move_child(rage_title, rage.get_child_count() - 1)
		else:
			# Opponent: move ThreatRow to bottom (closest to center divider)
			var threat_row := rage.find_child("ThreatRow", false, false)
			if threat_row:
				rage.move_child(threat_row, rage.get_child_count() - 1)

	var cp_disp := $LayoutContainer.find_child("CPDisplay", false, false) as VBoxContainer
	if cp_disp and not is_local:
		# Opponent: align CPRow to bottom (closest to center divider)
		cp_disp.alignment = BoxContainer.ALIGNMENT_END

	# Zone slots (find by name so layout doesn't matter)
	zone_slots.resize(8)

	for i in range(1, 9):
		var slot := find_child("Zone%d" % i, true, false) as Slot
		if slot:
			slot.zone_number = i
			slot.slot_type = "battle_zone"
			slot.player_id = player_id
			slot.slot_clicked.connect(_on_zone_slot_clicked)
			slot.slot_right_clicked.connect(_on_zone_slot_right_clicked)
			slot.slot_hover_preview.connect(_on_slot_hover_preview)
			slot.slot_hover_preview_cleared.connect(_on_slot_hover_cleared)
			zone_slots[i - 1] = slot

	# Strategy slots (landscape orientation)
	for i in range(1, 4):
		var slot := find_child("Strategy%d" % i, true, false) as Slot
		if slot:
			slot.zone_number = 0
			slot.slot_type = "strategy_zone"
			slot.player_id = player_id
			slot.landscape = true
			slot.slot_clicked.connect(_on_strategy_slot_clicked.bind(i - 1))
			slot.slot_right_clicked.connect(_on_strategy_slot_right_clicked.bind(i - 1))
			slot.slot_hover_preview.connect(_on_slot_hover_preview)
			slot.slot_hover_preview_cleared.connect(_on_slot_hover_cleared)
			strategy_slots.append(slot)

	# Info nodes
	rage_label = find_child("RageLabel", true, false) as Label
	rage_threat_label = find_child("RageThreatLabel", true, false) as Label
	rage_display = find_child("RageDisplay", true, false) as Control
	_style_rage_bg()
	_create_rage_stack()
	_deck_display = find_child("DeckInfo", true, false) as Control
	discard_display = find_child("DiscardInfo", true, false) as Control
	monster_info_display = find_child("MonsterInfo", true, false) as Control

	cp_label = find_child("CPLabel", true, false) as Label
	threat_label = find_child("ThreatLabel", true, false) as Label

	# Deck: dynamic stack of face-down cards (height reflects card count) + hover count badge
	if _deck_display:
		_create_deck_stack(_deck_display, _deck_card_backs)
		_deck_count_badge = _create_count_badge()
		_deck_display.add_child(_deck_count_badge)
		_deck_display.mouse_entered.connect(_deck_count_badge.show)
		_deck_display.mouse_exited.connect(_deck_count_badge.hide)
		_deck_display.mouse_filter = Control.MOUSE_FILTER_STOP
		_deck_display.gui_input.connect(_on_deck_gui_input)

	# Discard: face-up top card + empty placeholder + hover count badge
	if discard_display:
		_discard_empty_label = Label.new()
		_discard_empty_label.text = tr("STR_PB_DISCARD")
		_discard_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_discard_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_discard_empty_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_discard_empty_label.add_theme_font_size_override("font_size", 9)
		_discard_empty_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		discard_display.add_child(_discard_empty_label)

		_discard_card = _create_card({})
		_discard_card.drag_enabled = false
		_discard_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_discard_card.custom_minimum_size = Vector2.ZERO
		_discard_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_discard_card.visible = false
		discard_display.add_child(_discard_card)
		# Also ignore mouse on the card's background panel
		var bg := _discard_card.get_node_or_null("Background") as Control
		if bg:
			bg.mouse_filter = Control.MOUSE_FILTER_IGNORE

		_discard_count_badge = _create_count_badge()
		discard_display.add_child(_discard_count_badge)

	# Monster deck: dynamic stack of face-down cards + hover count badge + player label
	if monster_info_display:
		_create_deck_stack(monster_info_display, _monster_deck_card_backs)
		_monster_deck_count_badge = _create_count_badge()
		monster_info_display.add_child(_monster_deck_count_badge)
		monster_info_display.mouse_entered.connect(_monster_deck_count_badge.show)
		monster_info_display.mouse_exited.connect(_monster_deck_count_badge.hide)

	# Make discard area clickable + hover preview/badge
	if discard_display:
		discard_display.mouse_filter = Control.MOUSE_FILTER_STOP
		discard_display.gui_input.connect(_on_discard_gui_input)
		discard_display.mouse_entered.connect(_on_discard_hover_started)
		discard_display.mouse_exited.connect(_on_discard_hover_ended)

	# Make monster info area clickable
	if monster_info_display:
		monster_info_display.mouse_filter = Control.MOUSE_FILTER_STOP
		monster_info_display.gui_input.connect(_on_monster_info_gui_input)

	_capture_normal_fonts()

	# Add borders to info areas
	for area in [_deck_display, discard_display, monster_info_display]:
		if area:
			_add_border(area)


## Case-insensitive file search for custom assets (iOS filesystem is case-sensitive).
func _find_custom_file(dir_path: String, base_name: String) -> String:
	var da := DirAccess.open(dir_path)
	if da == null:
		return ""
	var prefix := base_name.to_lower() + "."
	da.list_dir_begin()
	var file_name := da.get_next()
	while not file_name.is_empty():
		if not da.current_is_dir() and file_name.to_lower().begins_with(prefix):
			return dir_path.path_join(file_name)
		file_name = da.get_next()
	return ""


func _apply_custom_playmat() -> void:
	if not GameSettings.custom_playmat_enabled:
		return
	var local_id := NetworkManager.get_local_player_id() if NetworkManager.is_multiplayer() else (NetworkManager.local_player_id if NetworkManager.local_player_id >= 0 else 0)
	if player_id != local_id and not GameSettings.custom_playmat_opponent:
		return
	var dir_path := GameSettings.get_custom_base_path().path_join("playmat")
	var image_path := _find_custom_file(dir_path, "default")
	if not image_path.is_empty():
		var image := Image.load_from_file(image_path)
		if image:
			var tex := ImageTexture.create_from_image(image)
			var board_bg := $BoardBg as TextureRect
			if board_bg:
				board_bg.texture = tex


## Apply a gradient tint to the board background based on the rank 1 monster's colors.
## Call once during initial board setup.
func apply_monster_gradient(monster_data: Dictionary) -> void:
	if GameSettings.color_overlay_mode == 0:
		return
	var local_id := NetworkManager.get_local_player_id() if NetworkManager.is_multiplayer() else (NetworkManager.local_player_id if NetworkManager.local_player_id >= 0 else 0)
	var is_self := player_id == local_id
	if is_self and GameSettings.color_overlay_mode == 2:
		return
	if not is_self and GameSettings.color_overlay_mode == 1:
		return
	var overlay := $GradientOverlay as ColorRect
	if not overlay:
		return
	var colors: Array = monster_data.get("colors", [])
	if colors.is_empty():
		return
	var gradient := GradientTexture2D.new()
	var grad := Gradient.new()
	if colors.size() == 1:
		var c: Color = CardEnums.color_to_godot_color(colors[0])
		c.a = 0.15
		grad.colors = PackedColorArray([c, Color(c.r, c.g, c.b, 0.0)])
	else:
		var c1: Color = CardEnums.color_to_godot_color(colors[0])
		var c2: Color = CardEnums.color_to_godot_color(colors[1])
		c1.a = 0.15
		c2.a = 0.15
		grad.colors = PackedColorArray([c1, c2])
	grad.offsets = PackedFloat32Array([0.0, 1.0])
	gradient.gradient = grad
	gradient.width = 256
	gradient.height = 256
	gradient.fill_from = Vector2(0.0, 0.0)
	gradient.fill_to = Vector2(1.0, 1.0)
	# Use a TextureRect instead of ColorRect for gradient support
	var tex_rect := TextureRect.new()
	tex_rect.texture = gradient
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(tex_rect)
	overlay.color = Color(0, 0, 0, 0) # Keep parent transparent


## Sync the entire board display to match a PlayerState.
## badge_marks: {"zone_cp": Array (8 per-zone resolved "counter power X"
## values, -1 = not variable), "threat": int (resolved "threat level X",
## -1 = not variable), "zone_no_engage": Array (8 per-zone bools)} — cards
## whose printed stat is a variable X show the resolved base as a plain value
## instead of a "+N" modifier badge; a card that does not engage (5.16.1)
## shows its counter power greyed out, with a tooltip on it and on the CP
## total it is left out of. "zone_total_cp": Array (8 per-zone "add …
## counter power to your total" bonuses, EBP05-022) — a TotalCPBadge on the
## card and a line naming it on the CP total's tooltip.
func sync_to_state(player_state: PlayerState, cp_modifier: int = 0, threat_modifier: int = 0, zone_cp_mods: Array = [], strategy_cp_mods: Array = [], zone_rank_mods: Array = [], monster_cp_mod: int = 0, hand_rank_mods: Array = [], hand_power_mods: Array = [], badge_marks: Dictionary = {}) -> void:
	_sync_zones(player_state, zone_cp_mods, zone_rank_mods, badge_marks.get("zone_cp", []),
			badge_marks.get("zone_no_engage", []), badge_marks.get("zone_total_cp", []))
	_sync_strategy_zones(player_state, strategy_cp_mods)
	_sync_monster(player_state, threat_modifier, monster_cp_mod, int(badge_marks.get("threat", -1)))
	_sync_hand(player_state)
	_sync_hand_badges(player_state, hand_rank_mods, hand_power_mods)
	_sync_info(player_state, cp_modifier, threat_modifier)
	_render_field_holds()


func _sync_zones(state: PlayerState, zone_cp_mods: Array = [], zone_rank_mods: Array = [], zone_var_bases: Array = [], zone_no_engage: Array = [], zone_total_bonuses: Array = []) -> void:
	var left_out: Array[String] = []
	var added: Array[String] = []
	for i in range(mini(zone_slots.size(), 8)):
		var slot := zone_slots[i]
		if not slot:
			continue

		# Skip the monster's zone — monster card is managed by _sync_monster
		# Clamp to zone 8 (index 7) so victory invasion still shows monster
		if mini(state.monster_zone - 1, zone_slots.size() - 1) == i:
			slot.set_monster_marker(true)
			slot.tooltip_text = ""
			# Remove any battle card visual so the monster card can be placed by _sync_monster
			if slot.has_card() and slot.get_card() != monster_card:
				slot.remove_card(true)
			continue

		slot.set_monster_marker(false)
		var zone_data: Dictionary = state.get_zone_top_card(i)
		var stack_size: int = state.get_zone_stack(i).size()
		_note_field_card(LogPlace.AREA_ZONE, i, zone_data,
				state.get_zone_stack(i)[1] if stack_size > 1 else {})
		var cp_mod: int = zone_cp_mods[i] if i < zone_cp_mods.size() else 0
		var rank_mod: int = zone_rank_mods[i] if i < zone_rank_mods.size() else 0
		var var_base: int = int(zone_var_bases[i]) if i < zone_var_bases.size() else -1
		# Does not engage (5.16.1): its whole counter power is left out of the
		# total. The tooltip sits on the slot — a placed card ignores the mouse.
		var no_engage: bool = not zone_data.is_empty() and i < zone_no_engage.size() \
				and bool(zone_no_engage[i])
		var whole_cp: int = int(zone_data.get("counter_power", 0)) + cp_mod
		slot.tooltip_text = tr("STR_PB_NO_ENGAGE_TIP").format({"CP": _format_number(whole_cp)}) \
				if no_engage else ""
		if no_engage:
			left_out.append("%s (%s)" % [_tr_card_name(zone_data), _format_number(whole_cp)])
		# "Add … counter power to your total" (EBP05-022): the total's, not
		# the card's counter power — added even when the card does not engage.
		var total_bonus: int = int(zone_total_bonuses[i]) \
				if not zone_data.is_empty() and i < zone_total_bonuses.size() else 0
		if total_bonus != 0:
			added.append("%s (%s%s)" % [_tr_card_name(zone_data), "+" if total_bonus > 0 else "",
					_format_number(total_bonus)])

		# Update card in slot
		if zone_data.is_empty() and slot.has_card() and slot.get_card() != monster_card:
			slot.remove_card(true)
		elif not zone_data.is_empty() and not slot.has_card():
			var card := _create_card(zone_data)
			card.drag_enabled = false
			slot.place_card(card, false)
			if stack_size > 1:
				_add_stack_badge(card, stack_size)
			_update_modifier_badge(card, cp_mod, var_base, no_engage, whole_cp)
			_update_rank_modifier_badge(card, rank_mod)
			_update_total_cp_badge(card, total_bonus)
			_clear_power_preview(card)
		elif not zone_data.is_empty() and slot.has_card():
			var card := slot.get_card()
			if card.has_method("set_card_data_dict"):
				card.set_card_data_dict(zone_data)
			_update_stack_badge(card, stack_size)
			_update_modifier_badge(card, cp_mod, var_base, no_engage, whole_cp)
			_update_rank_modifier_badge(card, rank_mod)
			_update_total_cp_badge(card, total_bonus)
			_clear_power_preview(card)
	var tips: Array[String] = []
	if not left_out.is_empty():
		tips.append(tr("STR_PB_NO_ENGAGE_TOTAL_TIP").format({"LIST": ", ".join(left_out)}))
	if not added.is_empty():
		tips.append(tr("STR_PB_TOTAL_CP_TIP").format({"LIST": ", ".join(added)}))
	_cp_total_tip = "\n".join(tips)


func _sync_strategy_zones(state: PlayerState, strategy_cp_mods: Array = []) -> void:
	var zone_count: int = state.strategy_zones.size()

	# Show/hide and reposition slots when 3rd strategy zone is added
	if zone_count >= 3 and strategy_slots.size() >= 3 and not strategy_slots[2].visible:
		_redistribute_strategy_slots(zone_count)

	for i in range(mini(strategy_slots.size(), zone_count)):
		var slot := strategy_slots[i]
		if not slot:
			continue
		var sz_data: Dictionary = state.strategy_zones[i]
		_note_field_card(LogPlace.AREA_STRATEGY, i, sz_data, {})
		var cp_mod: int = strategy_cp_mods[i] if i < strategy_cp_mods.size() else 0
		# Battle cards placed under it (EBP05-058): public to both players,
		# shown as the stack size; clicking the slot lists them.
		var under: Array[String] = []
		if not sz_data.is_empty():
			for stack: Array in state.get_stacks_under_strategy(str(sz_data.get("id", ""))):
				for card: Dictionary in stack:
					under.append(str(card.get("id", "")))
		if i < _strategy_under_ids.size():
			_strategy_under_ids[i] = under
		var held: int = _shown_under_count(under)

		if sz_data.is_empty() and slot.has_card():
			slot.remove_card(true)
		elif not sz_data.is_empty() and not slot.has_card():
			var card := _create_card(sz_data)
			card.drag_enabled = false
			slot.place_card(card, false)
			_update_strategy_modifier_badge(card, cp_mod)
			_update_stack_badge(card, 1 + held)
		elif not sz_data.is_empty() and slot.has_card():
			_update_strategy_modifier_badge(slot.get_card(), cp_mod)
			_update_stack_badge(slot.get_card(), 1 + held)


func _redistribute_strategy_slots(count: int) -> void:
	if count < 3 or strategy_slots.size() < 3:
		return
	# Redistribute 3 strategy slots within the original 2-slot vertical space
	var top_start := 0.204
	var bottom_end := 0.5969
	var gap := 0.01
	var zone_height := (bottom_end - top_start - gap * (count - 1)) / count
	for i in range(count):
		var slot := strategy_slots[i]
		var a_top := top_start + i * (zone_height + gap)
		var a_bottom := a_top + zone_height
		if is_mirrored:
			var flipped_top := 1.0 - a_bottom
			var flipped_bottom := 1.0 - a_top
			a_top = flipped_top
			a_bottom = flipped_bottom
		slot.custom_minimum_size = Vector2.ZERO
		# Set larger anchor first to avoid clamping
		slot.anchor_bottom = a_bottom
		slot.anchor_top = a_top
		slot.offset_top = 0
		slot.offset_bottom = 0
		slot.visible = true


func _restore_strategy_slot_anchors() -> void:
	# Original anchor values from PlayerBoard.tscn (non-mirrored)
	var originals := [
		{"top": 0.204, "bottom": 0.3908},
		{"top": 0.4103, "bottom": 0.5969},
	]
	for i in range(mini(2, strategy_slots.size())):
		var slot := strategy_slots[i]
		var a_top: float = originals[i]["top"]
		var a_bottom: float = originals[i]["bottom"]
		if is_mirrored:
			var flipped_top := 1.0 - a_bottom
			var flipped_bottom := 1.0 - a_top
			a_top = flipped_top
			a_bottom = flipped_bottom
		slot.anchor_bottom = a_bottom
		slot.anchor_top = a_top
		slot.offset_top = 0
		slot.offset_bottom = 0


func _sync_monster(state: PlayerState, threat_mod: int = 0, cp_mod: int = 0, threat_var_base: int = -1) -> void:
	var m: Dictionary = state.current_monster
	var target_zone: int = mini(state.monster_zone - 1, zone_slots.size() - 1) # 0-indexed, clamped to zone 8
	_note_field_card(LogPlace.AREA_MONSTER, -1, m, state.monster_stack[0] if not state.monster_stack.is_empty() else {})

	if not m.is_empty():
		# Create card if it doesn't exist yet
		if not monster_card:
			monster_card = _create_card(m)
			monster_card.drag_enabled = false
		elif monster_card.has_method("set_card_data_dict"):
			monster_card.set_card_data_dict(m)

		# Move to the correct zone slot if zone changed
		if target_zone != monster_card_zone:
			# Remove from old slot
			if monster_card_zone >= 0 and monster_card_zone < zone_slots.size():
				var old_slot := zone_slots[monster_card_zone]
				if old_slot and old_slot.has_card() and old_slot.get_card() == monster_card:
					old_slot.remove_card(false)
			# Place in new slot
			if target_zone >= 0 and target_zone < zone_slots.size():
				var new_slot := zone_slots[target_zone]
				if new_slot:
					new_slot.place_card(monster_card, false)
			monster_card_zone = target_zone

		_update_threat_modifier_badge(monster_card, threat_mod, threat_var_base)
		_update_monster_cp_badge(monster_card, cp_mod)

	_synced_rage = state.rage
	_render_rage()


func _sync_hand(state: PlayerState) -> void:
	if not hand_manager:
		return

	var current_cards := hand_manager.get_cards()

	# Same set of cards (ignoring visual order) — nothing to do
	if _hand_set_matches(current_cards, state.hand):
		return

	# Diff: match visual cards against state cards by ID (handling duplicates)
	var state_pool: Array[Dictionary] = state.hand.duplicate()
	var cards_to_remove: Array[Control] = []

	for card in current_cards:
		var card_id: String = card.card_data.get("id", "") if "card_data" in card else ""
		var found_idx := -1
		for j in range(state_pool.size()):
			if state_pool[j].get("id", "") == card_id:
				found_idx = j
				break
		if found_idx >= 0:
			state_pool.remove_at(found_idx)
		else:
			cards_to_remove.append(card)

	# Suppress intermediate rearrangements
	var was_auto := hand_manager.auto_arrange
	hand_manager.auto_arrange = false

	for card in cards_to_remove:
		_note_departed_hand_card(card)
		hand_manager.remove_card(card, false)
		card.queue_free()

	# state_pool now contains only newly drawn cards
	var new_card_count := state_pool.size()
	for card_data in state_pool:
		var card := _create_card(card_data)
		if is_mirrored:
			card.invert_hover = true
		hand_manager.add_card(card, false)
		_note_fresh_hand_card(card)

	# Pre-position new cards at their target slots so they appear at the end
	# instead of flying in from (0,0)
	if new_card_count > 0:
		var total := hand_manager.get_card_count()
		var positions := hand_manager._compute_slot_positions(total)
		var cards := hand_manager.get_cards()
		for k in range(new_card_count):
			var idx := total - new_card_count + k
			if idx >= 0 and idx < positions.size():
				cards[idx].position = positions[idx]

	hand_manager.auto_arrange = was_auto
	hand_manager.arrange_cards(true)


## Apply per-card play-cost and power-preview badges to the hand. Runs
## unconditionally (badges can change even when the hand-set hasn't, e.g.
## when a strategy is played that buffs/nerfs cost, or rage changes a CP
## preview). Face-down hands skip the badges to avoid leaking info to the
## opponent.
func _sync_hand_badges(state: PlayerState, hand_rank_mods: Array, hand_power_mods: Array = []) -> void:
	if not hand_manager:
		return
	var visual_cards := hand_manager.get_cards()
	# Match visual cards to state.hand by ID (handles duplicate IDs by consuming
	# from a pool, mirroring _sync_hand's pairing). Visual order may differ from
	# state order due to user reordering; matching by ID keeps badges correct.
	var pool: Array = []
	for i in range(state.hand.size()):
		var mod: int = hand_rank_mods[i] if i < hand_rank_mods.size() else 0
		var power: int = hand_power_mods[i] if i < hand_power_mods.size() else 0
		pool.append({"id": state.hand[i].get("id", ""), "mod": mod, "power": power})
	for card in visual_cards:
		if not card.has_method("set_play_cost_modifier"):
			continue
		if "is_face_down" in card and card.is_face_down:
			card.set_play_cost_modifier(0)
			if card.has_method("set_power_preview"):
				card.set_power_preview(0)
			continue
		var card_id: String = card.card_data.get("id", "") if "card_data" in card else ""
		var matched_mod := 0
		var matched_power := 0
		for j in range(pool.size()):
			if pool[j]["id"] == card_id:
				matched_mod = pool[j]["mod"]
				matched_power = pool[j]["power"]
				pool.remove_at(j)
				break
		card.set_play_cost_modifier(matched_mod)
		if card.has_method("set_power_preview"):
			card.set_power_preview(matched_power)


func _hand_set_matches(visual_cards: Array[Control], state_hand: Array) -> bool:
	if visual_cards.size() != state_hand.size():
		return false
	var visual_counts := {}
	for card in visual_cards:
		var id: String = card.card_data.get("id", "") if "card_data" in card else ""
		visual_counts[id] = visual_counts.get(id, 0) + 1
	var state_counts := {}
	for cd in state_hand:
		var id: String = cd.get("id", "")
		state_counts[id] = state_counts.get(id, 0) + 1
	return visual_counts == state_counts


func _sync_info(state: PlayerState, cp_modifier: int = 0, threat_modifier: int = 0) -> void:
	_deck_size = state.main_deck.size()
	_render_deck()

	_discard_pile = state.discard_pile.duplicate()
	_render_discard()

	# Monster deck: show/hide card backs proportional to remaining cards
	var monster_deck_size: int = state.monster_deck.size()
	if _monster_deck_count_badge:
		_monster_deck_count_badge.text = "%d" % monster_deck_size
	var monster_visible: int = mini(monster_deck_size, _monster_deck_card_backs.size())
	for i in range(_monster_deck_card_backs.size()):
		_monster_deck_card_backs[i].visible = i < monster_visible

	if cp_label:
		var total_cp: int = state.get_total_counter_power() + cp_modifier
		_set_label_autofit(cp_label, _format_number(total_cp))
		cp_label.tooltip_text = _cp_total_tip
		cp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE if _cp_total_tip.is_empty() \
				else Control.MOUSE_FILTER_PASS
	if threat_label:
		var total_threat: int = state.get_threat_level() + threat_modifier
		_set_label_autofit(threat_label, _format_number(total_threat))


## Discard: the top card face up and the count badge, leaving out the cards
## still flying to it (`hold_arrivals`;
## hunterdurbin/godzilla-sim-issue-tracker#239 row 11).
func _render_discard() -> void:
	var shown := _discard_pile.duplicate()
	# Cards still to take off the pile show on it until they do (a host or
	# solo board took them off already; a client's state keeps them anyway).
	for card in _leaving_cards:
		if _last_index_of(shown, str(card.get("id", ""))) < 0 or str(card.get("id", "")).is_empty():
			shown.append(card)
	for id: String in _incoming_ids.get(LogPlace.AREA_DISCARD, []):
		var i := _last_index_of(shown, id)
		if i >= 0:
			shown.remove_at(i)
	var discard_size: int = shown.size()
	if _discard_count_badge:
		_discard_count_badge.text = "%d" % discard_size
	if discard_size > 0:
		var top_card: Dictionary = shown.back()
		var top_id: String = top_card.get("id", "")
		if _discard_card:
			if top_id != _discard_last_id:
				_discard_card.set_card_data_dict(top_card)
				_discard_last_id = top_id
			_discard_card.visible = true
		if _discard_empty_label:
			_discard_empty_label.visible = false
	else:
		if _discard_card:
			_discard_card.visible = false
			_discard_last_id = ""
		if _discard_empty_label:
			_discard_empty_label.visible = true


## Deck: show/hide card backs proportional to the cards in it, counting the
## ones a flight has not taken off yet (`hold_count`) and leaving out the
## ones still flying to it (`hold_arrivals`: a destroy's redirect to the
## deck bottom).
func _render_deck() -> void:
	var deck_size: int = maxi(0, _deck_size + _held_counts.get(LogPlace.AREA_DECK, 0)
			- (_incoming_ids.get(LogPlace.AREA_DECK, []) as Array).size())
	if _deck_count_badge:
		_deck_count_badge.text = "%d" % deck_size
	var visible_count: int = mini(deck_size, _deck_card_backs.size())
	for i in range(_deck_card_backs.size()):
		_deck_card_backs[i].visible = i < visible_count


# --- Card flights (FlightQueue) ---

## The place `area` / `index` (LogPlace; a field place's zone 0-7 or
## strategy zone 0-2, the zone a monster flight names; -1 for a pile or the
## hand) as FlightQueue sees it, one per place
## (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265). For now each is a
## LegacyPlace over the methods below.
func flight_place(area: String, index: int = -1) -> FlightPlace:
	var key := "%s|%d" % [area, index]
	if not _flight_places.has(key):
		_flight_places[key] = LegacyPlace.new(self, area, index)
	return _flight_places[key]


## FlightQueue.clear: every place of this board resets (its holds do
## nothing from now on), and the board drops every flight hold and shows
## every held card and count again, places or not (a late hand claim may
## have hidden cards no flight still holds).
func reset_flight_places() -> void:
	for place: FlightPlace in _flight_places.values():
		place.reset()
	release_flight_holds()


## Hold `delta` more (or, negative, fewer) cards on `area`'s count while
## flights play: the pile keeps showing them until they leave or land
## (hunterdurbin/godzilla-sim-issue-tracker#239 row 11). The main deck
## (LogPlace.AREA_DECK) and the rage stack (AREA_RAGE) show one.
func hold_count(area: String, delta: int) -> void:
	_held_counts[area] = maxi(0, _held_counts.get(area, 0) + delta)
	_render_arrivals(area)


## `card_ids` are flying to `area`: the pile leaves those cards out of its
## count and top card until each lands (`land_arrival`;
## hunterdurbin/godzilla-sim-issue-tracker#239 row 11), so a card that
## reaches it unanimated meanwhile still shows on top. The discard pile
## (LogPlace.AREA_DISCARD), the deck's count (LogPlace.AREA_DECK) and the
## rage stack (LogPlace.AREA_RAGE) show it, and on the field (a zone, the monster) the card on top of a zone
## hides while its id is held; under a strategy card, its stack badge
## (hunterdurbin/godzilla-sim-issue-tracker#246).
##
## `show_under` (a Showcase's play onto a field place): the place shows the
## card under the arriving one meanwhile (an Evolve's base card, the
## monster a new one goes on), if any, instead of nothing.
##
## `index`: the field place (zone 0-7, strategy zone 0-2; the monster has
## one place): only that place hides the card (`_field_incoming`).
func hold_arrivals(area: String, card_ids: Array, show_under: bool = false, index: int = -1) -> void:
	var held: Array = _incoming_ids.get(area, [])
	var key := _field_key(area, index)
	var at_place: Array = _field_incoming.get(key, [])
	for id: Variant in card_ids:
		held.append(str(id))
		if FIELD_FLIGHT_AREAS.has(area):
			at_place.append(str(id))
			if show_under:
				_show_under_ids["%s|%s" % [key, str(id)]] = true
	_incoming_ids[area] = held
	if FIELD_FLIGHT_AREAS.has(area):
		_field_incoming[key] = at_place
	_render_arrivals(area)


## A field place's key in `_field_incoming` and `_field_cards`: the monster
## is one place, whatever zone it stands in.
static func _field_key(area: String, index: int) -> String:
	return "%s|%d" % [area, -1 if area == LogPlace.AREA_MONSTER else index]


## `card_ids` will fly off the discard pile (LogPlace.AREA_DISCARD, a
## public pile: every id is known): it keeps showing them on top, counted,
## until each takes off (`release_departure`;
## hunterdurbin/godzilla-sim-issue-tracker#239 row 11).
func hold_departures(area: String, card_ids: Array) -> void:
	if area != LogPlace.AREA_DISCARD:
		return
	for id: Variant in card_ids:
		var card := StateCodec.id_to_card(str(id))
		card["id"] = str(id)
		_leaving_cards.append(card)
	_render_discard()


## The card `card_id` took off `area` (`hold_departures`).
func release_departure(area: String, card_id: String) -> void:
	if area != LogPlace.AREA_DISCARD:
		return
	for i in range(_leaving_cards.size()):
		if str(_leaving_cards[i].get("id", "")) == card_id:
			_leaving_cards.remove_at(i)
			break
	_render_discard()


## A shuffle's jostle: how far each card back slides (over the deck's
## width), and how many of the top ones slide.
const JOSTLE_SHIFT := 0.12
const JOSTLE_LAYERS := 8


## Jostle the deck for `duration` seconds: its shown card backs slide apart,
## every other one the other way, twice, and settle back (a shuffle,
## CardFlight.CAUSE_DECK_SHUFFLE; hunterdurbin/godzilla-sim-issue-tracker#248).
## Returns the tween, or null when the deck is not shown.
func jostle_deck(duration: float) -> Tween:
	if _deck_display == null or not _deck_display.is_visible_in_tree() or duration <= 0.0:
		return null
	_settle_deck()
	var shown: Array[Control] = []
	for back in _deck_card_backs:
		if back.visible:
			shown.append(back)
	shown = shown.slice(maxi(0, shown.size() - JOSTLE_LAYERS))
	var amp := _deck_display.size.x * JOSTLE_SHIFT
	_jostle = create_tween()
	var step := duration / 5.0
	for swing: float in [1.0, -1.0, 0.6, -0.6, 0.0]:
		for j in range(shown.size()):
			var shift := amp * swing * (1.0 if j % 2 == 0 else -1.0)
			var back := shown[j]
			if j == 0:
				_jostle.tween_method(_shift_back.bind(back), back.offset_left, shift, step)
			else:
				_jostle.parallel().tween_method(_shift_back.bind(back), back.offset_left, shift, step)
	_jostle.tween_callback(_settle_deck)
	return _jostle


static func _shift_back(x: float, back: Control) -> void:
	back.offset_left = x
	back.offset_right = x


## Put every card back of the deck back in place (a jostle ended or cut).
func _settle_deck() -> void:
	if _jostle and _jostle.is_valid():
		_jostle.kill()
	_jostle = null
	for back in _deck_card_backs:
		_shift_back(0.0, back)


## The card `card_id` flying to `area` (field place `index`, as held)
## landed: the pile or place shows it again.
func land_arrival(area: String, card_id: String, index: int = -1) -> void:
	var held: Array = _incoming_ids.get(area, [])
	held.erase(card_id)
	if FIELD_FLIGHT_AREAS.has(area):
		var key := _field_key(area, index)
		var at_place: Array = _field_incoming.get(key, [])
		at_place.erase(card_id)
		if not at_place.has(card_id):
			_show_under_ids.erase("%s|%s" % [key, card_id])
	_render_arrivals(area)


## Redraw `area` after its held count or arrivals changed.
func _render_arrivals(area: String) -> void:
	if area == LogPlace.AREA_DISCARD:
		_render_discard()
	elif area == LogPlace.AREA_DECK:
		_render_deck()
	elif area == LogPlace.AREA_RAGE:
		_render_rage()
	elif FIELD_FLIGHT_AREAS.has(area):
		if area == LogPlace.AREA_STRATEGY:
			_render_strategy_badges()
		_render_field_holds()


## How many of `under` (ids under a strategy card) are shown: not still
## flying there.
func _shown_under_count(under: Array[String]) -> int:
	var flying: Array = _incoming_ids.get(LogPlace.AREA_STRATEGY, []).duplicate()
	var n := 0
	for id in under:
		var k := flying.find(id)
		if k >= 0:
			flying.remove_at(k)
		else:
			n += 1
	return n


func _render_strategy_badges() -> void:
	for i in range(mini(strategy_slots.size(), _strategy_under_ids.size())):
		var slot := strategy_slots[i]
		if slot and slot.has_card():
			var under: Array[String] = []
			under.assign(_strategy_under_ids[i])
			_update_stack_badge(slot.get_card(), 1 + _shown_under_count(under))


## Hide each card on top of a field place (a zone, the monster, a strategy
## zone) whose id a flight to that place still holds (`hold_arrivals`), or
## show the card under it for a Showcase's play (`show_under`), and show
## the others again: run after every sync, since a sync may make the card
## anew or reuse its control for another card.
func _render_field_holds() -> void:
	for place: Array in _field_places():
		var card := flight_target(place[0], place[1])
		if card == null:
			continue
		var cards: Array = _field_cards.get("%s|%d" % place, [{}, {}])
		var top: Dictionary = cards[0]
		var under: Dictionary = cards[1]
		var id := str(top.get("id", "")) if not top.is_empty() \
				else str(card.card_data.get("id", "")) if "card_data" in card else ""
		# The flights to this place, and those to its area at no index.
		var keys: Array[String] = [_field_key(place[0], place[1])]
		if keys[0] != _field_key(place[0], -1):
			keys.append(_field_key(place[0], -1))
		var is_held := false
		var flagged := false
		for key in keys:
			if not id.is_empty() and (_field_incoming.get(key, []) as Array).has(id):
				is_held = true
				flagged = flagged or _show_under_ids.has("%s|%s" % [key, id])
		var shows_under := is_held and flagged and not under.is_empty()
		if shows_under and not card.has_meta(_META_SHOWING_UNDER):
			card.set_card_data_dict(under)
			card.set_meta(_META_SHOWING_UNDER, true)
		elif not shows_under and card.has_meta(_META_SHOWING_UNDER):
			card.remove_meta(_META_SHOWING_UNDER)
			if not top.is_empty():
				card.set_card_data_dict(top)
		if is_held and not shows_under:
			hide_for_flight(card)
			card.set_meta(_META_FIELD_HOLD, true)
		elif card.has_meta(_META_FIELD_HOLD):
			card.remove_meta(_META_FIELD_HOLD)
			show_after_flight(card)


## The index of the last card of `cards` with instance id `id`; for a blank
## id ("", a card this viewer may not see), the last card. -1 for none.
static func _last_index_of(cards: Array, id: String) -> int:
	if id.is_empty():
		return cards.size() - 1
	for i in range(cards.size() - 1, -1, -1):
		if str(cards[i].get("id", "")) == id:
			return i
	return -1


## Drop every hold and show every hand card still in flight (a rematch, a
## queue cleared mid-flight).
func release_flight_holds() -> void:
	_held_counts.clear()
	_incoming_ids.clear()
	_field_incoming.clear()
	_leaving_cards.clear()
	_settle_deck()
	_render_deck()
	_render_discard()
	_render_rage()
	_render_field_holds()
	_render_strategy_badges()
	if hand_manager:
		for card: Control in hand_manager.get_cards():
			land_hand_card(card)
	_show_under_ids.clear()


## Every field place a flight lands on: [area, index].
func _field_places() -> Array[Array]:
	var out: Array[Array] = [[LogPlace.AREA_MONSTER, -1]]
	for i in range(zone_slots.size()):
		out.append([LogPlace.AREA_ZONE, i])
	for i in range(strategy_slots.size()):
		out.append([LogPlace.AREA_STRATEGY, i])
	return out


func _note_field_card(area: String, index: int, top: Dictionary, under: Dictionary) -> void:
	_field_cards["%s|%d" % [area, index]] = [top, under]


## The top card at field place `area` / `index` in the last synced state
## ({} for none): what `flight_target` stands for, even while it shows the
## card under it.
func field_card(area: String, index: int = -1) -> Dictionary:
	return _field_cards.get("%s|%d" % [area, index], [{}, {}])[0]


## The card control shown at field place `area` / `index` (a zone's top
## battle card, a strategy card, the invading monster), or null: where a
## Showcase lands, read live as it lands.
func flight_target(area: String, index: int = -1) -> Control:
	var slot: Slot = null
	match area:
		LogPlace.AREA_MONSTER:
			return monster_card if is_instance_valid(monster_card) else null
		LogPlace.AREA_ZONE:
			slot = zone_slots[index] if index >= 0 and index < zone_slots.size() else null
		LogPlace.AREA_STRATEGY:
			slot = strategy_slots[index] if index >= 0 and index < strategy_slots.size() else null
	if slot == null or not slot.has_card() or slot.get_card() == monster_card:
		return null
	return slot.get_card()


func _note_departed_hand_card(card: Control) -> void:
	var frame := int(Engine.get_process_frames())
	if frame != _departed_frame:
		_departed_hand_cards.clear()
		_departed_frame = frame
	_departed_hand_cards.append(hand_departure(card))


## Where `card`, a hand card, stands: what a flight leaving the hand takes
## off from (`claim_hand_departures`; the replay viewer's hand panels too).
static func hand_departure(card: Control) -> Dictionary:
	return {
		"id": str(card.card_data.get("id", "")) if "card_data" in card else "",
		"card_data": card.card_data if "card_data" in card else {},
		"xf": card.get_global_transform(),
		"size": card.size,
		"face_down": "is_face_down" in card and card.is_face_down,
	}


## Where each of `card_ids` leaves this board's hand from, in the same order:
## {"xf": global Transform2D, "size", "card_data" (when the id matched),
## "face_down"}, or {} for one not found. Looks at the hand cards still
## shown (a client: its flights arrive before their state) and those removed
## this frame (a host: the engine syncs the board before it emits), by id;
## an id the board does not show (an opponent's face-down hand on a client
## holds placeholders) takes a removed card, else the last face-down one —
## the card the state's shrinking hand will drop.
func claim_hand_departures(card_ids: Array) -> Array[Dictionary]:
	if int(Engine.get_process_frames()) != _departed_frame:
		_departed_hand_cards.clear()
	var live: Array[Control] = []
	if hand_manager:
		for card: Control in hand_manager.get_cards():
			if is_instance_valid(card) and not is_in_flight(card):
				live.append(card)
	var out: Array[Dictionary] = []
	var unmatched: Array[int] = []
	for raw_id: Variant in card_ids:
		var id := str(raw_id)
		var found: Dictionary = {}
		for card in live:
			if not id.is_empty() and "card_data" in card and str(card.card_data.get("id", "")) == id:
				live.erase(card)
				found = hand_departure(card)
				break
		if found.is_empty():
			for gone: Dictionary in _departed_hand_cards:
				if not id.is_empty() and gone["id"] == id:
					_departed_hand_cards.erase(gone)
					found = gone
					break
		if found.is_empty():
			unmatched.append(out.size())
		out.append(found)
	for i in unmatched:
		if not _departed_hand_cards.is_empty():
			out[i] = _departed_hand_cards.pop_front()
		else:
			for k in range(live.size() - 1, -1, -1):
				if "is_face_down" in live[k] and live[k].is_face_down:
					out[i] = hand_departure(live[k])
					live.remove_at(k)
					break
		if not out[i].is_empty():
			out[i]["card_data"] = {}
	return out


func _note_fresh_hand_card(card: Control) -> void:
	var frame := int(Engine.get_process_frames())
	if frame != _fresh_frame:
		_fresh_hand_cards.clear()
		_fresh_frame = frame
	_fresh_hand_cards.append(card)


## The hand cards a flight of `card_ids` lands as, hidden until it lands
## (`land_hand_card`), in the same order; null for one not in the hand yet.
## Only cards created this frame are claimed: by id, a blank id ("", a card
## this viewer may not see) by the oldest unclaimed one, and a revealed id
## the hand shows face down (a placeholder) by the oldest face-down one.
func claim_hand_arrivals(card_ids: Array) -> Array[Control]:
	var out: Array[Control] = []
	if int(Engine.get_process_frames()) != _fresh_frame:
		_fresh_hand_cards.clear()
	for raw_id: Variant in card_ids:
		var id := str(raw_id)
		var found: Control = null
		for card: Control in _fresh_hand_cards:
			if not is_instance_valid(card):
				continue
			var card_id: String = card.card_data.get("id", "") if "card_data" in card else ""
			if id.is_empty() or card_id == id:
				found = card
				break
		if found == null:
			# A revealed card into a face-down hand (a client's placeholders
			# for the opponent's hand): the oldest face-down one.
			for card: Control in _fresh_hand_cards:
				if is_instance_valid(card) and "is_face_down" in card and card.is_face_down:
					found = card
					break
		if found:
			_fresh_hand_cards.erase(found)
			hide_for_flight(found)
		out.append(found)
	return out


## Hide `card` until its flight lands (`land_hand_card`): the board's hand
## cards, and the replay viewer's hand-panel cards (no hand_manager there).
static func hide_for_flight(card: Control) -> void:
	if card.has_meta(_META_IN_FLIGHT):
		return
	card.set_meta(_META_IN_FLIGHT, card.mouse_filter)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.modulate.a = 0.0


## Whether `card` is a hand card still in flight (hidden until it lands):
## the controller cursor skips it, so it is never zoomed before it arrives.
static func is_in_flight(card: Control) -> bool:
	return is_instance_valid(card) and card.has_meta(_META_IN_FLIGHT)


## A hand card's flight landed: show it again.
func land_hand_card(card: Control) -> void:
	show_after_flight(card)


## Show `card` hidden by `hide_for_flight` again (no-op for any other card).
static func show_after_flight(card: Control) -> void:
	if not is_instance_valid(card) or not card.has_meta(_META_IN_FLIGHT):
		return
	card.mouse_filter = card.get_meta(_META_IN_FLIGHT)
	card.remove_meta(_META_IN_FLIGHT)
	card.modulate.a = 1.0


## Global rect a flight leaves from or lands on for `area` (LogPlace) on
## this board: the pile, the hand's cards' bounds, a zone or strategy slot.
## A monster flight names the zone it left or reached (CardFlight; index
## 0-7), not where the monster stands now. Empty when it is not shown.
func flight_rect(area: String, index: int = -1) -> Rect2:
	if area == LogPlace.AREA_MONSTER and index >= 0:
		area = LogPlace.AREA_ZONE
	var rects := log_location_rects(area, index, false)
	if rects.is_empty():
		return Rect2()
	var out := rects[0]
	for r: Rect2 in rects:
		out = out.merge(r)
	return out


func set_hand_face_down(face_down: bool) -> void:
	if not hand_manager:
		return
	for card in hand_manager.get_cards():
		if card.has_method("set_face_down"):
			card.set_face_down(face_down)
		if face_down and card.has_method("set_play_cost_modifier"):
			card.set_play_cost_modifier(0)


## Global rects a log hover outlines for `area` / `index` on this board
## (LogPlace areas; hunterdurbin/godzilla-sim-issue-tracker#131):
## `card` the card shown there, else the slot or pile. Read-only — the
## outline is its own overlay and never touches slot or card highlights
## (row H7). Strategy zone `index` missing (a 2-zone snapshot) → every
## shown strategy slot (row H8); the hand → its cards ([] when none show:
## the host outlines its own hand widget).
func log_location_rects(area: String, index: int, card: bool) -> Array[Rect2]:
	var out: Array[Rect2] = []
	match area:
		LogPlace.AREA_ZONE:
			if index >= 0 and index < zone_slots.size() and zone_slots[index]:
				out.append(_slot_rect(zone_slots[index], card))
		LogPlace.AREA_MONSTER:
			if card and is_instance_valid(monster_card) and monster_card.is_visible_in_tree():
				out.append(drawn_rect(monster_card))
			elif monster_card_zone >= 0 and monster_card_zone < zone_slots.size():
				out.append(_slot_rect(zone_slots[monster_card_zone], false))
		LogPlace.AREA_STRATEGY:
			if index >= 0 and index < strategy_slots.size() and strategy_slots[index] \
					and strategy_slots[index].is_visible_in_tree():
				out.append(_slot_rect(strategy_slots[index], card))
			else:
				for slot: Slot in strategy_slots:
					if slot and slot.is_visible_in_tree():
						out.append(_slot_rect(slot, false))
		LogPlace.AREA_DISCARD:
			if discard_display:
				out.append(discard_display.get_global_rect())
		LogPlace.AREA_DECK:
			if _deck_display:
				out.append(_deck_display.get_global_rect())
		LogPlace.AREA_MONSTER_DECK:
			if monster_info_display:
				out.append(monster_info_display.get_global_rect())
		LogPlace.AREA_HAND:
			if hand_manager:
				for hand_card: Control in hand_manager.get_cards():
					if hand_card.is_visible_in_tree():
						out.append(drawn_rect(hand_card))
	return out


static func _slot_rect(slot: Slot, card: bool) -> Rect2:
	var held := slot.get_card()
	if card and held and held.is_visible_in_tree():
		return drawn_rect(held)
	return slot.get_global_rect()


## The global bounds of `control` as drawn. get_global_rect() ignores
## rotation: a strategy card is a portrait card turned -90° in its
## landscape slot (Slot._fit_card_in_slot), so its unrotated box hangs
## below the card (hunterdurbin/godzilla-sim-issue-tracker#136); a fanned
## hand card is tilted.
static func drawn_rect(control: Control) -> Rect2:
	return control.get_global_transform() * Rect2(Vector2.ZERO, control.size)


func highlight_valid_zones(valid_zone_indices: Array[int]) -> void:
	for i in range(zone_slots.size()):
		if zone_slots[i]:
			zone_slots[i].set_highlighted(i in valid_zone_indices)


## Marks zone `zone` (0-based) picked — the selected look a multi-pick
## prompt gives its picks — or not; out-of-range zones are ignored.
func set_zone_picked(zone: int, on: bool) -> void:
	var slot := _zone_slot(zone)
	if slot:
		slot.set_selected(on)


## Zone `zone`'s (0-based) drawn rect in canvas coordinates; Rect2() for a
## zone the board does not have.
func zone_drawn_rect(zone: int) -> Rect2:
	var slot := _zone_slot(zone)
	return drawn_rect(slot).abs() if slot else Rect2()


func _zone_slot(zone: int) -> Slot:
	return zone_slots[zone] if zone >= 0 and zone < zone_slots.size() else null


func highlight_strategy_zones() -> void:
	for slot in strategy_slots:
		if slot and not slot.has_card():
			slot.set_highlighted(true)


func _style_rage_bg() -> void:
	var rage_bg := find_child("RageBg", true, false) as Panel
	if rage_bg:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.2, 0.2, 0.3, 0.0)
		style.border_color = Color(1, 1, 1, 0.0)
		style.set_border_width_all(0)
		style.set_corner_radius_all(0)
		rage_bg.add_theme_stylebox_override("panel", style)


# --- Rage cards (hunterdurbin/godzilla-sim-issue-tracker#247) ---

## The stack of rage-card faces (GLOSSARY Rage card;
## hunterdurbin/godzilla-sim-issue-tracker#239 row 5), drawn under the Rage
## slot's labels so the number reads as a badge on it.
func _create_rage_stack() -> void:
	var rage_bg := find_child("RageBg", true, false) as Control
	if rage_bg == null:
		return
	_rage_stack = Control.new()
	_rage_stack.name = "RageStack"
	_rage_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rage_stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rage_bg.add_child(_rage_stack)
	for i in range(RAGE_STACK_LAYERS):
		var face := make_rage_face()
		face.visible = false
		_rage_stack.add_child(face)
		_rage_cards.append(face)
	_rage_stack.resized.connect(_layout_rage_stack)
	_layout_rage_stack()


## A rage card's face, scaled to whatever size it is given, ignoring the
## mouse: a stack card, or one in flight (FlightQueue).
static func make_rage_face() -> TextureRect:
	var face := TextureRect.new()
	face.texture = RAGE_CARD_TEXTURE
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_SCALE
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return face


func _layout_rage_stack() -> void:
	for i in range(_rage_cards.size()):
		var r := _rage_card_local_rect(i)
		_rage_cards[i].position = r.position
		_rage_cards[i].size = r.size


## Stack card `i` (0 = the bottom one) in the stack's own coordinates: the
## bottom card a little below and left of the slot's middle, each card above
## it shifted up and right, cards past the drawn layers on the top one.
func _rage_card_local_rect(i: int) -> Rect2:
	var area := _rage_stack.size if _rage_stack else Vector2.ZERO
	var card_h := area.y * RAGE_CARD_HEIGHT
	var card := Vector2(card_h * RAGE_CARD_ASPECT, card_h)
	var room := maxf(0.0, area.y - card_h) / float(RAGE_STACK_LAYERS + 1)
	var step := minf(card.x * RAGE_CARD_STEP, room)
	var shift := Vector2(step, -step)
	var base := (area - card) / 2.0 - shift * (RAGE_STACK_LAYERS - 1) / 2.0
	return Rect2(base + shift * mini(i, RAGE_STACK_LAYERS - 1), card)


## Global rect of stack card `i` (0 = the bottom one): where a rage card
## lands or leaves from (FlightQueue). Empty when the stack is not shown.
func rage_card_rect(i: int) -> Rect2:
	if _rage_stack == null or not _rage_stack.is_visible_in_tree():
		return Rect2()
	var r := _rage_card_local_rect(i)
	var xf := _rage_stack.get_global_transform()
	return Rect2(xf * r.position, xf.basis_xform(r.size))


## Where the next rage card flies, as [stack place, supply place] (global
## rects; empty when the stack is not shown): `onto` the stack, the place
## above the cards on it and the `airborne` ones already flying there; off
## it, the place just above what it still shows (the leaving card's count
## is released as it takes off). The supply (off the field, 6.2) is a short
## way toward this seat's side of the table: down the screen for the near
## board, up it for the mirrored one.
func rage_flight_places(onto: bool, airborne: int) -> Array[Rect2]:
	var stack := rage_card_rect(rage_stack_count() + (airborne if onto else 0))
	var toward_seat := Vector2(0.0, stack.size.y * (-0.8 if is_mirrored else 0.8))
	return [stack, Rect2(stack.position + toward_seat, stack.size)]


## Rage cards on the stack now: the synced rage, plus the cards still to
## fly off (`hold_count`), less those still flying on (`hold_arrivals`;
## hunterdurbin/godzilla-sim-issue-tracker#239 row 11).
func rage_stack_count() -> int:
	var incoming: Array = _incoming_ids.get(LogPlace.AREA_RAGE, [])
	return maxi(0, _synced_rage + _held_counts.get(LogPlace.AREA_RAGE, 0) - incoming.size())


## One face per rage card on the stack, and the badge counting them. The
## threat bonus beside it follows the synced rage at once, like every
## threat number (hunterdurbin/godzilla-sim-issue-tracker#239 row 11).
func _render_rage() -> void:
	var shown := rage_stack_count()
	for i in range(_rage_cards.size()):
		_rage_cards[i].visible = i < shown
	if rage_label:
		rage_label.text = "%d" % shown
	if rage_threat_label:
		rage_threat_label.text = "(+%s)" % _format_number(_synced_rage * 5000)


func highlight_rage_zone(highlight: bool) -> void:
	if rage_display:
		if highlight:
			rage_display.modulate = Color(1.2, 1.5, 1.2, 1.0)
		else:
			rage_display.modulate = Color.WHITE


func highlight_discard_zone(highlight: bool) -> void:
	if discard_display:
		if highlight:
			discard_display.modulate = Color(1.2, 1.5, 1.2, 1.0)
		else:
			discard_display.modulate = Color.WHITE


func clear_highlights() -> void:
	for slot in zone_slots:
		if slot:
			slot.set_highlighted(false)
			slot.set_selected(false)
	for slot in strategy_slots:
		if slot:
			slot.set_highlighted(false)
	highlight_rage_zone(false)
	highlight_discard_zone(false)


## A rematch (the session's match_reset): the board and its hand start
## empty, the next match's state syncs onto them.
func _on_match_reset() -> void:
	reset_visuals()
	if hand_manager:
		hand_manager.clear_cards(true)


## Clear all visual state for a fresh game (on a rematch's match_reset).
func reset_visuals() -> void:
	_field_cards.clear()
	_field_incoming.clear()
	_show_under_ids.clear()
	# Remove all cards from zone slots
	for slot in zone_slots:
		if slot:
			if slot.has_card() and slot.get_card() != monster_card:
				slot.remove_card(true)
			slot.set_highlighted(false)
			slot.set_selected(false)
			slot.set_monster_marker(false)

	# Remove monster card
	if monster_card:
		# Remove from its slot first
		if monster_card_zone >= 0 and monster_card_zone < zone_slots.size():
			var slot := zone_slots[monster_card_zone]
			if slot and slot.has_card() and slot.get_card() == monster_card:
				slot.remove_card(false)
		monster_card.queue_free()
		monster_card = null
	monster_card_zone = -1

	# Remove all cards from strategy slots
	for slot in strategy_slots:
		if slot:
			if slot.has_card():
				slot.remove_card(true)
			slot.set_highlighted(false)

	# Reset strategy slot layout if 3rd zone was added (EBP03-013)
	if strategy_slots.size() >= 3:
		strategy_slots[2].visible = false
		_restore_strategy_slot_anchors()

	# Clear gradient overlay children (TextureRects created by apply_monster_gradient)
	var overlay := $GradientOverlay as ColorRect
	if overlay:
		for child in overlay.get_children():
			child.queue_free()
		overlay.color = Color(0, 0, 0, 0)

	_synced_rage = 0
	_render_rage()

	# Reset discard card display
	_discard_pile.clear()
	_leaving_cards.clear()
	_strategy_under_ids = [[], [], []]
	if _discard_card:
		_discard_card.visible = false
		_discard_last_id = ""
	if _discard_empty_label:
		_discard_empty_label.visible = true

	highlight_rage_zone(false)
	highlight_discard_zone(false)
	set_active_glow(false)


func _apply_mirror() -> void:
	var bg := $LayoutContainer/Background as TextureRect
	if bg:
		bg.flip_h = true
		bg.flip_v = true
	var board_bg := $BoardBg as TextureRect
	if board_bg:
		board_bg.flip_h = true
		board_bg.flip_v = true
	for child in $LayoutContainer.get_children():
		if child is TextureRect:
			continue
		if child is Control:
			_flip_node_anchors(child)


func _flip_node_anchors(node: Control) -> void:
	var l := node.anchor_left
	var t := node.anchor_top
	var r := node.anchor_right
	var b := node.anchor_bottom
	# Set the larger values first to avoid clamping
	node.anchor_right = 1.0 - l
	node.anchor_bottom = 1.0 - t
	node.anchor_left = 1.0 - r
	node.anchor_top = 1.0 - b
	node.offset_left = 0
	node.offset_top = 0
	node.offset_right = 0
	node.offset_bottom = 0


func toggle_mirrored() -> void:
	is_mirrored = !is_mirrored
	# Flip all child anchors (flipping twice = identity, so this toggles)
	for child in $LayoutContainer.get_children():
		if child is TextureRect:
			continue
		if child is Control:
			_flip_node_anchors(child)
	var bg := $LayoutContainer/Background as TextureRect
	if bg:
		bg.flip_h = is_mirrored
		bg.flip_v = is_mirrored
	var board_bg := $BoardBg as TextureRect
	if board_bg:
		board_bg.flip_h = is_mirrored
		board_bg.flip_v = is_mirrored
	# Recalculate LayoutContainer crop for the new mirrored state
	_update_layout()


func _on_deck_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		deck_clicked.emit(player_id)


func _on_discard_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		discard_clicked.emit(player_id)


func _on_monster_info_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		monster_deck_clicked.emit(player_id)


func _on_zone_slot_clicked(zone_num: int, pid: int) -> void:
	zone_slot_clicked.emit(zone_num, pid)


func _on_zone_slot_right_clicked(zone_num: int, pid: int) -> void:
	zone_slot_right_clicked.emit(zone_num, pid)


func _on_strategy_slot_clicked(_zone_num: int, _pid: int, strategy_idx: int) -> void:
	strategy_slot_clicked.emit(strategy_idx, player_id)


func _on_strategy_slot_right_clicked(_zone_num: int, _pid: int, strategy_idx: int) -> void:
	strategy_slot_right_clicked.emit(strategy_idx, player_id)


func _create_card(data: Dictionary) -> Control:
	var card: Control = card_scene.instantiate()
	card.owner_player_id = player_id
	if card.has_method("set_card_data_dict"):
		card.set_card_data_dict(data)
	if card.has_signal("card_hover_started"):
		card.card_hover_started.connect(_on_card_hover_started)
	if card.has_signal("card_hover_ended"):
		card.card_hover_ended.connect(_on_card_hover_ended)
	return card


func _on_slot_hover_preview(data: Dictionary) -> void:
	card_preview_requested.emit(data, 0, 0)


func _on_slot_hover_cleared() -> void:
	card_preview_cleared.emit()


func _on_card_hover_started(card_ctrl: Control) -> void:
	if "card_data" in card_ctrl and not card_ctrl.card_data.is_empty():
		var mod: int = card_ctrl.get_play_cost_modifier() if card_ctrl.has_method("get_play_cost_modifier") else 0
		var power: int = card_ctrl.get_power_preview() if card_ctrl.has_method("get_power_preview") else 0
		card_preview_requested.emit(card_ctrl.card_data, mod, power)


func _on_card_hover_ended(_card_ctrl: Control) -> void:
	card_preview_cleared.emit()


## A Card control reused from the hand (played onto the board) must not keep
## its hand-time power-preview badge — the zone ModifierBadge takes over.
func _clear_power_preview(card: Control) -> void:
	if card.has_method("set_power_preview"):
		card.set_power_preview(0)


func _add_stack_badge(card: Control, count: int) -> void:
	if count <= 1:
		return
	var badge := Label.new()
	badge.name = "StackBadge"
	badge.text = "x%d" % count
	badge.add_theme_font_size_override("font_size", 14)
	badge.add_theme_color_override("font_color", Color.YELLOW)
	badge.add_theme_color_override("font_outline_color", Color.BLACK)
	badge.add_theme_constant_override("outline_size", 3)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	badge.offset_left = -40
	badge.offset_right = -4
	badge.offset_top = 4
	card.add_child(badge)


func _update_stack_badge(card: Control, count: int) -> void:
	# Shown/hidden, never queue_free'd — see _update_modifier_badge for why.
	var badge := card.get_node_or_null("StackBadge") as Label
	if count <= 1:
		if badge:
			badge.visible = false
	else:
		if not badge:
			_add_stack_badge(card, count)
		else:
			badge.visible = true
			badge.text = "x%d" % count


func _update_strategy_modifier_badge(card: Control, modifier: int) -> void:
	# Shown/hidden, never queue_free'd — see _update_modifier_badge for why.
	var badge := card.get_node_or_null("ModifierBadge") as Label
	if modifier == 0:
		if badge:
			badge.visible = false
		return
	if not badge:
		badge = Label.new()
		badge.name = "ModifierBadge"
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.add_theme_font_size_override("font_size", 12)
		badge.add_theme_color_override("font_outline_color", Color.BLACK)
		badge.add_theme_constant_override("outline_size", 3)
		card.add_child(badge)
	badge.visible = true
	# Card is portrait in local space; slot rotates -90° CCW for landscape display.
	# Portrait bottom-center → visual middle-right of landscape.
	# Counter-rotate badge +90° so text reads horizontally on screen.
	var bw: float = card.size.x * 0.8
	var bh: float = card.size.y * 0.15
	badge.size = Vector2(bw, bh)
	badge.pivot_offset = Vector2(bw / 2.0, bh / 2.0)
	badge.rotation = deg_to_rad(90)
	badge.position = Vector2(card.size.x * 0.5 - bw / 2.0, card.size.y * 0.75 - bh / 2.0)
	var prefix := "+" if modifier > 0 else ""
	badge.text = "%s%d" % [prefix, modifier]
	badge.add_theme_color_override("font_color", Color(0.3, 1.0, 0.3, 1) if modifier > 0 else Color(1.0, 0.3, 0.3, 1))


func _update_modifier_badge(card: Control, modifier: int, var_base: int = -1,
		no_engage: bool = false, whole_cp: int = 0) -> void:
	# Battle-card CP modifier badge — sits in the lower band so the green CP
	# label lines up with monster cards' green threat label (also lower).
	# Strategy cards use _update_strategy_modifier_badge instead.
	# var_base >= 0: the card's printed CP is a variable X — the badge shows
	# the resolved base as a plain value (always visible, the art reads "X")
	# with any extra modifiers appended as "+N".
	# NOTE: the badge is created once and then shown/hidden — never queue_free'd.
	# queue_free() is deferred to end-of-frame, but get_node_or_null() keeps
	# returning the dying node on syncs within the same frame, so a free+recreate
	# races with the deferred deletion and the badge can vanish (e.g. when an
	# engagement restriction briefly zeroes the modifier during the counter phase).
	# no_engage: the card does not engage (5.16.1) — the badge shows its
	# whole counter power (whole_cp) greyed out.
	var badge := card.get_node_or_null("ModifierBadge") as Label
	if modifier == 0 and var_base < 0 and not no_engage:
		if badge:
			badge.visible = false
		return
	if not badge:
		badge = Label.new()
		badge.name = "ModifierBadge"
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.add_theme_font_size_override("font_size", 12)
		badge.add_theme_color_override("font_outline_color", Color.BLACK)
		badge.add_theme_constant_override("outline_size", 3)
		badge.anchor_left = 0.4
		badge.anchor_right = 0.95
		badge.anchor_top = 0.72
		badge.anchor_bottom = 0.84
		card.add_child(badge)
	badge.visible = true
	if no_engage:
		badge.text = "%d" % whole_cp
		badge.add_theme_color_override("font_color", NO_ENGAGE_COLOR)
		return
	_apply_stat_badge_text(badge, modifier, var_base)


func _update_threat_modifier_badge(card: Control, modifier: int, var_base: int = -1) -> void:
	# Monster threat modifier badge — bottom-right band, distinct node name so it
	# can coexist with the CP modifier badge that sits one band above it.
	# var_base >= 0: printed threat is a variable X — see _update_modifier_badge.
	var badge := card.get_node_or_null("ThreatModifierBadge") as Label
	if modifier == 0 and var_base < 0:
		if badge:
			badge.visible = false
		return
	if not badge:
		badge = Label.new()
		badge.name = "ThreatModifierBadge"
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.add_theme_font_size_override("font_size", 12)
		badge.add_theme_color_override("font_outline_color", Color.BLACK)
		badge.add_theme_constant_override("outline_size", 3)
		badge.anchor_left = 0.4
		badge.anchor_right = 0.95
		badge.anchor_top = 0.72
		badge.anchor_bottom = 0.84
		card.add_child(badge)
	badge.visible = true
	_apply_stat_badge_text(badge, modifier, var_base)


## Shared CP/threat badge formatting. modifier is the full in-sum total for
## the stat (includes the resolved variable base when there is one).
func _apply_stat_badge_text(badge: Label, modifier: int, var_base: int) -> void:
	if var_base < 0:
		var prefix := "+" if modifier > 0 else ""
		badge.text = "%s%d" % [prefix, modifier]
		badge.add_theme_color_override("font_color", Color(0.3, 1.0, 0.3, 1) if modifier > 0 else Color(1.0, 0.3, 0.3, 1))
		return
	# Variable printed base: show the resolved X plainly, extras as a delta.
	var extra: int = modifier - var_base
	badge.text = ("%d" % var_base) if extra == 0 else ("%d%+d" % [var_base, extra])
	var color := Color(0.92, 0.92, 0.95, 1)
	if modifier > 0:
		color = Color(0.3, 1.0, 0.3, 1)
	elif modifier < 0:
		color = Color(1.0, 0.3, 0.3, 1)
	badge.add_theme_color_override("font_color", color)


func _update_rank_modifier_badge(card: Control, modifier: int) -> void:
	var badge := card.get_node_or_null("RankModifierBadge") as Label
	if modifier == 0:
		if badge:
			badge.visible = false
		return
	if not badge:
		badge = Label.new()
		badge.name = "RankModifierBadge"
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.add_theme_font_size_override("font_size", 12)
		badge.add_theme_color_override("font_outline_color", Color.BLACK)
		badge.add_theme_constant_override("outline_size", 3)
		badge.anchor_left = 0.05
		badge.anchor_right = 0.5
		badge.anchor_top = 0.04
		badge.anchor_bottom = 0.16
		card.add_child(badge)
	badge.visible = true
	var prefix := "+" if modifier > 0 else ""
	badge.text = "%s%d" % [prefix, modifier]
	badge.add_theme_color_override("font_color", Color(0.3, 1.0, 0.3, 1) if modifier > 0 else Color(1.0, 0.3, 0.3, 1))


func _update_total_cp_badge(card: Control, bonus: int) -> void:
	# A battle card's "add … counter power to your total" (EBP05-022): blue
	# like the monster's CP badge (a contribution to the total, not this
	# card's counter power), in the band above the green ModifierBadge.
	# Shown/hidden, never queue_free'd — see _update_modifier_badge for why.
	var badge := card.get_node_or_null("TotalCPBadge") as Label
	if bonus == 0:
		if badge:
			badge.visible = false
		return
	if not badge:
		badge = Label.new()
		badge.name = "TotalCPBadge"
		# Centred and a size down: the label is wider than the stat badges.
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.add_theme_color_override("font_outline_color", Color.BLACK)
		badge.add_theme_constant_override("outline_size", 3)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.anchor_left = 0.02
		badge.anchor_right = 0.98
		badge.anchor_top = 0.60
		badge.anchor_bottom = 0.72
		# Never wider than its anchors: the font shrinks to fit (the mobile
		# opponent board's cards are ~43px wide), clipping is the last resort.
		badge.clip_text = true
		card.add_child(badge)
		card.resized.connect(_fit_total_cp_badge.bind(badge))
	badge.visible = true
	badge.text = tr("STR_PB_TOTAL_CP_BADGE").format({"N": "%+d" % bonus})
	badge.add_theme_color_override("font_color", TOTAL_CP_COLOR if bonus > 0 else Color(1.0, 0.3, 0.3, 1))
	_fit_total_cp_badge(badge)


## TotalCPBadge font: the largest size up to TOTAL_CP_FONT_SIZE whose text
## (and outline) fits the badge's anchored width (the card's, not the
## label's own size, which a resize may not have laid out yet). Static: the
## card's resized signal holds it, and a card can outlive the board that
## badged it.
static func _fit_total_cp_badge(badge: Label) -> void:
	var card := badge.get_parent() as Control
	if not badge.visible or card == null or card.size.x <= 0.0:
		return
	var available := card.size.x * (badge.anchor_right - badge.anchor_left) \
			- badge.get_theme_constant("outline_size")
	var fs := _fitting_font_size(badge, available, TOTAL_CP_FONT_SIZE, TOTAL_CP_MIN_FONT_SIZE)
	if fs != badge.get_theme_font_size("font_size"):
		badge.add_theme_font_size_override("font_size", fs)


func _update_monster_cp_badge(card: Control, modifier: int) -> void:
	# Monster CP modifier badge — sits one band above the threat modifier so that
	# a monster card with both CP and threat bonuses doesn't collide.
	var badge := card.get_node_or_null("MonsterCPBadge") as Label
	if modifier == 0:
		if badge:
			badge.visible = false
		return
	if not badge:
		badge = Label.new()
		badge.name = "MonsterCPBadge"
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.add_theme_font_size_override("font_size", 12)
		badge.add_theme_color_override("font_outline_color", Color.BLACK)
		badge.add_theme_constant_override("outline_size", 3)
		badge.anchor_left = 0.15
		badge.anchor_right = 0.7
		badge.anchor_top = 0.52
		badge.anchor_bottom = 0.64
		card.add_child(badge)
	badge.visible = true
	var prefix := "+" if modifier > 0 else ""
	badge.text = "CP %s%d" % [prefix, modifier]
	badge.add_theme_color_override("font_color", Color(0.3, 0.6, 1.0, 1) if modifier > 0 else Color(1.0, 0.3, 0.3, 1))


func _add_border(control: Control) -> void:
	control.draw.connect(_draw_border.bind(control))
	control.resized.connect(control.queue_redraw)
	control.queue_redraw()


func _draw_border(control: Control) -> void:
	var rect := Rect2(Vector2.ZERO, control.size)
	control.draw_rect(rect, Color(0.45, 0.45, 0.55, 0.9), false, 2.0)


# --- Formatting helpers ---

func _set_label_autofit(label: Label, text: String, min_size: int = AUTOFIT_MIN_FONT) -> void:
	label.text = text
	_apply_autofit(label, min_size)


func _apply_autofit(label: Label, min_size: int) -> void:
	var available := label.size.x
	if available <= 0.0:
		return
	label.add_theme_font_size_override("font_size",
			_fitting_font_size(label, available, _target_value_font_size, min_size))


## The largest font size from max_size down to min_size at which `label`'s
## text fits `available` px (min_size when none does).
static func _fitting_font_size(label: Label, available: float, max_size: int, min_size: int) -> int:
	var font := label.get_theme_font("font")
	var fs := max_size
	while fs > min_size and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > available:
		fs -= 1
	return fs


func _tr_card_name(card: Dictionary) -> String:
	var key := "CARD_%s_NAME" % CardUtils.base_id(card)
	var translated := tr(key)
	return translated if translated != key else str(card.get("name", ""))


static func _format_number(value: int) -> String:
	var negative := value < 0
	var s := str(absi(value))
	var result := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			result = "," + result
		result = s[i] + result
		count += 1
	return ("-" + result) if negative else result


# --- Card-back stack helpers ---

func _get_card_back_texture() -> Texture2D:
	if not _card_back_cache_loaded:
		_card_back_cache_loaded = true
		_default_card_back_tex = load(_DEFAULT_CARD_BACK_PATH)
		var cb_dir := GameSettings.get_custom_base_path().path_join("cardBack")
		var cb_path := _find_custom_file(cb_dir, "default")
		if not cb_path.is_empty():
			var image := Image.load_from_file(cb_path)
			if image:
				_custom_card_back_tex = ImageTexture.create_from_image(image)
	if _custom_card_back_tex and _should_use_custom_back():
		return _custom_card_back_tex
	return _default_card_back_tex


func _should_use_custom_back() -> bool:
	var mode: int = GameSettings.custom_card_back_mode
	if mode == 0:
		return false
	if mode == 2:
		return true
	# Mode 1: myself only
	var local_id := NetworkManager.get_local_player_id() if NetworkManager.is_multiplayer() else (NetworkManager.local_player_id if NetworkManager.local_player_id >= 0 else 0)
	return player_id == local_id


func _create_card_back_panel() -> Panel:
	var panel := Panel.new()
	panel.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.18, 0.18, 0.24, 1)
	style.set_border_width_all(1)
	style.border_color = Color(0.4, 0.4, 0.5, 1)
	style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var tex_rect := TextureRect.new()
	tex_rect.texture = _get_card_back_texture()
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(tex_rect)

	return panel


func _create_deck_stack(parent: Control, stack_arr: Array[Control], max_layers: int = 20) -> void:
	## Create a stack of card-back panels that grows/shrinks with deck size.
	## Each layer pushes the card on top up by 1px from the bottom.
	for i in range(max_layers):
		var panel := _create_card_back_panel()
		panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var shift := float(i)  # 1px per layer, upward from bottom
		panel.offset_top = -shift
		panel.offset_bottom = -shift
		panel.visible = false
		parent.add_child(panel)
		stack_arr.append(panel)


func _on_discard_hover_started() -> void:
	if _discard_count_badge:
		_discard_count_badge.show()
	if _discard_card and _discard_card.visible and not _discard_card.card_data.is_empty():
		card_preview_requested.emit(_discard_card.card_data, 0, 0)


func _on_discard_hover_ended() -> void:
	if _discard_count_badge:
		_discard_count_badge.hide()
	card_preview_cleared.emit()


func _create_count_badge() -> Label:
	var badge := Label.new()
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_theme_font_size_override("font_size", 14)
	badge.add_theme_color_override("font_color", Color.WHITE)
	badge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	badge.add_theme_constant_override("outline_size", 4)
	badge.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	badge.offset_top = -24
	badge.offset_bottom = 0
	badge.offset_left = -20
	badge.offset_right = 20
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.visible = false
	return badge
