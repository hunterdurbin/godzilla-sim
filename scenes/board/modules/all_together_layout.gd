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
## opponents share the row equally. A PlayerBoard keeps its playmat's aspect
## (`PlayerBoard.VISIBLE_ASPECT`), so a board can't be both a share of the
## row's width and its full height: the row is as tall as the tallest board
## any turn draws (`needed_row_height`, at most `ROW_SHARE` of the screen),
## and on your turn at four seats the equal boards stay as tall as their
## width allows, the rest of the row a gap. Your board keeps the
## BoardColumn below at one size on every turn; the effect stack panel sits
## beside it, under the row. A turn change animates the boards to their new
## places (`RESIZE_SEC` at the Animation speed option; none when it is Off).
## Each board's text scales with the size it is drawn at, on every frame
## of the tween too (`PlayerBoard` / BoardTextScale).
##
## Inactive at Head-to-head: GameBoard calls `build` only for a table of
## three or more seats, so the two-seat board is the scene as it is.
## Desktop only: the mobile layout hides All Together (row 22).
## Any local seat: your board goes in BoardColumn with the one hand space
## left, every other seat in the row.
## Not here: cross-board targeting and controller navigation
## (BoardTargets' `top<k>` sides from `row_seats`, BoardNavGraph's row,
## OpponentChoiceAsk; hunterdurbin/godzilla-sim-issue-tracker#232), the turn tracker and
## counter HUD (TurnTrackerModule; hunterdurbin/godzilla-sim-issue-tracker#233:
## placed here), and choosing the table
## (hunterdurbin/godzilla-sim-issue-tracker#234).
##
## Talks to the board only through its public seat API (`player_boards`,
## `board_for`, `hand_for`, `hand_space_for`, `hand_space_nodes`,
## `assign_hand_spaces`, `add_seat`), four public modules' fields
## (`effect_stack.panel_top`, `system_menu.save_game_button`,
## `turn_tracker.standings`, `end_game.rematch_deck_select`) and named
## nodes, and asks the GameSession whose turn it is (`current_seat`), so a
## unit test can stand in a fake board
## (tests/unit/board/test_all_together_layout.gd).

const PlayerBoardScene := preload("res://scenes/board/PlayerBoard.tscn")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## The row's height at most, over the screen's.
const ROW_SHARE := 0.42
## On an opponent's turn, that opponent's share of the row's width, by seat
## count (hunterdurbin/godzilla-sim-issue-tracker#211 row 27: ≈50% at four
## seats, 60% at three).
const TURN_SHARE: Dictionary[int, float] = {3: 0.6, 4: 0.5}
## A shrunk opponent's height over the row's (prototype: 0.24 / 0.42).
const SHRUNK_HEIGHT := 0.57
## Space between two opponent boards, the row's left inset, and the gap
## under the row.
const GAP := 8.0
## The row's right inset: the top-right system button column stays clear.
const RIGHT_INSET := 110.0
## The system buttons' column at the top right (GameBoard.tscn: Report Bug
## … Export Log, 95 wide, 5 from the right edge, 22 tall every 25): where
## the opponent-hand and bot-cards toggles go below it, in canvas units.
const SYSTEM_COLUMN_TOP := 185.0
const SYSTEM_COLUMN_LEFT := -100.0
const SYSTEM_COLUMN_RIGHT := -5.0
const SYSTEM_BUTTON_HEIGHT := 22.0
const SYSTEM_BUTTON_GAP := 3.0
const SYSTEM_BUTTON_FONT := 11
## Space between Save Game and the rematch deck pick under it (as
## EndGameController places it at Head-to-head).
const PICK_GAP := 4.0
## The turn-change resize at Normal animation speed, in seconds.
const RESIZE_SEC := 0.35

## The chrome around the row was placed again (`_arrange_chrome`: a
## resize, the rematch pick showing or going, the preview room changing):
## SelectionController re-pins the prompt previews above the standings.
signal chrome_arranged

## True once `build` made the table's boards (an All Together table).
var active: bool = false

## The GameBoard (a Node: a unit test's fake board has the same API).
var _board: Node
## The board's GameSession (whose turn it is).
var _session: GameSession
## The opponents' row (a child of the board's VBoxContainer, above BoardArea).
var _row: Control = null
## Opponent seats left to right: next player … previous player.
var _order: Array[int] = []
## The seat whose turn the row is laid out for (-1: no one's yet).
var _turn_seat: int = -1
## Each opponent board's rect in the row now (seat → Rect2, row-local).
var _rects: Dictionary[int, Rect2] = {}
var _tween: Tween = null
## The height of the prompt's mini previews the left column makes room for
## (`set_preview_room`; 0: none up).
var _preview_room: float = 0.0
## LogPanel's bottom offset as the scene has it, before any preview room
## (`_log_offset_captured`: read at the first `_arrange_chrome`, as the log
## is placed relative to it every time after).
var _log_offset_bottom: float = 0.0
var _log_offset_captured: bool = false


func _ready() -> void:
	_board = get_parent()
	_session = BoardModule.find_session(self)


func _exit_tree() -> void:
	_kill_tween()


## Makes a board and a hand for every seat past the scene's two, puts your
## board (`local_seat`'s) in BoardColumn with one hand space and every other
## seat in the row, and lays the screen out. GameBoard calls it once the
## host session has started, before it connects the boards' and hands'
## signals (they loop `player_boards` / `player_hands`).
func build(seats: int, local_seat: int) -> void:
	active = true
	var vbox := _board.get_node("VBoxContainer") as VBoxContainer
	var column := _board.get_node("VBoxContainer/BoardArea/BoardColumn") as Control
	_row = Control.new()
	_row.name = "OpponentRow"
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_row)
	vbox.move_child(_row, _board.get_node("VBoxContainer/TopSpacer").get_index() + 1)
	for seat in range(_board.player_boards.size(), seats):
		var pboard: Control = PlayerBoardScene.instantiate()
		pboard.name = "Player%dBoard" % (seat + 1)
		pboard.player_id = seat
		pboard.is_mirrored = seat != local_seat
		pboard.viewer_seat = local_seat
		(column if seat == local_seat else _row).add_child(pboard)
		# A hand laid out as the scene's (Player1Hand: horizontal, its spacing).
		var template: CardManager = _board.hand_for(0)
		var hand := CardManager.new()
		hand.name = "Player%dHand" % (seat + 1)
		hand.layout_mode = template.layout_mode
		hand.card_spacing = template.card_spacing
		_board.add_seat(pboard, hand)
	_order = opponent_order(local_seat, seats)
	for i in range(_order.size()):
		var pboard: Control = _board.board_for(_order[i])
		if pboard.get_parent() != _row:
			pboard.reparent(_row, false)
		_row.move_child(pboard, i) # tree order = seat order
		# Placed by position and size (_apply): anchors at the top-left, or
		# the scene's full-rect anchors would fight them.
		pboard.set_anchors_preset(Control.PRESET_TOP_LEFT)
		if not pboard.is_mirrored:
			pboard.toggle_mirrored()
	# Your board: the bottom of BoardColumn, unmirrored, with one hand space
	# under it (its Head-to-head one if it had one); the other space and the
	# divider make way for the row.
	var own: Control = _board.board_for(local_seat)
	if own.get_parent() != column:
		own.reparent(column, false)
	own.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if own.is_mirrored:
		own.toggle_mirrored()
	var spaces: Array[Control] = _board.hand_space_nodes()
	var own_space: Control = _board.hand_space_for(local_seat)
	if own_space == null:
		own_space = spaces[0]
	for space in spaces:
		space.visible = space == own_space
	column.move_child(own, column.get_child_count() - 1)
	column.move_child(own_space, column.get_child_count() - 1)
	_board.assign_hand_spaces({local_seat: own_space} as Dictionary[int, Control])
	var divider := column.get_node_or_null("Divider") as Control
	if divider:
		divider.visible = false
	_turn_seat = _session.match.current_seat()
	_update_row_height()
	_row.resized.connect(_on_row_resized)
	_board.get_viewport().size_changed.connect(_update_row_height)
	_arrange_chrome.call_deferred()


## Lays the row out for `turn_seat`'s turn (GameBoard's turn_started),
## animated unless the Animation speed option is Off; the opponents' hands
## follow their boards.
func on_turn_changed(turn_seat: int) -> void:
	if not active:
		return
	_turn_seat = turn_seat
	_relayout(true)


## Back to the start of a match (a rematch) or done with the board: no
## resize playing, no remembered places; the row is laid out again at once
## for the turn now (`current_seat`).
func reset() -> void:
	_kill_tween()
	_rects.clear()
	_preview_room = 0.0
	if not active:
		return
	_turn_seat = _session.match.current_seat()
	_relayout(false)
	_arrange_chrome()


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
## all share the width. A rect is no taller than its board draws at its
## width (`PlayerBoard.VISIBLE_ASPECT`), and sits at the top. `right_inset`
## is the row's free right edge (the board's system buttons; the replay
## viewer has none there and passes GAP).
static func row_rects(order: Array[int], turn_seat: int, row_size: Vector2,
		right_inset: float = RIGHT_INSET) -> Dictionary[int, Rect2]:
	var out: Dictionary[int, Rect2] = {}
	var n := order.size()
	if n == 0:
		return out
	var width := row_size.x - GAP - right_inset
	var gaps := GAP * (n - 1)
	var grown := turn_seat in order and n > 1
	if grown and not TURN_SHARE.has(n + 1):
		push_error("AllTogetherLayout: no turn share for %d seats (TURN_SHARE); the row shares equally" % (n + 1))
		grown = false
	var turn_w: float = width * TURN_SHARE[n + 1] if grown else 0.0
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


## The row's height for `order` in `width`: the tallest board any turn draws
## (`row_rects` for each opponent's turn and for yours), at most `max_height`,
## the row's right edge `right_inset` free (`row_rects`).
static func needed_row_height(order: Array[int], width: float, max_height: float,
		right_inset: float = RIGHT_INSET) -> float:
	var tallest := 0.0
	var turns: Array[int] = order.duplicate()
	turns.append(-1) # your turn: no opponent grows
	for turn in turns:
		for rect: Rect2 in row_rects(order, turn, Vector2(width, max_height), right_inset).values():
			tallest = maxf(tallest, rect.size.y)
	return tallest


## The opponents' seats left to right across the row (`opponent_order`);
## [] until `build` (Head-to-head).
func row_seats() -> Array[int]:
	return _order.duplicate()


## Each opponent board's rect in the row now (seat → Rect2, row-local).
func current_rects() -> Dictionary[int, Rect2]:
	return _rects


## Whether the left column holds the prompt's mini previews
## (SelectionController: the effect source, the card being placed, the
## sticky pending effect). At Head-to-head they sit above the prompt panel;
## at an All Together table the standings fill that space
## (hunterdurbin/godzilla-sim-issue-tracker#332), so they go just above the
## standings (`preview_bottom`) and the log's bottom rises to make room
## while they are up (`set_preview_room`).
func has_preview_room() -> bool:
	return active and _board.turn_tracker.standings != null


## Room for previews `height` tall (0: none up): the log ends a GAP above
## them. Nothing at Head-to-head (`has_preview_room`).
func set_preview_room(height: float) -> void:
	if not has_preview_room() or is_equal_approx(height, _preview_room):
		return
	_preview_room = height
	_arrange_chrome()


## The previews' bottom edge (global y): a GAP above the standings. Only
## meaningful when `has_preview_room`.
func preview_bottom() -> float:
	var standings: Control = _board.turn_tracker.standings
	return standings.global_position.y - GAP if standings else 0.0


## Hands of the opponents in the row: each fans out above its board, mostly
## off the top edge (as the Head-to-head opponent hand), as wide as the
## board. BoardLayoutController.position_hands calls it.
func position_opponent_hands() -> void:
	if not active:
		return
	for seat in _order:
		var hand: CardManager = _board.hand_for(seat)
		var pboard: Control = _board.board_for(seat)
		if hand == null or pboard == null:
			continue
		var rect := pboard.get_global_rect()
		# Off the top edge, or dropped over the board while the opponent-hand
		# toggle is down (HandController.raise_offset).
		hand.global_position = Vector2(rect.position.x + rect.size.x * 0.5,
				_row.get_global_rect().position.y - HandController.OPPONENT_HAND_EXPAND_OFFSET
				+ _board.hand.raise_offset(false))
		# max_width spans the cards' positions: leave a card's width so the
		# last card stays over the board (and off the system buttons).
		var card_w := 0.0
		if not hand.managed_cards.is_empty():
			var card: Control = hand.managed_cards[0]
			card_w = card.size.x * card.scale.x
		hand.max_width = maxf(0.0, rect.size.x * 0.95 - card_w)
		hand.arrange_cards(false)


func _kill_tween() -> void:
	if _tween:
		_tween.kill()
		_tween = null


## The row's height (plus the GAP under it) for the screen's size now.
func _update_row_height() -> void:
	if _row == null:
		return
	var screen: Vector2 = _board.get_viewport().get_visible_rect().size
	_row.custom_minimum_size.y = needed_row_height(_order, screen.x, screen.y * ROW_SHARE) + GAP
	_relayout(false)


func _on_row_resized() -> void:
	_relayout(false)
	_arrange_chrome()


func _relayout(animate: bool) -> void:
	if _row == null or _row.size.x <= 0.0:
		return
	# The row's bottom GAP keeps the boards off yours.
	var target := row_rects(_order, _turn_seat, _row.size - Vector2(0.0, GAP))
	_kill_tween()
	var speed: float = FlightQueue.speed_for(FlightQueue.mode())
	if not animate or speed <= 0.0 or _rects.is_empty():
		_apply(target)
		return
	var from := _rects.duplicate()
	_tween = create_tween()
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
		var pboard: Control = _board.board_for(seat)
		var rect: Rect2 = rects[seat]
		pboard.position = rect.position
		pboard.size = rect.size
	position_opponent_hands()


## The screen's other parts around the row: the log and the Save Game
## button move below it, left of your board, and the turn tracker's
## standings (TurnTrackerModule.build_table: each seat's counter points)
## under the log, as wide; the effect stack panel goes below the row at the
## right. The end screen's rematch deck pick (EndGameController) goes under
## Save Game, as at Head-to-head, and the log starts under it while it shows
## (hunterdurbin/godzilla-sim-issue-tracker#327: at its Head-to-head place
## it would cover the first opponent's board); the log ends above the
## prompt's mini previews while they are up (`set_preview_room`). The
## opponent-hand toggle (every opponent's fan dropped into view over its
## board, HandController) and a bot table's bot-cards toggle join the system
## buttons' column, clear of the row; the sort button hides (it acts on one
## opponent's hand; hunterdurbin/godzilla-sim-issue-tracker#232).
## The turn tracker's phase column stays in the right spacer beside your
## board (hunterdurbin/godzilla-sim-issue-tracker#233).
func _arrange_chrome() -> void:
	var below_row := _row.position.y + _row.custom_minimum_size.y
	var sort_button: Variant = _board.get("opponent_sort_hand_button")
	if sort_button is Control:
		(sort_button as Control).visible = false
	var column_top := SYSTEM_COLUMN_TOP
	for btn: Variant in [_board.get("opponent_hand_toggle_button"), _board.hand.bot_cards_button]:
		if btn is Button:
			_into_system_column(btn as Button, column_top)
			column_top += SYSTEM_BUTTON_HEIGHT + SYSTEM_BUTTON_GAP
	var under_save := below_row
	var left := GAP
	var save: Button = _board.system_menu.save_game_button
	if save:
		save.position = Vector2(save.position.x, below_row)
		under_save = below_row + save.size.y
		left = save.position.x
	var log_top := under_save + GAP
	var pick: Control = _board.end_game.rematch_deck_select
	if pick:
		# Connected here, not in `build`: GameBoard builds the table before
		# EndGameController makes the pick (setup_rematch_deck_select).
		if not pick.visibility_changed.is_connected(_arrange_chrome):
			pick.visibility_changed.connect(_arrange_chrome)
		pick.position = Vector2(left, under_save + PICK_GAP)
		if pick.visible:
			# Down to its minimum: it keeps the height it had with its header
			# shown (EndGameController hides the header after adding it).
			pick.reset_size()
			log_top = pick.position.y + pick.size.y + GAP
	var log_panel := _board.get_node_or_null("LogPanel") as Control
	if log_panel:
		if not _log_offset_captured:
			_log_offset_bottom = log_panel.offset_bottom
			_log_offset_captured = true
		log_panel.anchor_top = 0.0
		log_panel.offset_top = log_top
		# Its bottom: the scene's, raised by the preview room while previews
		# are up, but never into its own top plus its minimum height (the
		# end screen's pick and previews together leave it at that).
		var bottom_anchor_y: float = log_panel.anchor_bottom * _board.size.y
		var room := _preview_room + GAP if _preview_room > 0.0 else 0.0
		var lowest := log_top + log_panel.get_combined_minimum_size().y - bottom_anchor_y
		log_panel.offset_bottom = maxf(_log_offset_bottom - room, lowest)
	_board.effect_stack.panel_top = below_row
	var standings: Control = _board.turn_tracker.standings
	if standings and log_panel:
		var screen: Vector2 = _board.size
		var log_left := log_panel.anchor_left * screen.x + log_panel.offset_left
		var log_right := log_panel.anchor_right * screen.x + log_panel.offset_right
		# Under the log as it is with no previews up: the standings stay put.
		var log_bottom := log_panel.anchor_bottom * screen.y + _log_offset_bottom
		standings.position = Vector2(log_left, log_bottom + GAP)
		standings.size = Vector2(maxf(log_right - log_left, standings.get_combined_minimum_size().x),
				standings.get_combined_minimum_size().y)
	chrome_arranged.emit()


## `btn` as one more of the system buttons, its top at `top`.
func _into_system_column(btn: Button, top: float) -> void:
	btn.visible = true
	btn.custom_minimum_size = Vector2.ZERO
	btn.anchor_left = 1.0
	btn.anchor_right = 1.0
	btn.anchor_top = 0.0
	btn.anchor_bottom = 0.0
	btn.offset_left = SYSTEM_COLUMN_LEFT
	btn.offset_right = SYSTEM_COLUMN_RIGHT
	btn.offset_top = top
	btn.offset_bottom = top + SYSTEM_BUTTON_HEIGHT
	btn.add_theme_font_size_override("font_size", SYSTEM_BUTTON_FONT)
