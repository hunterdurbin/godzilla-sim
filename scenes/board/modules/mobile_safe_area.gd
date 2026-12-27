class_name MobileSafeArea
extends Node

## The screen's safe area as the mobile layout sees it, public as
## `GameBoard.mobile.safe_area` (hunterdurbin/godzilla-sim-issue-tracker#310):
## how far in from each edge the notch, a cutout or the home bar reaches.
## Chrome placed near an edge keeps clear of it.
##
## The board members it may touch are capped
## (scripts/tools/check_board_member_caps.py).

## Insets in canvas units, set by `apply`; all zero on desktop and before
## the mobile layout applies.
var left: float = 0.0
var right: float = 0.0
var top: float = 0.0
var bottom: float = 0.0

var _board: Node


func _ready() -> void:
	_board = get_parent().get_parent()


## Whether no side or top inset is known: the display may report its safe
## area only a moment after launch (MobileLayout retries).
func is_unset() -> bool:
	return left == 0.0 and right == 0.0 and top == 0.0


## Re-reads the insets and pads the board's VBox by them: as the mobile
## layout applies and on every board resize while it shows.
func apply() -> void:
	var safe_area := DisplayServer.get_display_safe_area()
	var screen_size := DisplayServer.screen_get_size()
	if screen_size.x > 0 and screen_size.y > 0:
		var viewport_size := get_viewport().get_visible_rect().size
		var scale_x := viewport_size.x / float(screen_size.x)
		var scale_y := viewport_size.y / float(screen_size.y)
		left = safe_area.position.x * scale_x
		top = safe_area.position.y * scale_y
		right = (screen_size.x - (safe_area.position.x + safe_area.size.x)) * scale_x
		bottom = (screen_size.y - (safe_area.position.y + safe_area.size.y)) * scale_y
		var vbox := _board.get_node("VBoxContainer")
		vbox.offset_left = left
		vbox.offset_right = - right
		vbox.offset_top = top
