extends MobileSafeArea

## A display for the mobile layout in headless and desktop runs: as large as
## the canvas, with the insets set here. Put on a board's MobileSafeArea node
## before the board enters the tree.

## Left, top, right, bottom.
var insets: Vector4 = Vector4.ZERO


func _screen_size() -> Vector2i:
	return Vector2i(get_viewport().get_visible_rect().size)


func _screen_safe_area() -> Rect2i:
	var origin := Vector2i(int(insets.x), int(insets.y))
	return Rect2i(origin, _screen_size() - origin - Vector2i(int(insets.z), int(insets.w)))
