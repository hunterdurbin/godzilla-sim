class_name ReplayTableLayout
extends RefCounted

## The replay viewer's All Together board (hunterdurbin/godzilla-sim-issue-tracker#346,
## part c of #235, spec Q254): the board's "Mix" layout through
## AllTogetherLayout's pure statics, on the viewer's own nodes. The watched
## seat's board fills the bottom of the viewer's BoardColumn; every other
## seat's board sits in a row above it (`row`), turned 180°, in seat order
## from the watched seat (`AllTogetherLayout.opponent_order`: the next
## player on the left … the previous player on the right). On an opponent's
## turn its board grows in place and the others shrink beside it
## (`AllTogetherLayout.row_rects`); the row is as tall as the tallest board
## any turn draws (`AllTogetherLayout.needed_row_height`), at most `ROW_SHARE`
## of the column. A step that changes the turn lays the row out again at
## once (a replay seeks; nothing animates).
##
## The board's row leaves `AllTogetherLayout.RIGHT_INSET` free for its
## system buttons; the replay has none there, so its row keeps one GAP free
## at the right edge as at the left (`row_rects`, `row_height`).

## The row's height at most, over the board column's.
const ROW_SHARE := 0.5
## The row's free right edge.
const RIGHT_INSET := AllTogetherLayout.GAP

## The opponents' row (BoardColumn's first child; the watched board under it).
var row: Control
## Opponent seats left to right.
var order: Array[int] = []
## Each opponent's board, by seat.
var _boards: Dictionary[int, Control] = {}
## The seat whose turn the row is laid out for (-1: no one's yet).
var _turn_seat: int = -1


func _init(table_row: Control, watched_seat: int, seats: int, boards: Dictionary[int, Control]) -> void:
	row = table_row
	order = AllTogetherLayout.opponent_order(watched_seat, seats)
	_boards = boards


## Lay `boards` (every seat's PlayerBoard, by seat: unparented, each
## mirrored unless it is `watched_seat`'s) into the empty `column`: an
## "OpponentRow" with every other seat's board in seat order from the
## watched seat (placed by position and size, `apply`), the watched seat's
## board under it filling the rest. Returns the layout, already wired to
## the row's resizes; size it with `fit`.
static func build(column: Control, boards: Array[Control], watched_seat: int) -> ReplayTableLayout:
	var table_row := Control.new()
	table_row.name = "OpponentRow"
	table_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(table_row)
	var row_boards: Dictionary[int, Control] = {}
	for seat in range(boards.size()):
		if seat != watched_seat:
			row_boards[seat] = boards[seat]
	var layout := ReplayTableLayout.new(table_row, watched_seat, boards.size(), row_boards)
	for seat in layout.order:
		var pboard: Control = row_boards[seat]
		table_row.add_child(pboard) # tree order = seat order, left to right
		# Placed by position and size: anchors at the top-left, or the
		# scene's full-rect anchors would fight them.
		pboard.set_anchors_preset(Control.PRESET_TOP_LEFT)
	column.add_child(boards[watched_seat])
	table_row.resized.connect(layout.apply)
	return layout


## The opponents' boards' rects in a row of `row_size` on `turn_seat`'s turn
## (row-local; seat → Rect2): AllTogetherLayout.row_rects with the replay's
## right edge.
static func row_rects(seat_order: Array[int], turn_seat: int, row_size: Vector2) -> Dictionary[int, Rect2]:
	return AllTogetherLayout.row_rects(seat_order, turn_seat, row_size, RIGHT_INSET)


## The row's height for `seat_order` in `width` (the tallest board any turn
## draws), at most `max_height`: AllTogetherLayout.needed_row_height with the
## replay's right edge.
static func row_height(seat_order: Array[int], width: float, max_height: float) -> float:
	return AllTogetherLayout.needed_row_height(seat_order, width, max_height, RIGHT_INSET)


## Lay the row out for `turn_seat`'s turn (a step's turn seat).
func set_turn(turn_seat: int) -> void:
	if turn_seat == _turn_seat:
		return
	_turn_seat = turn_seat
	apply()


## Size the row for a board column `column_size` big, then place the boards.
func fit(column_size: Vector2) -> void:
	if column_size.x <= 0.0:
		return
	row.custom_minimum_size.y = row_height(order, column_size.x,
			column_size.y * ROW_SHARE) + AllTogetherLayout.GAP
	apply()


## Place every opponent's board in the row as it is now (the row's bottom
## GAP keeps them off the watched board).
func apply() -> void:
	if row.size.x <= 0.0:
		return
	var rects := row_rects(order, _turn_seat, row.size - Vector2(0.0, AllTogetherLayout.GAP))
	for seat: int in rects:
		var pboard: Control = _boards.get(seat)
		if pboard == null:
			continue
		pboard.position = rects[seat].position
		pboard.size = rects[seat].size
