extends MobileChatBar

## A phone's display and on-screen keyboard for the floating chat bar in
## headless and desktop runs, both in the display's own pixels. Put on a
## board's MobileChatBar node before the board enters the tree: the layout then
## builds the bar where a phone's does.

var screen: Vector2i = Vector2i(1280, 720)
var keyboard: int = 0


func _has_keyboard() -> bool:
	return true


func _keyboard_height() -> int:
	return keyboard


func _screen_size() -> Vector2i:
	return screen
