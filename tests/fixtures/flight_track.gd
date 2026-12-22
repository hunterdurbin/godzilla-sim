extends RefCounted

## One flight stand-in's path, recorded as the queue puts it, not sampled
## once a frame: a single long frame can cover a whole flight, so the last
## frame a test sees it in flight may still be its take-off
## (hunterdurbin/godzilla-sim-issue-tracker#299). Start it the frame the
## stand-in first shows (`FlightTrack.new(fly)`); read it after the queue
## drains.

## Every global origin (top-left corner) the stand-in stood at, in order,
## starting where it stood when tracked.
var origins: Array[Vector2] = []
## Its size before any scaling (as FlightQueue._card_xf takes it).
var natural := Vector2.ZERO
## Whether it left the tree (landed and freed), and how it stood then:
## the landing pose.
var gone := false
var last_origin := Vector2.INF
var last_face_down := false
var last_alpha := 1.0

var _fly: Control


func _init(fly: Control) -> void:
	_fly = fly
	natural = fly.size
	origins.append(_origin())
	fly.item_rect_changed.connect(_on_put)
	fly.tree_exiting.connect(_on_exit)


## Whether it stood (within `tolerance`) where FlightQueue fits a card in
## the field slot `rect`, at some point of its path.
func stood_fitted_in(rect: Rect2, tolerance: float = 2.0) -> bool:
	var at := fitted(rect)
	for origin in origins:
		if origin.distance_to(at) < tolerance:
			return true
	return false


## Where its corner sits fitted in the field slot `rect` (FlightQueue._card_xf).
func fitted(rect: Rect2) -> Vector2:
	return FlightQueue._card_xf(rect, natural).origin


func _origin() -> Vector2:
	return _fly.get_global_transform() * Vector2.ZERO


func _on_put() -> void:
	var at := _origin()
	if origins.is_empty() or origins.back() != at:
		origins.append(at)


func _on_exit() -> void:
	gone = true
	last_origin = _origin()
	last_face_down = _fly.is_face_down
	last_alpha = _fly.modulate.a
