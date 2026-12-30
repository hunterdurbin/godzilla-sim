class_name CardCalloutView
extends Control

## One card shown enlarged with labelled callouts
## (hunterdurbin/godzilla-sim-issue-tracker#152 row 11; a step's `card`):
## the lesson layer's card spotlight. Owns its own Card instance (never a
## board card), anchors each callout through CardAnatomy (per card frame)
## and stacks the labels per side so they never overlap. Children, in drawing
## order: the card, the lines, the labels. Full-rect, ignores
## the pointer; the layer calls `layout(card_rect)` every frame.

const CARD_SCENE := preload("res://scenes/cards/Card.tscn")
## Card.tscn's own size: portrait battle / monster, and a strategy card
## before its -90° turn.
const CARD_SIZE := Vector2(150, 210)
const LINE_COLOR := Color(0.95, 0.75, 0.25)
const OUTLINE_COLOR := Color(0.04, 0.05, 0.08)
const LINE_WIDTH := 2.0
const LINE_OUTLINE_WIDTH := 5.0
const MARK_RADIUS := 4.5
const MARK_OUTLINE_RADIUS := 6.5
const LABEL_GAP := 48.0
const LABEL_SPACING := 8.0

## Draws the callouts' lines and marks, over the card and under the labels.
var lines: Control = null
var _card: Control = null
var _card_type: int = CardEnums.CardType.BATTLE
var _labels: Array[Label] = []
## Label -> its line (PackedVector2Array, screen), set by layout.
var _paths: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Show card `card_id` (base id) with `callouts` (CardAnatomy names). An
## unknown card or callout is reported and left out.
func show_card(card_id: String, callouts: Array[String]) -> void:
	clear()
	var data: Dictionary = CardData.get_card_by_id(card_id)
	if data.is_empty():
		push_warning("[CardCalloutView] unknown card %s" % card_id)
		return
	_card_type = int(data.get("card_type", CardEnums.CardType.BATTLE))
	_card = CARD_SCENE.instantiate()
	_card.skip_effect_load = true
	_card.drag_enabled = false
	_card.is_selectable = false
	_card.hover_scale = 1.0
	_card.hover_lift = 0.0
	add_child(_card)
	_card.set_card_data_dict(data.duplicate(true))
	for node in _card.find_children("*", "Control", true, false):
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines = Control.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.draw.connect(_draw_lines)
	add_child(lines)
	for callout_name in callouts:
		var spec := CardAnatomy.callout(_card_type, callout_name)
		if spec.is_empty():
			push_warning("[CardCalloutView] %s has no '%s' callout" % [card_id, callout_name])
			continue
		_labels.append(_make_label(callout_name, spec))
	visible = true


func clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_card = null
	lines = null
	_labels.clear()
	_paths.clear()
	visible = false


func has_card() -> bool:
	return _card != null


## The card's shown size for a given height: portrait, or landscape for a
## strategy card.
func shown_size(height: float) -> Vector2:
	if _card_type == CardEnums.CardType.STRATEGY:
		return Vector2(CARD_SIZE.y / CARD_SIZE.x * height, height)
	return Vector2(CARD_SIZE.x / CARD_SIZE.y * height, height)


## Draw the card filling `rect` (screen space, the card's upright bounds)
## and lay the callouts out around it. Returns the screen rects covered by
## the card and the labels.
func layout(rect: Rect2) -> Array[Rect2]:
	var covered: Array[Rect2] = []
	if _card == null:
		return covered
	# Card.tscn scales around a centred pivot (hover tween): zero it, or the
	# drawn card drifts away from its rect (hunterdurbin/godzilla-sim-issue-tracker#156 findings, piece 4).
	_card.pivot_offset = Vector2.ZERO
	_card.size = CARD_SIZE
	if _card_type == CardEnums.CardType.STRATEGY:
		var s := rect.size.y / CARD_SIZE.x
		_card.scale = Vector2(s, s)
		_card.rotation = deg_to_rad(-90)
		_card.position = rect.position + Vector2(0, rect.size.y)
	else:
		var s := rect.size.y / CARD_SIZE.y
		_card.scale = Vector2(s, s)
		_card.rotation = 0.0
		_card.position = rect.position
	var card_rect := (_card.get_global_transform() * Rect2(Vector2.ZERO, _card.size)).abs()
	covered.append(card_rect)
	var per_side := {"left": [] as Array[Label], "right": [] as Array[Label]}
	for label in _labels:
		(per_side[label.get_meta("side")] as Array[Label]).append(label)
	for side: String in per_side:
		var list: Array[Label] = per_side[side]
		list.sort_custom(func(a: Label, b: Label) -> bool:
			return _label_height(a) < _label_height(b))
		var next_free := -INF
		for label in list:
			label.reset_size()
			var x := card_rect.position.x - label.size.x - LABEL_GAP if side == "left" \
					else card_rect.end.x + LABEL_GAP
			var y := maxf(card_rect.position.y + card_rect.size.y * _label_height(label) - label.size.y * 0.5, next_free)
			label.position = Vector2(x, y)
			next_free = y + label.size.y + LABEL_SPACING
		# A stack that runs off the bottom of the screen (the corner fields
		# sit at the card's foot) slides up as a whole, keeping its spacing.
		if not list.is_empty():
			var overflow := list[-1].position.y + list[-1].size.y - (size.y - LABEL_SPACING)
			if overflow > 0.0:
				for label in list:
					label.position.y -= overflow
	for label in _labels:
		covered.append(Rect2(label.position, label.size))
		var path := PackedVector2Array([label.position
				+ Vector2(label.size.x if label.get_meta("side") == "left" else 0.0, label.size.y * 0.5)])
		for point: Vector2 in label.get_meta("points"):
			path.append(card_rect.position + card_rect.size * point)
		_paths[label] = path
	lines.queue_redraw()
	return covered


## The height a label is centred on, as a fraction of the card: where its line
## meets the card.
func _label_height(label: Label) -> float:
	return (label.get_meta("points") as Array[Vector2])[0].y


## Callout name -> its line as laid out (screen): from the label's edge, over
## the anchor's bends, to the mark on its field.
func paths() -> Dictionary:
	var out := {}
	for label: Label in _paths:
		out[label.get_meta("callout")] = _paths[label]
	return out


## Where a callout's label is drawn (screen).
func label_rect(callout_name: String) -> Rect2:
	for label in _labels:
		if label.get_meta("callout") == callout_name:
			return Rect2(label.position, label.size)
	return Rect2()


## Gold over a dark outline, so the lines read on light and dark art alike.
## Every outline first: none darkens another callout's gold.
func _draw_lines() -> void:
	for path: PackedVector2Array in _paths.values():
		lines.draw_polyline(path, OUTLINE_COLOR, LINE_OUTLINE_WIDTH, true)
		lines.draw_circle(path[-1], MARK_OUTLINE_RADIUS, OUTLINE_COLOR, true, -1.0, true)
	for path: PackedVector2Array in _paths.values():
		lines.draw_polyline(path, LINE_COLOR, LINE_WIDTH, true)
		lines.draw_circle(path[-1], MARK_RADIUS, LINE_COLOR, true, -1.0, true)


func _make_label(callout_name: String, spec: Dictionary) -> Label:
	var label := Label.new()
	label.text = tr(CardAnatomy.label_key(callout_name))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.55))
	label.add_theme_font_size_override("font_size", 18)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.04, 0.05, 0.08, 0.92)
	bg.border_color = LINE_COLOR
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(4)
	bg.set_content_margin_all(5)
	label.add_theme_stylebox_override("normal", bg)
	var points: Array[Vector2] = []
	points.assign(spec["bends"])
	points.append(spec["anchor"])
	label.set_meta("points", points)
	label.set_meta("side", spec["side"])
	label.set_meta("callout", callout_name)
	add_child(label)
	return label
