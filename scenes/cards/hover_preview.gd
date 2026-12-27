class_name HoverPreview
extends Control

## The big card shown while a card is hovered (or under the pad cursor), on
## the live board (LookController) and in the replay viewer
## (hunterdurbin/godzilla-sim-issue-tracker#360 row 24). It only draws: the
## screen says where (`area`), at which layer (`z_index`) and when
## (`show_card`, `hide`). A strategy card lies on its side, as on the board.
## It never takes the mouse.

const CARD_RATIO := 5.0 / 7.0
## The dark backing's rim around the card.
const PADDING := 6.0
const BACKING_COLOR := Color(0.0, 0.0, 0.0, 0.4)
const DEFAULT_CARD_SCENE: PackedScene = preload("res://scenes/cards/Card.tscn")

## func(sideways: bool) -> Rect2: where the card may go, in the parent's
## coordinates; the card is fitted into it. Asked on every `show_card`, so it
## follows a resized screen. Set it before the first one.
var area: Callable
## A sideways card sits against the area's right edge instead of its middle.
var sideways_flush_right: bool = false
## The card drawn, its last hovered data kept while hidden.
var card: Control

var _backing: Panel


func _init(card_scene: PackedScene = DEFAULT_CARD_SCENE) -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backing = Panel.new()
	_backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = BACKING_COLOR
	style.set_corner_radius_all(8)
	_backing.add_theme_stylebox_override("panel", style)
	add_child(_backing)
	card = card_scene.instantiate()
	card.drag_enabled = false
	card.hover_scale = 1.0
	card.hover_lift = 0.0
	add_child(card)


func _ready() -> void:
	# After the card's own _ready, which builds children and sets filters.
	_ignore_mouse(card)


## Show `data` with its badges: `play_cost_modifier` and `power_preview` 0
## and `threat_preview` -1 show none. Empty data changes nothing.
func show_card(data: Dictionary, play_cost_modifier: int = 0, power_preview: int = 0, threat_preview: int = -1) -> void:
	if data.is_empty():
		return
	card.set_card_data_dict(data)
	card.set_play_cost_modifier(play_cost_modifier)
	card.set_power_preview(power_preview)
	card.set_threat_preview(threat_preview)
	_place(data.get("card_type", -1) == CardEnums.CardType.STRATEGY)
	show()
	# The badge turns with the card: after the rotation is set.
	card.update_play_cost_badge_layout()


## Fit the card and its backing into the area.
func _place(sideways: bool) -> void:
	var rect: Rect2 = area.call(sideways)
	position = rect.position
	size = rect.size
	# As drawn: a sideways card is as wide as the upright one is tall.
	var ratio := 1.0 / CARD_RATIO if sideways else CARD_RATIO
	var drawn := Vector2(rect.size.x, rect.size.x / ratio)
	if drawn.y > rect.size.y:
		drawn = Vector2(rect.size.y * ratio, rect.size.y)
	var corner := (rect.size - drawn) / 2.0
	if sideways and sideways_flush_right:
		corner.x = rect.size.x - drawn.x
	_backing.position = corner - Vector2.ONE * PADDING
	_backing.size = drawn + Vector2.ONE * PADDING * 2.0
	card.size = Vector2(drawn.y, drawn.x) if sideways else drawn
	card.pivot_offset = card.size / 2.0
	card.rotation = -PI / 2.0 if sideways else 0.0
	card.scale = Vector2.ONE
	card.position = corner + (drawn - card.size) / 2.0


static func _ignore_mouse(node: Control) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		if child is Control:
			_ignore_mouse(child)
