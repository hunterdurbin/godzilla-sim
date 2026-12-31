class_name DeckPile
extends Control

## A pile of face-down cards on PlayerBoard, its main deck or its monster
## deck (hunterdurbin/godzilla-sim-issue-tracker#481): each card stands 1px
## higher than the one under it, at most MAX_LAYERS of them. It fills its
## parent, whose rect is the bottom card's.
##
## Only the top card is a whole card back, clipped to its rounded corners.
## The cards under it show no more than their edge, so `_draw` draws just
## that edge of every one of them, all in one triangle array. Keep it so:
## a clipped item per card cost half the board's drawing time.
##
## A shuffle's jostle needs whole cards to slide: `jostle` makes up to
## JOSTLE_LAYERS loose ones in place of the top of the pile and frees them
## when it ends or is cut short.

## The jostle playing ended or was cut short (`stop_jostle`, a new jostle):
## the pile is still again. What `jostle` returns.
signal settled

const MAX_LAYERS := 20
## A jostle: how far each loose card slides (over the pile's width), and
## how many of the top ones do.
const JOSTLE_SHIFT := 0.12
const JOSTLE_LAYERS := 8

const _CORNER_RADIUS := 6
const _FILL := Color(0.18, 0.18, 0.24)
const _BORDER := Color(0.4, 0.4, 0.5)
const _BORDER_WIDTH := 1
## Segments per rounded corner, as StyleBoxFlat's default (`corner_detail`),
## which draws the whole cards.
const _CORNER_DETAIL := 8
## A lower card's band (`_draw`): its stops along the outline, and the
## points at each.
const _BAND_STOPS := 4 * (_CORNER_DETAIL + 1)
const _BAND_ROWS := 5
## The lower cards' edges (`_draw`), blended as `clip_children` blends a
## whole card. The vertex colour is the card's panel (its border, then its
## fill), with the outline's smoothing as its alpha. The card back lies over
## it: UV runs 0 to 1 over the card, `crop` is the part of the texture it
## shows (offset, size). The panel shows past the card's rect and where a
## custom card back is see-through; clip_children smooths it twice, the card
## back once. EDGE_BIAS settles a pixel centre right on the card's rect as
## the rasteriser does: in at the left and bottom, out at the right and top.
const _EDGE_SHADER := "
shader_type canvas_item;
render_mode unshaded;
uniform vec4 crop = vec4(0.0, 0.0, 1.0, 1.0);
const float EDGE_BIAS = 0.0001;
varying vec4 panel;
void vertex() {
	panel = COLOR;
}
void fragment() {
	vec4 back = texture(TEXTURE, crop.xy + UV * crop.zw);
	vec2 at = UV + vec2(EDGE_BIAS, -EDGE_BIAS);
	vec2 in_rect = step(vec2(0.0), at) * step(at, vec2(1.0));
	back.a *= in_rect.x * in_rect.y;
	float under = panel.a * (1.0 - back.a);
	float solid = under + back.a;
	COLOR = vec4((panel.rgb * under + back.rgb * back.a) / max(solid, 0.0001), panel.a * solid);
}
"
static var _edge_shader: Shader = null
static var _all_band_indices := PackedInt32Array()

var _count: int = 0
var _card_back: Texture2D = null
## The top card, whole; hidden while the loose cards stand for it.
var _top: Panel = null
## The jostle playing, or null; its loose cards, bottom first, and the
## layer the first one stands on.
var _jostle: Tween = null
var _loose: Array[Panel] = []
var _loose_from: int = 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if _edge_shader == null:
		_edge_shader = Shader.new()
		_edge_shader.code = _EDGE_SHADER
	var edges := ShaderMaterial.new()
	edges.shader = _edge_shader
	material = edges
	_top = _whole_card()
	add_child(_top)
	_show_layers()


## Show a pile of `count` cards (nothing at 0).
func set_count(count: int) -> void:
	var layers := clampi(count, 0, MAX_LAYERS)
	if layers == _count:
		return
	_count = layers
	_show_layers()


## Show `texture` on every card.
func set_card_back(texture: Texture2D) -> void:
	_card_back = texture
	for card: Panel in _loose + [_top]:
		_face(card).texture = texture
	queue_redraw()


## Jostle the pile for `duration` seconds (a shuffle): its top cards slide
## apart, every other one the other way, twice, and settle back, on a tween
## from `make_tween` (`func(node: Node) -> Tween`), else the pile's own.
## Settles the jostle playing first. Returns `settled`, emitted when it
## ends; an empty Signal, with nothing played, when the pile is not shown
## or `duration` is not positive.
func jostle(duration: float, make_tween: Callable = Callable()) -> Signal:
	if not is_visible_in_tree() or duration <= 0.0:
		return Signal()
	stop_jostle()
	_loose_from = maxi(0, _count - JOSTLE_LAYERS)
	for layer in range(_loose_from, _count):
		var card := _whole_card()
		_put_on_layer(card, layer)
		add_child(card)
		_loose.append(card)
	move_child(_top, -1)
	_jostle = make_tween.call(self) as Tween if make_tween.is_valid() else create_tween()
	_show_layers()
	var step := duration / 5.0
	# Each swing starts from the cards' place, not from where the last ended.
	for swing: float in [1.0, -1.0, 0.6, -0.6, 0.0]:
		for j in range(_loose.size()):
			var shift := size.x * JOSTLE_SHIFT * swing * (1.0 if j % 2 == 0 else -1.0)
			var slide := _jostle.parallel() if j > 0 else _jostle
			slide.tween_method(_slide.bind(_loose[j]), 0.0, shift, step)
	_jostle.tween_callback(stop_jostle)
	return settled


## Put the pile back in place and say so (`settled`); nothing when no
## jostle plays.
func stop_jostle() -> void:
	if _jostle == null:
		return
	if _jostle.is_valid():
		_jostle.kill()
	_jostle = null
	for card in _loose:
		remove_child(card)
		card.queue_free()
	_loose.clear()
	_show_layers()
	settled.emit()


## Show the cards the count asks for: the loose ones a jostle slides, else
## the top one, over the edges of the rest.
func _show_layers() -> void:
	for j in range(_loose.size()):
		_loose[j].visible = _loose_from + j < _count
	_top.visible = _count > 0 and not _is_loose(_count - 1)
	_put_on_layer(_top, _count - 1)
	queue_redraw()


func _is_loose(layer: int) -> bool:
	return layer >= _loose_from and layer < _loose_from + _loose.size()


static func _put_on_layer(card: Control, layer: int) -> void:
	card.offset_top = -layer
	card.offset_bottom = -layer


static func _slide(x: float, card: Control) -> void:
	card.offset_left = x
	card.offset_right = x


## A whole card back, clipped to its rounded corners, filling the pile.
func _whole_card() -> Panel:
	var card := Panel.new()
	card.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var style := StyleBoxFlat.new()
	style.bg_color = _FILL
	style.set_border_width_all(_BORDER_WIDTH)
	style.border_color = _BORDER
	style.set_corner_radius_all(_CORNER_RADIUS)
	style.corner_detail = _CORNER_DETAIL
	card.add_theme_stylebox_override("panel", style)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var face := TextureRect.new()
	face.texture = _card_back
	face.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(face)
	return card


static func _face(card: Panel) -> TextureRect:
	return card.get_child(0) as TextureRect


## The edges of the cards under the top one (under the loose ones, in a
## jostle), bottom first: each a band along the card's outline but its top
## side, which the cards above always cover.
func _draw() -> void:
	var layers := _count - 1
	if not _loose.is_empty():
		layers = mini(layers, _loose_from)
	if layers <= 0 or _card_back == null or not size.x > 0.0 or not size.y > 0.0:
		return
	(material as ShaderMaterial).set_shader_parameter(&"crop", _covering_crop())

	# The band's rows of points, going in from the outline: the border fading
	# in, the border, the fill, past the 1px the card above bares. Lines are
	# smoothed over one screen pixel, as StyleBoxFlat does.
	var smoothing := 1.0 / get_viewport().get_oversampling()
	var insets: Array[float] = [-smoothing / 2.0, smoothing / 2.0,
			_BORDER_WIDTH - smoothing / 2.0, _BORDER_WIDTH + smoothing / 2.0, _BORDER_WIDTH + 1.0 + smoothing]
	var shades: Array[Color] = [Color(_BORDER, 0.0), _BORDER, _BORDER, _FILL, _FILL]
	var radius := minf(_CORNER_RADIUS, minf(size.x, size.y) / 2.0) + smoothing
	# From the top left corner down, round the bottom and up to the top right.
	var middles := Rect2(Vector2.ZERO, size).grow(-radius)
	var corners: Array[Vector2] = [middles.position, Vector2(middles.position.x, middles.end.y),
			middles.end, Vector2(middles.end.x, middles.position.y)]
	var band := PackedVector2Array()
	var band_uvs := PackedVector2Array()
	var band_colors := PackedColorArray()
	for corner in range(corners.size()):
		for i in range(_CORNER_DETAIL + 1):
			var outward := Vector2.UP.rotated(-PI / 2.0 * (corner + float(i) / _CORNER_DETAIL))
			for row in range(_BAND_ROWS):
				var point := corners[corner] + outward * (radius - insets[row])
				band.append(point)
				band_uvs.append(point / size)
				band_colors.append(shades[row])

	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	for layer in range(layers):
		points.append_array(Transform2D(0.0, Vector2(0.0, -layer)) * band)
		uvs.append_array(band_uvs)
		colors.append_array(band_colors)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _band_indices(layers), points,
			colors, uvs, PackedInt32Array(), PackedFloat32Array(), _card_back.get_rid())


## The triangles of `layers` bands. They depend on nothing else, so the
## tallest pile's are made once: a board being resized redraws every frame.
static func _band_indices(layers: int) -> PackedInt32Array:
	if _all_band_indices.is_empty():
		for layer in range(MAX_LAYERS):
			for stop in range(_BAND_STOPS - 1):
				for row in range(_BAND_ROWS - 1):
					var a := (layer * _BAND_STOPS + stop) * _BAND_ROWS + row
					_all_band_indices.append_array([a, a + 1, a + _BAND_ROWS,
							a + 1, a + _BAND_ROWS + 1, a + _BAND_ROWS])
	return _all_band_indices.slice(0, layers * (_BAND_STOPS - 1) * (_BAND_ROWS - 1) * 6)


## The part of the card back a card shows, in UV (offset, size), as
## TextureRect.STRETCH_KEEP_ASPECT_COVERED crops the whole cards'.
func _covering_crop() -> Vector4:
	var texture_size := _card_back.get_size()
	var shown := size / maxf(size.x / texture_size.x, size.y / texture_size.y) / texture_size
	var from := (Vector2.ONE - shown) / 2.0
	return Vector4(from.x, from.y, shown.x, shown.y)
