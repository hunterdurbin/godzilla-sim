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

## The seat this screen watches from (`TableView.viewer()`; -1 for a
## Spectator, whose screen has no board of its own). The viewer's board is
## laid out as yours: its rage and CP rows, the custom playmat and, in custom
## card-back mode 1 ("myself only"), the custom back.
## Whoever builds the board sets it (hunterdurbin/godzilla-sim-issue-tracker#286),
## before its cards are drawn: GameBoard once its Table is bound,
## AllTogetherLayout, the replay viewer and SeatContainer before `add_child`.
## A set after `_ready` re-applies the rows, the playmat, the deck and
## monster-deck backs and the flag (`Card.is_viewers_card`) of the discard
## card and the hand's cards (hunterdurbin/godzilla-sim-issue-tracker#302:
## SeatContainer's side swap); field cards already drawn keep theirs. A set
## before `add_child` only saves that second layout pass.
## 0 until set (a bare board's).
var viewer_seat: int = 0:
	set(value):
		if value == viewer_seat:
			return
		viewer_seat = value
		if is_node_ready() and not Engine.is_editor_hint():
			_apply_viewer_layout()

var card_scene: PackedScene = preload("res://scenes/cards/Card.tscn")
const CardScript := preload("res://scenes/cards/card.gd")

# SVG viewBox dimensions for aspect ratio calculation
const SVG_W := 1728.0
const SVG_H := 1008.0
## The drawn playmat's width over its height: the SVG's aspect over the
## content band `_update_layout` crops to (0.79 of the SVG's height, mirrored
## or not). A rect wider than this draws the board centred in it.
const VISIBLE_ASPECT := SVG_W / SVG_H / 0.79

## Board text scales with the board (hunterdurbin/godzilla-sim-issue-tracker#337,
## BoardTextScale): every board label (zone labels, the Rage Zone, rage, CP
## and threat rows, the discard label, the isolated banner, the badges on
## the board's cards) is drawn at its base size × the drawn playmat's height
## over BoardTextScale.REFERENCE_HEIGHT, never under BoardTextScale.FLOOR
## (Q186-b). A title too wide for its place at that size switches to its
## short form ("T:", "CP:", "Rage"), which always shows; only the
## empty-discard placeholder, with no short form, hides (`_titles`). Base sizes: the scene's (read at
## setup) or the code's constants, carried on the label as
## `_META_TEXT_BASE`. The board's cards are card images (their names are in
## the art); a card's full face shows in the hover preview.
const _META_TEXT_BASE := &"text_base"
## Meta on a shrink-to-fit label (TotalCPBadge): its scaled size, the most
## `_fit_total_cp_badge` draws it at.
const _META_TEXT_FIT_MAX := &"text_fit_max"
## The smallest font a CP / Threat value autofits down to.
const AUTOFIT_MIN_FONT := BoardTextScale.FLOOR
## Badge font sizes on the board's cards at the reference height.
const BADGE_FONT := 12
const STACK_BADGE_FONT := 14
const COUNT_BADGE_FONT := 14
const DISCARD_LABEL_FONT := 9
## The drawn playmat's height the labels are sized for (`_apply_text_scale`).
var _text_height: float = BoardTextScale.REFERENCE_HEIGHT
## Every base size in use, and the sizes they were last drawn at: a resize
## that changes none of them (most frames of the All Together turn-change
## tween) touches no label.
var _text_bases: Dictionary[int, bool] = {}
var _text_key: PackedInt32Array = PackedInt32Array()
## A board title fitted to its place (`_add_title`): its full and short
## text (string keys; short "" for none), whether its short form shows even
## when too wide, the anchored Control whose width it fits, and whether it
## shares a row with its value (it fits half the row).
class BoardTitle:
	var label: Label
	var full: String
	var short: String
	var keep_short: bool
	var area: Control
	var half: bool

## The titles with a short form or none (`_add_title`).
var _titles: Array[BoardTitle] = []
## The slot labels ("Z1", "MONSTER"): an ellipsis under the reference height.
var _slot_labels: Array[Label] = []
## The LayoutContainer's width the titles were fitted to (`_update_layout`).
var _lc_width: float = 0.0
## Whether the empty-discard placeholder fits its box (hidden when not).
var _discard_label_fits: bool = true
## Isolation (hunterdurbin/godzilla-sim-issue-tracker#233): the playmat's
## tint while its player sits out another player's counter phase, and the
## banner's base font size.
const ISOLATED_TINT := Color(0.22, 0.22, 0.26, 1.0)
const ISOLATED_FONT := 15
var _isolated: bool = false
var _isolated_banner: Label = null
## The scene's RageDisplay child order, CPDisplay alignment and BoardBg
## texture, captured once: the viewer layout starts from them each time.
var _rage_scene_order: Array[Node] = []
## The rows and the playmat the viewer layout sets (_setup_references).
var _rage_rows: VBoxContainer = null
var _cp_rows: VBoxContainer = null
var _board_bg: TextureRect = null
var _cp_scene_alignment: BoxContainer.AlignmentMode = BoxContainer.ALIGNMENT_BEGIN
var _scene_board_bg: Texture2D = null
## The CP / Threat values' base size (the scene's, read at setup).
var _value_font_base: int = 14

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
## The seat's Total breakdowns as last synced (sync_to_state: the engine's
## Shares, or the printed totals): the labels' sums, the badges' and the
## breakdown badges' source (total_shares).
var _cp_shares: Array = []
var _threat_shares: Array = []
## The monster's zone (1-8) as last synced: where a monster Share's badge sits (no card shown).
var _shown_monster_zone: int = 1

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
## The main deck's size in the last synced state (its flight place,
## `_deck_place`, says how it counts while flights play).
var _deck_size: int = 0
## The discard pile in the last synced state (its flight place,
## `_discard_place`, says how it shows while flights play).
var _discard_pile: Array[Dictionary] = []
## The hand as a flight place (`flight_place`; made on first use).
var _hand_place: BoardHandPlace = null
## The discard pile as a flight place (`flight_place`; made on first use):
## it keeps the cards flying to and from the pile.
var _discard_place: DiscardPlace = null
## The main deck as a flight place (`flight_place`; made on first use): it
## keeps the cards flying to and from the deck.
var _deck_place: DeckPlace = null
## The rage stack as a flight place (`flight_place`; made on first use): it
## keeps the rage cards flying to and from the stack.
var _rage_place: RagePlace = null
## The rage supply as a flight place (`flight_place`; made on first use): it
## holds nothing, posing where the stack's cards fly from and to.
var _rage_supply_place: RageSupplyPlace = null
## The zones and strategy zones as flight places, by "area|index" (-1:
## the whole area; `flight_place`, made on first use). They share
## `_field_holds`.
var _field_flight_places: Dictionary[String, FieldPlace] = {}
## The field's flight holds, shared by its field places (`_field_flight_holds`,
## made on first use): the cards flying to each field place, each place's
## synced cards and its stand-ins; the field redraws whenever they change.
var _field_holds: FieldHolds = null
## The monster as a flight place (`flight_place`, whatever zone a flight
## names; made on first use): a FieldPlace sharing `_field_holds`.
var _monster_place: MonsterPlace = null
## The monster deck as a flight place (`flight_place`; made on first use):
## it holds nothing, posing the monster deck.
var _monster_deck_place: MonsterDeckPlace = null
## Per strategy slot, the ids of the battle cards placed under its card in
## the last synced state (EBP05-058): its stack badge leaves out the ones
## still flying there (FieldHolds, LogPlace.AREA_STRATEGY).
var _strategy_under_ids: Array[Array] = [[], [], []]
## Rage cards (GLOSSARY; hunterdurbin/godzilla-sim-issue-tracker#247): the
## rage in the last synced state, and the stack of rage-card faces showing
## it in the Rage slot (`_render_rage`).
var _synced_rage: int = 0
var _rage_stack: Control = null
var _rage_cards: Array[TextureRect] = []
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
## Meta on a field card `_render_field_holds` hid (so it only shows its own).
const _META_FIELD_HOLD := &"field_flight_hold"
## Badge colour of a card that does not engage (its CP is not in the total).
const NO_ENGAGE_COLOR := Color(0.6, 0.6, 0.62, 1)
## Badge colour of a battle card's "add … to your total" (the monster CP blue).
const TOTAL_CP_COLOR := Color(0.3, 0.6, 1.0, 1)
## TotalCPBadge base font size (scaled with the board), and the size
## _fit_total_cp_badge shrinks it to at most when its text is too wide for
## the card (a fit-to-width last resort, under BoardTextScale.FLOOR).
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


## The main deck's card backs, bottom first, as drawn (a shuffle's jostle
## slides them, DeckPlace.jostle): a copy of the list.
func deck_backs() -> Array[Control]:
	return _deck_card_backs.duplicate()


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
	_apply_viewer_layout()
	resized.connect(_update_layout)
	_update_layout()
	BoardModule.bind_match_reset(self, _on_match_reset)


## A locale change: the titles' widths change, so the next layout fits them
## afresh (full or short).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and not Engine.is_editor_hint() and is_node_ready():
		_text_key = PackedInt32Array()
		_update_layout.call_deferred()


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

	# The LayoutContainer scales via anchors but font sizes are pixels: size
	# them by the drawn height too (BoardTextScale).
	if not Engine.is_editor_hint():
		if GameSettings.use_mobile_layout:
			_apply_mobile_labels()
		_lc_width = actual_width
		_apply_text_scale(visible_height)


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


## Whether the active-turn border (set_active_glow) shows on this playmat
## (tests and verify scenarios read it back).
func has_active_glow() -> bool:
	return _active_glow != null and _active_glow.visible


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
## The CP / Threat values' autofit ceiling: their base size at the drawn
## height (`_apply_text_scale`).
var _target_value_font_size: int = 14


## The mobile layout's label changes: Threat always abbreviated and the
## values clipped to their (narrow) rows. Their sizes scale with the board
## like every layout's (`_apply_text_scale`): the enlarged and shrunk
## mobile boards are just two drawn heights.
func _apply_mobile_labels() -> void:
	if _mobile_labels_applied:
		return
	_mobile_labels_applied = true
	for title: BoardTitle in _titles:
		if title.full == "STR_PB_THREAT":
			title.full = "STR_PB_THREAT_SHORT"  # Abbreviate to save horizontal space
	_text_key = PackedInt32Array()
	for label: Label in [cp_label, threat_label]:
		if label:
			label.custom_minimum_size.x = 0.0
			label.clip_text = true
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL


## The board's labels sized for a playmat drawn `drawn_height` tall
## (BoardTextScale; hunterdurbin/godzilla-sim-issue-tracker#337). Every
## label carrying `_META_TEXT_BASE` under this board is resized and every
## title fitted, but only when some size or title form changes: the All
## Together turn-change tween resizes the board every frame.
func _apply_text_scale(drawn_height: float) -> void:
	_text_height = drawn_height
	var key := PackedInt32Array()
	var bases: Array[int] = _text_bases.keys()
	bases.sort()
	for base: int in bases:
		key.append(BoardTextScale.px(base, drawn_height))
	var choices: Array[BoardTextScale.Title] = []
	for title: BoardTitle in _titles:
		var choice := _title_choice(title)
		choices.append(choice)
		key.append(choice)
	if key == _text_key:
		return
	_text_key = key
	for node: Node in find_children("*", "Label", true, false):
		if node.has_meta(_META_TEXT_BASE):
			_apply_label_size(node as Label)
	for i in _titles.size():
		_apply_title(_titles[i], choices[i])
	# Under the reference a slot label at the floor can be wider than its
	# zone ("MONSTER"): trim it with an ellipsis (none at or above it, so
	# Head-to-head draws as tuned).
	var trim := BoardTextScale.ratio(drawn_height) < BoardTextScale.AT_REFERENCE
	for label: Label in _slot_labels:
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if trim \
				else TextServer.OVERRUN_NO_TRIMMING
	_target_value_font_size = BoardTextScale.px(_value_font_base, drawn_height)
	for label: Label in [cp_label, threat_label]:
		if label:
			# Under the reference, a value held at the floor can outgrow its
			# row: clip rather than push the row wider (mobile always clips).
			label.clip_text = GameSettings.use_mobile_layout or BoardTextScale.ratio(drawn_height) < BoardTextScale.AT_REFERENCE
			_apply_autofit(label, AUTOFIT_MIN_FONT)


## `label` as a board label of base size `base`, sized for the board's
## current drawn height.
func _scale_label(label: Label, base: int) -> void:
	if label == null:
		return
	label.set_meta(_META_TEXT_BASE, base)
	if not _text_bases.has(base):
		_text_bases[base] = true
		_text_key = PackedInt32Array() # a new base: the next resize reapplies
	_apply_label_size(label)


func _apply_label_size(label: Label) -> void:
	var base: int = label.get_meta(_META_TEXT_BASE)
	var size_px := BoardTextScale.px(base, _text_height)
	if label.has_meta(_META_TEXT_FIT_MAX):
		label.set_meta(_META_TEXT_FIT_MAX, size_px)
		_fit_total_cp_badge(label)
	elif label.get_theme_font_size("font_size") != size_px or not label.has_theme_font_size_override("font_size"):
		label.add_theme_font_size_override("font_size", size_px)


## `label` (already a scaled label) as a title with a short form (`short`,
## "" for none) used when the full one does not fit `area`'s width (half of
## it when `half`: the title shares a row with its value); `keep_short`:
## the short form shows even when too wide (every title but the discard
## placeholder: CP, Threat and Rage always say what their number is).
func _add_title(label: Label, full: String, short: String, keep_short: bool,
		area: Control, half: bool) -> void:
	if label == null or area == null:
		return
	var title := BoardTitle.new()
	title.label = label
	title.full = full
	title.short = short
	title.keep_short = keep_short
	title.area = area
	title.half = half
	_titles.append(title)
	_text_key = PackedInt32Array()


## Which form of `title` fits at the board's current size.
func _title_choice(title: BoardTitle) -> BoardTextScale.Title:
	var label := title.label
	var area := title.area
	var size_px := BoardTextScale.px(label.get_meta(_META_TEXT_BASE), _text_height)
	var available := _lc_width * (area.anchor_right - area.anchor_left) + area.offset_right - area.offset_left
	if title.half:
		var row := label.get_parent() as Control
		available = (available - row.get_theme_constant("separation")) / 2.0
	return BoardTextScale.title_choice(_text_width(label, title.full, size_px),
			_text_width(label, title.short, size_px) if not title.short.is_empty() else -1.0,
			available, title.keep_short)


func _apply_title(title: BoardTitle, choice: BoardTextScale.Title) -> void:
	var label := title.label
	label.text = title.short if choice == BoardTextScale.Title.SHORT else title.full
	if label == _discard_empty_label:
		_discard_label_fits = choice != BoardTextScale.Title.NONE
		label.visible = _discard_label_fits and not (_discard_card and _discard_card.visible)
	else:
		label.visible = choice != BoardTextScale.Title.NONE
	if title.half:
		# A short title gives the rest of its row to the value beside it.
		label.size_flags_horizontal = Control.SIZE_SHRINK_END if choice == BoardTextScale.Title.SHORT \
				else Control.SIZE_EXPAND_FILL


## `key`'s translated text's width at `size_px`, outline included.
static func _text_width(label: Label, key: String, size_px: int) -> float:
	var font := label.get_theme_font("font")
	return font.get_string_size(label.tr(key), HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x \
			+ label.get_theme_constant("outline_size")


## The board's drawn height over BoardTextScale.REFERENCE_HEIGHT: its
## labels' size over their base size.
func text_scale() -> float:
	return BoardTextScale.ratio(_text_height)


## The size a label of base size `base` draws at on this board now.
func text_px(base: int) -> int:
	return BoardTextScale.px(base, _text_height)


## Grey this playmat out, with a "no abilities" banner across it, while its
## player is isolated: in another player's counter phase at an All Together
## table, an opponent other than the counter opponent, whose cards lose all
## their abilities until that counter phase ends (AT-5.4.2;
## hunterdurbin/godzilla-sim-issue-tracker#211 row 16). TurnTrackerModule
## sets it from MatchView.is_isolated; never at Head-to-head.
func set_isolated(on: bool) -> void:
	if on and _isolated_banner == null:
		_isolated_banner = Label.new()
		_isolated_banner.name = "IsolatedBanner"
		_isolated_banner.text = "STR_PB_ISOLATED"
		_isolated_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_isolated_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_isolated_banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.08, 0.08, 0.1, 0.85)
		style.border_color = Color(0.6, 0.6, 0.65, 0.9)
		style.set_border_width_all(1)
		style.set_corner_radius_all(4)
		style.content_margin_left = 10.0
		style.content_margin_right = 10.0
		style.content_margin_top = 3.0
		style.content_margin_bottom = 3.0
		_isolated_banner.add_theme_stylebox_override("normal", style)
		_isolated_banner.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9, 1.0))
		_isolated_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
		_isolated_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_isolated_banner.grow_vertical = Control.GROW_DIRECTION_BOTH
		_scale_label(_isolated_banner, ISOLATED_FONT)
		add_child(_isolated_banner)
	if _isolated_banner:
		_isolated_banner.visible = on
	if on == _isolated:
		return
	_isolated = on
	var tint := ISOLATED_TINT if on else Color.WHITE
	for part: CanvasItem in [$BoardBg, $GradientOverlay, $LayoutContainer]:
		part.modulate = tint


## Whether this playmat is greyed out as isolated (`set_isolated`).
func is_isolated() -> bool:
	return _isolated


## Marks the scene's labels that scale with the board (`_scale_label`),
## their base sizes the scene's: the titles (with their short forms,
## `_add_title`), the rage row and every slot's label (`_slot_labels`:
## "MONSTER" at the floor is wider than a mini board's zone); the values' base for
## their autofit ceiling, refitted whenever their row resizes.
func _capture_text_bases() -> void:
	var lc := $LayoutContainer
	var rage_area := lc.find_child("RageDisplay", false, false) as Control
	var titles := {
		"ThreatTitle": ["STR_PB_THREAT", "STR_PB_THREAT_SHORT", true, rage_area, true],
		"CPTitle": ["STR_PB_CP", "STR_PB_CP_SHORT", true, lc.find_child("CPDisplay", false, false), true],
		"RageTitle": ["STR_PB_RAGE_ZONE", "STR_PB_RAGE_ZONE_SHORT", true, rage_area, false],
	}
	for node_name: String in titles:
		var title := lc.find_child(node_name, true, false) as Label
		if title:
			var spec: Array = titles[node_name]
			_scale_label(title, title.get_theme_font_size("font_size"))
			_add_title(title, spec[0], spec[1], spec[2], spec[3], spec[4])
	_add_title(_discard_empty_label, "STR_PB_DISCARD", "", false, discard_display, false)
	for label: Label in [rage_label, rage_threat_label]:
		if label:
			_scale_label(label, label.get_theme_font_size("font_size"))
	var slots: Array[Slot] = []
	slots.append_array(zone_slots)
	slots.append_array(strategy_slots)
	for slot: Slot in slots:
		var label := slot.get_node_or_null("Label") as Label if slot else null
		if label:
			_slot_labels.append(label)
			_scale_label(label, label.get_theme_font_size("font_size"))
	if cp_label:
		_value_font_base = cp_label.get_theme_font_size("font_size")
	for label: Label in [cp_label, threat_label]:
		if label:
			label.resized.connect(_apply_autofit.bind(label, AUTOFIT_MIN_FONT))


func _setup_references() -> void:
	# Mirror for player 2: flip all child anchors and background
	if is_mirrored:
		_apply_mirror()

	# The scene's state the viewer layout (_apply_viewer_layout) starts from
	_rage_rows = $LayoutContainer.find_child("RageDisplay", false, false) as VBoxContainer
	if _rage_rows:
		_rage_scene_order.assign(_rage_rows.get_children())
	_cp_rows = $LayoutContainer.find_child("CPDisplay", false, false) as VBoxContainer
	if _cp_rows:
		_cp_scene_alignment = _cp_rows.alignment
	_board_bg = $BoardBg as TextureRect
	if _board_bg:
		_scene_board_bg = _board_bg.texture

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
	# Hovering a total opens its breakdown (TotalBreakdownBadges).
	for total_label: Label in [cp_label, threat_label]:
		if total_label:
			total_label.mouse_filter = Control.MOUSE_FILTER_PASS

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
		_discard_empty_label.text = "STR_PB_DISCARD"
		_discard_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_discard_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_discard_empty_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_scale_label(_discard_empty_label, DISCARD_LABEL_FONT)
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

	_capture_text_bases()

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


## Whether this is the viewer's board (`viewer_seat`): laid out as yours.
func is_viewers_board() -> bool:
	return player_id == viewer_seat


## Lays out what depends on whose board this is (`viewer_seat`), from the
## scene's state each time: the rage and CP rows, the playmat, the card
## backs drawn so far and the discard and hand cards' flag.
func _apply_viewer_layout() -> void:
	var is_viewers := is_viewers_board()
	if _rage_rows:
		for i in range(_rage_scene_order.size()):
			_rage_rows.move_child(_rage_scene_order[i], i)
		if is_viewers:
			# The viewer's board: move RageTitle to the bottom of the VBox
			var rage_title := _rage_rows.find_child("RageTitle", false, false)
			if rage_title:
				_rage_rows.move_child(rage_title, _rage_rows.get_child_count() - 1)
		else:
			# Another seat's board: move ThreatRow to bottom (closest to center divider)
			var threat_row := _rage_rows.find_child("ThreatRow", false, false)
			if threat_row:
				_rage_rows.move_child(threat_row, _rage_rows.get_child_count() - 1)

	if _cp_rows:
		# Another seat's board: align CPRow to bottom (closest to center divider)
		_cp_rows.alignment = _cp_scene_alignment if is_viewers else BoxContainer.ALIGNMENT_END

	_apply_custom_playmat()
	for panel: Control in _deck_card_backs + _monster_deck_card_backs:
		var back := panel.get_child(0) as TextureRect
		if back:
			back.texture = _get_card_back_texture()
	if _discard_card:
		_discard_card.is_viewers_card = is_viewers
	if hand_manager:
		for card: Control in hand_manager.get_cards():
			card.is_viewers_card = is_viewers


func _apply_custom_playmat() -> void:
	if _board_bg == null:
		return
	_board_bg.texture = _scene_board_bg
	if not GameSettings.custom_playmat_enabled:
		return
	if not is_viewers_board() and not GameSettings.custom_playmat_opponent:
		return
	var dir_path := GameSettings.get_custom_base_path().path_join("playmat")
	var image_path := _find_custom_file(dir_path, "default")
	if not image_path.is_empty():
		var image := Image.load_from_file(image_path)
		if image:
			_board_bg.texture = ImageTexture.create_from_image(image)


## Apply a gradient tint to the board background based on the rank 1 monster's colors.
## Call once during initial board setup.
func apply_monster_gradient(monster_data: Dictionary) -> void:
	if GameSettings.color_overlay_mode == 0:
		return
	var is_viewers := is_viewers_board()
	if is_viewers and GameSettings.color_overlay_mode == 2:
		return
	if not is_viewers and GameSettings.color_overlay_mode == 1:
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
## cp_shares / threat_shares: the seat's Total breakdowns (TotalBreakdown
## Shares, MatchView.SeatDisplay) — [] shows the printed totals
## (MatchView.shown_shares). The labels sum them; the CP / threat badges read
## them: a card's CP modifier, a variable printed base ("counter power /
## threat level X") as a plain value instead of a "+N" badge, a card that
## does not engage (5.16.1) with its counter power greyed out and a tooltip
## on it, and a battle card's "add … counter power to your total"
## (EBP05-022) as a TotalCPBadge on the card. The badges that break a total
## down (TotalBreakdownBadges) read them through total_shares.
func sync_to_state(player_state: PlayerState, cp_shares: Array = [], threat_shares: Array = [], zone_rank_mods: Array = [], hand_rank_mods: Array = [], hand_power_mods: Array = []) -> void:
	_cp_shares = MatchView.shown_shares(cp_shares, player_state, false)
	_threat_shares = MatchView.shown_shares(threat_shares, player_state, true)
	var seat: int = player_state.player_id
	_shown_monster_zone = player_state.monster_zone
	var zone_var_bases: Array[int] = []
	for i in range(8):
		zone_var_bases.append(TotalBreakdown.variable_base(_cp_shares, BoardLocation.zone(seat, i), "cp_var_base"))
	_sync_zones(player_state, TotalBreakdown.zone_cp_mods(_cp_shares), zone_rank_mods, zone_var_bases,
			TotalBreakdown.non_engaging_zones(_cp_shares), TotalBreakdown.zone_bonuses(_cp_shares))
	_sync_strategy_zones(player_state, TotalBreakdown.strategy_cp_mods(_cp_shares, player_state.strategy_zones.size()))
	var threat_mod: int = TotalBreakdown.sum(_threat_shares) - TotalBreakdown.printed_threat(_threat_shares)
	_sync_monster(player_state, threat_mod, TotalBreakdown.monster_cp_mod(_cp_shares),
			TotalBreakdown.variable_base(_threat_shares, BoardLocation.monster(seat), "threat_var_base"))
	_sync_hand(player_state)
	_sync_hand_badges(player_state, hand_rank_mods, hand_power_mods)
	_sync_info(player_state)
	_render_field_holds()


func _sync_zones(state: PlayerState, zone_cp_mods: Array = [], zone_rank_mods: Array = [], zone_var_bases: Array = [], zone_no_engage: Array = [], zone_total_bonuses: Array = []) -> void:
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
		slot.tooltip_text = tr("STR_PB_NO_ENGAGE_TIP").format({"CP": NumberFormat.thousands(whole_cp)}) \
				if no_engage else ""
		# "Add … counter power to your total" (EBP05-022): the total's, not
		# the card's counter power — added even when the card does not engage.
		var total_bonus: int = int(zone_total_bonuses[i]) \
				if not zone_data.is_empty() and i < zone_total_bonuses.size() else 0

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
		_hand_flight_place().note_departed(card)
		hand_manager.remove_card(card, false)
		card.queue_free()

	# state_pool now contains only newly drawn cards
	var new_card_count := state_pool.size()
	for card_data in state_pool:
		var card := _create_card(card_data)
		if is_mirrored:
			card.invert_hover = true
		hand_manager.add_card(card, false)
		_hand_flight_place().note_fresh(card)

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


func _sync_info(state: PlayerState) -> void:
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
		_set_label_autofit(cp_label, NumberFormat.thousands(TotalBreakdown.sum(_cp_shares)))
	if threat_label:
		_set_label_autofit(threat_label, NumberFormat.thousands(TotalBreakdown.sum(_threat_shares)))


## Discard: the top card face up and the count badge, as its flight place
## shows the pile while flights play (`DiscardPlace.shown_pile`: the cards
## still to take off it kept, those still flying to it left out;
## hunterdurbin/godzilla-sim-issue-tracker#239 row 11).
func _render_discard() -> void:
	var shown := discard_shown()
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
			_discard_empty_label.visible = _discard_label_fits


## The discard pile as it shows now, bottom first: the last synced pile as
## its flight place holds it while flights play (`_render_discard` draws
## its size and top card).
func discard_shown() -> Array[Dictionary]:
	return _discard_flight_place().shown_pile(_discard_pile)


## Whether the discard pile's top card counts as the viewer's
## (`Card.is_viewers_card`, set from `viewer_seat`).
func discard_card_is_viewers() -> bool:
	return _discard_card != null and _discard_card.is_viewers_card


## Deck: show/hide card backs proportional to the cards in it, as its flight
## place counts it while flights play (`DeckPlace.shown_count`: the cards
## still to take off it counted, those still flying to it left out).
func _render_deck() -> void:
	var deck_size := deck_shown_count()
	if _deck_count_badge:
		_deck_count_badge.text = "%d" % deck_size
	var visible_count: int = mini(deck_size, _deck_card_backs.size())
	for i in range(_deck_card_backs.size()):
		_deck_card_backs[i].visible = i < visible_count


## How many cards the main deck shows now: the last synced deck as its
## flight place counts it while flights play (`_render_deck` draws it).
func deck_shown_count() -> int:
	return _deck_flight_place().shown_count(_deck_size)


# --- Card flights (FlightQueue) ---

## The place `area` / `index` (LogPlace; a field place's zone 0-7 or
## strategy zone 0-2, the zone a monster flight names; -1 for a pile or the
## hand) as FlightQueue sees it, one per place
## (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265). The hand is its
## BoardHandPlace (whatever `index`: a hand has none), the discard pile its
## DiscardPlace, the main deck its DeckPlace, the rage stack its RagePlace,
## the rage supply its RageSupplyPlace, each zone and strategy zone its
## FieldPlace, the monster its MonsterPlace (whatever `index`: it is one
## place) and the monster deck its MonsterDeckPlace. Those are every
## LogPlace area a flight names; any other is an error, and null (no place:
## the queue flies nothing to or from it).
func flight_place(area: String, index: int = -1) -> FlightPlace:
	if FieldPlace.AREAS.has(area):
		return _field_flight_place(area, index)
	if area == LogPlace.AREA_MONSTER:
		return _monster_flight_place()
	if area == LogPlace.AREA_MONSTER_DECK:
		return _monster_deck_flight_place()
	if area == LogPlace.AREA_HAND:
		return _hand_flight_place()
	if area == LogPlace.AREA_DISCARD:
		return _discard_flight_place()
	if area == LogPlace.AREA_DECK:
		return _deck_flight_place()
	if area == LogPlace.AREA_RAGE:
		return _rage_flight_place()
	if area == LogPlace.AREA_RAGE_SUPPLY:
		return _rage_supply_flight_place()
	push_error("PlayerBoard.flight_place: no flight place for area '%s'" % area)
	return null


## FlightQueue.clear: every place of this board resets (its holds do
## nothing from now on, and it drops what it holds and shows every held
## card and count again; a late hand claim may have hidden cards no flight
## still holds).
func reset_flight_places() -> void:
	_hand_flight_place().reset()
	_discard_flight_place().reset()
	_deck_flight_place().reset()
	_rage_flight_place().reset()
	_rage_supply_flight_place().reset()
	_monster_deck_flight_place().reset()
	for place: FieldPlace in _all_field_places():
		place.reset()


## How many of `under` (ids under a strategy card) are shown: not still
## flying there.
func _shown_under_count(under: Array[String]) -> int:
	var flying := _field_flight_holds().ids_flying_to(LogPlace.AREA_STRATEGY)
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
## zone) whose id a flight to that place still holds (FieldHolds), or show
## the card under it for a Showcase's play (`show_under`), and show the
## others again: run after every sync, since a sync may make the card anew
## or reuse its control for another card.
func _render_field_holds() -> void:
	var holds := _field_flight_holds()
	for place: FieldPlace in _drawn_field_places():
		var area := place.area
		var index := place.index
		var card := place.slot_card()
		if card == null:
			continue
		var top := holds.top_card(area, index)
		var under := holds.under_card(area, index)
		var id := str(top.get("id", "")) if not top.is_empty() \
				else str(card.card_data.get("id", "")) if "card_data" in card else ""
		var is_held := holds.is_held(area, index, id)
		var shows_under := is_held and holds.shows_under(area, index, id) and not under.is_empty()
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


## Every field place whose card a flight hides (`_render_field_holds`):
## the monster, each zone and each strategy zone (made now if need be),
## and every other field place made (a whole area, -1: no card of its own).
func _drawn_field_places() -> Array[FieldPlace]:
	for i in range(zone_slots.size()):
		_field_flight_place(LogPlace.AREA_ZONE, i)
	for i in range(strategy_slots.size()):
		_field_flight_place(LogPlace.AREA_STRATEGY, i)
	return _all_field_places()


## The monster's place and every zone and strategy zone place made so far
## (`reset_flight_places`, `reset_visuals`, `_render_field_holds`).
func _all_field_places() -> Array[FieldPlace]:
	var out: Array[FieldPlace] = [_monster_flight_place()]
	out.append_array(_field_flight_places.values())
	return out


func _note_field_card(area: String, index: int, top: Dictionary, under: Dictionary) -> void:
	_field_flight_holds().note_cards(area, index, top, under)


## The field's flight holds (`_field_holds`), made on first use: the field
## redraws whenever they change.
func _field_flight_holds() -> FieldHolds:
	if _field_holds == null:
		_field_holds = FieldHolds.new()
		_field_holds.changed.connect(_render_field_flights)
	return _field_holds


## Redraw what the field's flight holds show: the held cards, the strategy
## badges.
func _render_field_flights() -> void:
	_render_field_holds()
	_render_strategy_badges()


## Zone or strategy zone `index`'s flight place (`flight_place`; -1 the
## whole area), made on first use with its Slot (none for -1 or an index
## past the slots).
func _field_flight_place(area: String, index: int) -> FieldPlace:
	var key := "%s|%d" % [area, index]
	if not _field_flight_places.has(key):
		var slots: Array[Slot] = zone_slots if area == LogPlace.AREA_ZONE else strategy_slots
		var slot: Slot = slots[index] if index >= 0 and index < slots.size() else null
		_field_flight_places[key] = FieldPlace.new(self, _field_flight_holds(), area, index, slot)
	return _field_flight_places[key]


## The monster's flight place (`flight_place`), made on first use.
func _monster_flight_place() -> MonsterPlace:
	if _monster_place == null:
		_monster_place = MonsterPlace.new(self, _field_flight_holds())
	return _monster_place


## The monster deck's flight place (`flight_place`), made on first use.
func _monster_deck_flight_place() -> MonsterDeckPlace:
	if _monster_deck_place == null:
		_monster_deck_place = MonsterDeckPlace.new(self)
	return _monster_deck_place


## The hand's flight place (`flight_place`), made on first use.
func _hand_flight_place() -> BoardHandPlace:
	if _hand_place == null:
		_hand_place = BoardHandPlace.new(self)
	return _hand_place


## The discard pile's flight place (`flight_place`), made on first use: the
## pile redraws whenever it changes.
func _discard_flight_place() -> DiscardPlace:
	if _discard_place == null:
		_discard_place = DiscardPlace.new(self)
		_discard_place.changed.connect(_render_discard)
	return _discard_place


## The main deck's flight place (`flight_place`), made on first use: the
## deck redraws whenever its count changes.
func _deck_flight_place() -> DeckPlace:
	if _deck_place == null:
		_deck_place = DeckPlace.new(self)
		_deck_place.changed.connect(_render_deck)
	return _deck_place


## The rage stack's flight place (`flight_place`), made on first use: the
## stack redraws whenever its count changes.
func _rage_flight_place() -> RagePlace:
	if _rage_place == null:
		_rage_place = RagePlace.new(self)
		_rage_place.changed.connect(_render_rage)
	return _rage_place


## The rage supply's flight place (`flight_place`), made on first use.
func _rage_supply_flight_place() -> RageSupplyPlace:
	if _rage_supply_place == null:
		_rage_supply_place = RageSupplyPlace.new(_rage_flight_place())
	return _rage_supply_place


## Hide `card` until its flight lands (`show_after_flight`): a hand card
## (HandPlace), a field card (`_render_field_holds`).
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


## Show `card` hidden by `hide_for_flight` again (no-op for any other card).
static func show_after_flight(card: Control) -> void:
	if not is_instance_valid(card) or not card.has_meta(_META_IN_FLIGHT):
		return
	card.mouse_filter = card.get_meta(_META_IN_FLIGHT)
	card.remove_meta(_META_IN_FLIGHT)
	card.modulate.a = 1.0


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


# --- Total breakdown (TotalBreakdownBadges) ---

## The seat's CP (or threat) Total breakdown as last synced: TotalBreakdown
## Shares in board order (sync_to_state).
func total_shares(threat: bool) -> Array:
	return _threat_shares if threat else _cp_shares


## Where a Share's badge sits: the drawn rect (canvas coordinates, on-screen
## orientation, so its bottom-right is the on-screen corner on the mirrored
## board too) of the card at the place `loc` (BoardLocation) names — a
## zone's top card, the monster card, a strategy card — else the place
## itself (the zone, the monster's zone, the strategy slot), or the rage
## stack (the rage display while the stack is not shown). Rect2() for a
## place the board lacks.
func share_place_rect(loc: Dictionary) -> Rect2:
	var card := _card_at(loc)
	if card and card.is_visible_in_tree():
		return drawn_rect(card).abs()
	match BoardLocation.area_of(loc):
		BoardLocation.AREA_ZONE:
			return zone_drawn_rect(BoardLocation.index_of(loc))
		BoardLocation.AREA_MONSTER:
			return zone_drawn_rect(mini(_shown_monster_zone, zone_slots.size()) - 1)
		BoardLocation.AREA_STRATEGY:
			var i := BoardLocation.index_of(loc)
			return drawn_rect(strategy_slots[i]).abs() if i >= 0 and i < strategy_slots.size() else Rect2()
		BoardLocation.AREA_RAGE:
			var count := rage_stack_count()
			var stack := rage_card_rect(0)
			if count > 0 and stack.has_area():
				return stack.abs().merge(rage_card_rect(mini(count, RAGE_STACK_LAYERS) - 1).abs())
			return drawn_rect(rage_display).abs() if rage_display else Rect2()
	return Rect2()


## The badge nodes a Total breakdown badge covers (the card's CP / threat
## modifier, total-CP, rank and stack badges).
const BREAKDOWN_HIDDEN_BADGES: Array[String] = ["ModifierBadge", "ThreatModifierBadge", "MonsterCPBadge",
		"RankModifierBadge", "TotalCPBadge", "StackBadge"]


## Hides the badges of the cards at `locs` (BoardLocations) while a Total
## breakdown's badges sit on them, and shows every other card's: [] restores
## them all. Through modulate, so the syncs' own show / hide stays theirs.
func hide_badges_at(locs: Array) -> void:
	var hidden_cards: Array[Control] = []
	for loc: Dictionary in locs:
		var card := _card_at(loc)
		if card:
			hidden_cards.append(card)
	var cards: Array[Control] = []
	for slot: Slot in zone_slots + strategy_slots:
		if slot and slot.has_card():
			cards.append(slot.get_card())
	for card: Control in cards:
		var alpha := 0.0 if card in hidden_cards else 1.0
		for badge_name: String in BREAKDOWN_HIDDEN_BADGES:
			var badge := card.get_node_or_null(badge_name) as CanvasItem
			if badge:
				badge.modulate.a = alpha


## Hides (or shows again) the rage's "(+N)" threat text while a threat
## breakdown's rage band covers the stack. Through modulate, like
## hide_badges_at.
func hide_rage_bonus(on: bool) -> void:
	for label: Label in [rage_label, rage_threat_label]:
		if label:
			label.modulate.a = 0.0 if on else 1.0


func _card_at(loc: Dictionary) -> Control:
	var slot: Slot = null
	match BoardLocation.area_of(loc):
		BoardLocation.AREA_ZONE:
			slot = _zone_slot(BoardLocation.index_of(loc))
		BoardLocation.AREA_MONSTER:
			return monster_card
		BoardLocation.AREA_STRATEGY:
			var i := BoardLocation.index_of(loc)
			slot = strategy_slots[i] if i >= 0 and i < strategy_slots.size() else null
	return slot.get_card() if slot and slot.has_card() else null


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
	face.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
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
## lands or leaves from (RagePlace). Empty when the stack is not shown.
func rage_card_rect(i: int) -> Rect2:
	if _rage_stack == null or not _rage_stack.is_visible_in_tree():
		return Rect2()
	var r := _rage_card_local_rect(i)
	var xf := _rage_stack.get_global_transform()
	return Rect2(xf * r.position, xf.basis_xform(r.size))


## Rage cards on the stack now: the last synced rage as its flight place
## counts it while flights play (`RagePlace.shown_count`: the cards still
## to fly off counted, those still flying on left out;
## hunterdurbin/godzilla-sim-issue-tracker#239 row 11).
func rage_stack_count() -> int:
	return _rage_flight_place().shown_count(_synced_rage)


## The rage-card faces of the stack, bottom first, as a copy (a test's
## read-back of which show).
func rage_faces() -> Array[TextureRect]:
	return _rage_cards.duplicate()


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
		rage_threat_label.text = "(+%s)" % NumberFormat.thousands(_synced_rage * 5000)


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
	# The field's flight places and holds start empty, whether or not the
	# queue was cleared first (FlightQueue.clear's `reset_flight_places`).
	for place: FieldPlace in _all_field_places():
		place.reset()
	_field_flight_holds().clear()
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
	_strategy_under_ids = [[], [], []]
	if _discard_card:
		_discard_card.visible = false
		_discard_last_id = ""
	if _discard_empty_label:
		_discard_empty_label.visible = _discard_label_fits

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
	card.is_viewers_card = is_viewers_board()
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
	_scale_label(badge, STACK_BADGE_FONT)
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
		_scale_label(badge, BADGE_FONT)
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
		_scale_label(badge, BADGE_FONT)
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
		_scale_label(badge, BADGE_FONT)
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
		_scale_label(badge, BADGE_FONT)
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
		badge.set_meta(_META_TEXT_FIT_MAX, TOTAL_CP_FONT_SIZE)
		_scale_label(badge, TOTAL_CP_FONT_SIZE)
		card.resized.connect(_fit_total_cp_badge.bind(badge))
	badge.visible = true
	badge.text = tr("STR_PB_TOTAL_CP_BADGE").format({"N": "%+d" % bonus})
	badge.add_theme_color_override("font_color", TOTAL_CP_COLOR if bonus > 0 else Color(1.0, 0.3, 0.3, 1))
	_fit_total_cp_badge(badge)


## TotalCPBadge font: the largest size up to its scaled size
## (`_META_TEXT_FIT_MAX`: TOTAL_CP_FONT_SIZE at the board's drawn height,
## `_apply_text_scale`) whose text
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
	var fs := _fitting_font_size(badge, available,
			badge.get_meta(_META_TEXT_FIT_MAX, TOTAL_CP_FONT_SIZE), TOTAL_CP_MIN_FONT_SIZE)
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
		_scale_label(badge, BADGE_FONT)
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
				_custom_card_back_tex = CardScript.card_texture(image)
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
	return is_viewers_board()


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
	tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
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
	_scale_label(badge, COUNT_BADGE_FONT)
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
