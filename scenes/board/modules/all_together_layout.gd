class_name AllTogetherLayout
extends Node
## The All Together board (hunterdurbin/godzilla-sim-issue-tracker#231;
## hunterdurbin/godzilla-sim-issue-tracker#211 rows 19, 27, the "Mix" layout picked in
## hunterdurbin/godzilla-sim-issue-tracker#230): every opponent's
## PlayerBoard side by side in one row across the top, in seat order (the
## next player on the left … the previous player on the right), each turned
## 180° like Player2Board at Head-to-head. On an opponent's turn its board
## grows in place (`TURN_SHARE` of the row's width, the row's full height)
## and the others shrink beside it (`SHRUNK_HEIGHT`); on your own turn the
## opponents share the row equally at full height. Your board keeps the
## BoardColumn below at one size on every turn; the effect stack panel sits
## beside it, under the row. A turn change animates the boards to their new
## places (`RESIZE_SEC` at the Animation speed option; none when it is Off).
## A board drawn narrower than `COMPACT_WIDTH` turns compact
## (`PlayerBoard.set_compact`).
##
## Inactive at Head-to-head: GameBoard calls `build` only for a table of
## three or more seats, so the two-seat board is the scene as it is.
## Desktop only: the mobile layout hides All Together (row 22).
## Not here: cross-board targeting and controller navigation (#232), the
## turn tracker and counter HUD (#233; the two-seat tracker is hidden), and
## choosing the table (#234).

const PlayerBoardScene := preload("res://scenes/board/PlayerBoard.tscn")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The row's height over the viewport's (the turn player's board height,
## plus a GAP above your board).
const ROW_SHARE := 0.42
## On an opponent's turn, that opponent's share of the row's width, by seat
## count (row 27: ≈50% at four seats, 60% at three).
const TURN_SHARE := {3: 0.6, 4: 0.5}
## A shrunk opponent's height over the row's (prototype: 0.24 / 0.42).
const SHRUNK_HEIGHT := 0.57
## Space between two opponent boards, and the row's left inset.
const GAP := 8.0
## The row's right inset: the top-right system button column stays clear.
const RIGHT_INSET := 110.0
## A board drawn narrower than this turns compact.
const COMPACT_WIDTH := 420.0
## The turn-change resize at Normal animation speed, in seconds.
const RESIZE_SEC := 0.35

## True once `build` made the table's boards (an All Together table).
var active: bool = false

var _board: GameBoard
## The opponents' row (a child of the board's VBoxContainer, above BoardArea).
var _row: Control = null
## Opponent seats left to right: next player … previous player.
var _order: Array[int] = []
## Each opponent board's rect in the row now (seat → Rect2, row-local).
var _rects: Dictionary[int, Rect2] = {}
var _tween: Tween = null


func _ready() -> void:
	_board = get_parent() as GameBoard


## Makes a board and a hand for every seat past the scene's two, puts the
## opponents in the row and lays the screen out for `seats` seats. GameBoard
## calls it once the host session has started, before it connects the
## boards' and hands' signals (they loop `player_boards` / `player_hands`).
func build(seats: int, local_seat: int) -> void:
	active = true
	var vbox := _board.get_node("VBoxContainer") as VBoxContainer
	_row = Control.new()
	_row.name = "OpponentRow"
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_row)
	vbox.move_child(_row, _board.get_node("VBoxContainer/TopSpacer").get_index() + 1)
	var last_hand: Node = _board.hand_for(_board.player_hands.size() - 1)
	for seat in range(_board.player_boards.size(), seats):
		var pboard: Control = PlayerBoardScene.instantiate()
		pboard.name = "Player%dBoard" % (seat + 1)
		pboard.player_id = seat
		pboard.is_mirrored = true
		var hand := CardManager.new()
		hand.name = "Player%dHand" % (seat + 1)
		hand.card_spacing = 120.0
		last_hand.add_sibling(hand)
		last_hand = hand
		_board.player_boards.append(pboard)
		_board.player_hands.append(hand)
		_row.add_child(pboard) # ready: mirrored as Player2Board
		pboard.hand_manager = hand
	_order = opponent_order(local_seat, seats)
	for i in range(_order.size()):
		var pboard := _board.board_for(_order[i])
		if pboard.get_parent() != _row:
			pboard.reparent(_row, false)
		_row.move_child(pboard, i) # tree order = seat order
		if not pboard.is_mirrored:
			pboard.toggle_mirrored()
	# Seat 1's hand space and the Head-to-head divider make way for the row.
	_board.get_node("VBoxContainer/BoardArea/BoardColumn/Divider").visible = false
	var top_space := _board.hand_space_for(1)
	if top_space:
		top_space.visible = false
	_row.custom_minimum_size.y = _board.get_viewport().get_visible_rect().size.y * ROW_SHARE
	_row.resized.connect(_on_row_resized)
	_arrange_chrome.call_deferred()


## Lays the row out for the new turn player's turn (GameBoard's
## turn_started), animated unless the Animation speed option is Off; the
## opponents' hands follow their boards.
func on_turn_changed(_turn_seat: int) -> void:
	if active:
		_relayout(true)


## `local_seat`'s opponents left to right across the row: the next player
## (to the left) … the previous player (to the right).
static func opponent_order(local_seat: int, seats: int) -> Array[int]:
	var order: Array[int] = []
	for offset in range(1, seats):
		order.append((local_seat + offset) % seats)
	return order


## The opponents' boards' rects in a row of `row_size` on `turn_seat`'s turn
## (row-local; seat → Rect2), `order` left to right. On an opponent's turn
## that opponent takes `TURN_SHARE` of the width at full height and the
## others share the rest at `SHRUNK_HEIGHT`; on another seat's turn (yours)
## all share the width at full height. A rect is no taller than its board
## draws at its width (`PlayerBoard.VISIBLE_ASPECT`), and sits at the top.
static func row_rects(order: Array[int], turn_seat: int, row_size: Vector2) -> Dictionary[int, Rect2]:
	var out: Dictionary[int, Rect2] = {}
	var n := order.size()
	if n == 0:
		return out
	var width := row_size.x - GAP - RIGHT_INSET
	var gaps := GAP * (n - 1)
	var grown := turn_seat in order and n > 1
	var turn_w: float = width * float(TURN_SHARE.get(n + 1, 0.5)) if grown else 0.0
	var other_w: float = (width - turn_w - gaps) / float(n - 1 if grown else n)
	var x := GAP
	for seat in order:
		var is_turn := grown and seat == turn_seat
		var w: float = turn_w if is_turn else other_w
		var h: float = row_size.y if is_turn or not grown else row_size.y * SHRUNK_HEIGHT
		h = minf(h, w / PlayerBoardScript.VISIBLE_ASPECT)
		out[seat] = Rect2(x, 0.0, w, h)
		x += w + GAP
	return out


## Hands of the opponents in the row: each fans out above its board, mostly
## off the top edge (as the Head-to-head opponent hand), as wide as the
## board. BoardLayoutController._position_hands calls it.
func position_opponent_hands() -> void:
	if not active:
		return
	for seat in _order:
		var hand := _board.hand_for(seat)
		var pboard := _board.board_for(seat)
		if hand == null or pboard == null:
			continue
		var rect := pboard.get_global_rect()
		hand.global_position = Vector2(rect.position.x + rect.size.x * 0.5,
				_row.get_global_rect().position.y - _board.OPPONENT_HAND_EXPAND_OFFSET)
		hand.max_width = rect.size.x * 0.95
		hand.arrange_cards(false)


func _on_row_resized() -> void:
	_relayout(false)
	_arrange_chrome()


func _relayout(animate: bool) -> void:
	if _row == null or _row.size.x <= 0.0:
		return
	# The row's bottom GAP keeps the boards off yours.
	var target := row_rects(_order, _board._get_current_pid(), _row.size - Vector2(0.0, GAP))
	if _tween:
		_tween.kill()
		_tween = null
	var speed: float = FlightQueue.speed_for(FlightQueue.mode())
	if not animate or speed <= 0.0 or _rects.is_empty():
		_apply(target)
		return
	var from := _rects.duplicate()
	_tween = _board.create_tween()
	_tween.tween_method(func(t: float) -> void: _apply(_lerp_rects(from, target, t)),
			0.0, 1.0, RESIZE_SEC / speed).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


static func _lerp_rects(from: Dictionary[int, Rect2], to: Dictionary[int, Rect2], t: float) -> Dictionary[int, Rect2]:
	var out: Dictionary[int, Rect2] = {}
	for seat: int in to:
		var a: Rect2 = from.get(seat, to[seat])
		var b: Rect2 = to[seat]
		out[seat] = Rect2(a.position.lerp(b.position, t), a.size.lerp(b.size, t))
	return out


func _apply(rects: Dictionary[int, Rect2]) -> void:
	_rects = rects
	for seat: int in rects:
		var pboard := _board.board_for(seat)
		var rect: Rect2 = rects[seat]
		pboard.position = rect.position
		pboard.size = rect.size
		pboard.set_compact(minf(rect.size.x, rect.size.y * PlayerBoardScript.VISIBLE_ASPECT) < COMPACT_WIDTH)
	position_opponent_hands()


## The screen's other parts around the row: the log, the Save Game button
## and the effect stack panel move below it, beside your board; the
## Head-to-head turn tracker (two seats; the All Together one is
## hunterdurbin/godzilla-sim-issue-tracker#233) and the opponent-hand
## buttons (one opponent hand; #232) hide.
func _arrange_chrome() -> void:
	var below_row := _row.position.y + _row.custom_minimum_size.y + GAP
	_board.get_node("VBoxContainer/BoardArea/RightSpacer/TurnTracker").visible = false
	for btn: Control in [_board.opponent_hand_toggle_button, _board.opponent_sort_hand_button]:
		btn.visible = false
	var log_top := below_row
	var save: Button = _board._sys_menu._save_game_button
	if save:
		save.position = Vector2(save.position.x, below_row)
		log_top = below_row + save.size.y + GAP
	var log_panel := _board.get_node("LogPanel") as Control
	log_panel.anchor_top = 0.0
	log_panel.offset_top = log_top
	_board._effect_stack.panel_top = below_row
