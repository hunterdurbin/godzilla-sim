class_name BoardLayoutController
extends Node
## Board arrangement, public as `GameBoard.layout`: local-player mirroring,
## hand positioning, button text fitting, the desktop hand button stacks and
## each hand's face. scenes/board/modules/README.md, `board_layout_controller.gd` row.

## The styles a button's label is laid out in.
const LABEL_STYLES: Array[StringName] = [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]

var _board: GameBoard
## The board's session (BoardModule.find_session, kept from _ready).
var _session: GameSession
var _table: TableView
## What Confirm says, with no line break: `btn_confirm.text` may hold one on
## desktop. Read-only outside (`set_confirm_text`).
var confirm_text: String = ""
## The size Confirm's text is drawn at on desktop where it fits (0: the
## theme's, until the first phase step is answered).
var _confirm_font_size: int = 0


func _ready() -> void:
	_board = get_parent() as GameBoard
	_session = BoardModule.find_session(self)
	_table = BoardModule.find_table(self)


## A client seated second: swaps the hands, boards and turn tracker so the
## local seat sits at the bottom. Once, from the board's _ready.
func arrange_for_local_player() -> void:
	if _table.viewer() != 1:
		return

	var board_column := _board.get_node("VBoxContainer/BoardArea/BoardColumn")

	# Swap hand spaces and boards: local (P2) to bottom, opponent (P1) to top
	# Default order: P2HandSpace(0), P2Board(1), Divider(2), P1Board(3), P1HandSpace(4)
	# Target order:  P1HandSpace(0), P1Board(1), Divider(2), P2Board(3), P2HandSpace(4)
	var divider := board_column.get_node("Divider")
	board_column.move_child(_board.hand_space_for(0), 0)
	board_column.move_child(_board.board_for(0), 1)
	board_column.move_child(divider, 2)
	board_column.move_child(_board.board_for(1), 3)
	board_column.move_child(_board.hand_space_for(1), 4)

	# Toggle mirroring (P1 now at top needs mirroring, P2 at bottom doesn't)
	_board.board_for(0).toggle_mirrored()
	_board.board_for(1).toggle_mirrored()

	# Swap turn tracker: local player (P2) to bottom, opponent (P1) to top
	var tracker := _board.get_node("VBoxContainer/BoardArea/RightSpacer/TurnTracker")
	var children: Array[Node] = []
	for child in tracker.get_children():
		children.append(child)
	var sep_idx := -1
	for i in range(children.size()):
		if children[i].name == "Separator":
			sep_idx = i
			break
	# Reorder: P1 section, separator, P2 section
	var new_order: Array[Node] = []
	new_order.append_array(children.slice(sep_idx + 1))
	new_order.append(children[sep_idx])
	new_order.append_array(children.slice(0, sep_idx))
	for i in range(new_order.size()):
		tracker.move_child(new_order[i], i)


## Places every hand over its hand space (and the mobile hand stacks); run
## deferred after anything that moves the hand spaces or a hand's cards.
func position_hands() -> void:
	var local_hand: Node2D = _board.hand_for(_table.viewer())
	var local_space: Control = _board.hand_space_for(_table.viewer())
	# All Together: no one opponent (-1); every opponent's hand fans out over
	# its board in the row instead.
	var opponent_hand: Node2D = _board.hand_for(_table.head_to_head_opponent_seat())
	var opponent_space: Control = _board.hand_space_for(_table.head_to_head_opponent_seat())
	_board.all_together_layout.position_opponent_hands()
	var on_mobile := _board.mobile.is_mobile_layout

	# On mobile the action panel is full-width at the bottom, so hand can be centered.
	# On desktop, shift hand left to avoid the right-side action panel.
	var hand_center_x: float = 0.5 if on_mobile else 0.35
	var hand_width_pct: float = 0.92 if on_mobile else 0.95
	# Cap mobile hand width so cards don't cover action buttons
	const MOBILE_MAX_HAND_WIDTH := 700.0

	# On mobile, center hands on the viewport (scene) center, or with the
	# boards where a narrow screen shifts them.
	var viewport_center_x: float = get_viewport().get_visible_rect().size.x / 2.0 + _board.mobile.board_shift

	# Local player hand: visible, centered in hand space
	if local_space and local_hand:
		var rect := local_space.get_global_rect()
		var y_offset: float = _board.hand.raise_offset(true)
		var center_x := viewport_center_x if on_mobile else rect.position.x + rect.size.x * hand_center_x
		# Cards are positioned by top-left corner, so the visual center of the
		# arc is shifted right by half a card width. Compensate on mobile.
		if on_mobile and not local_hand.managed_cards.is_empty():
			var c: Control = local_hand.managed_cards[0]
			center_x -= c.size.x * c.scale.x / 2.0
		local_hand.global_position = Vector2(center_x, rect.position.y + rect.size.y / 2.0 + y_offset)
		var width := rect.size.x * hand_width_pct
		if on_mobile:
			width = minf(width, MOBILE_MAX_HAND_WIDTH)
		local_hand.max_width = width
		local_hand.arrange_cards(false)

		# Position local hand button stack at the bottom, left of the max-width hand edge
		if on_mobile and not local_hand.managed_cards.is_empty():
			var hand_stack := _board.get_node("HandButtonStack") as HBoxContainer
			var stack_w := MobileLayout.HAND_STACK_W
			var stack_h := 60.0
			var cards_left: float = center_x - width / 2.0
			hand_stack.anchor_left = 0.0
			hand_stack.anchor_right = 0.0
			hand_stack.anchor_top = 1.0
			hand_stack.anchor_bottom = 1.0
			hand_stack.offset_left = _mobile_stack_left(cards_left - stack_w)
			hand_stack.offset_right = hand_stack.offset_left + stack_w
			var bot_pad := maxf(20.0, _board.mobile.safe_area.bottom + 4.0)
			hand_stack.offset_top = - (stack_h + bot_pad - 4.0)
			hand_stack.offset_bottom = - bot_pad

			_board.mobile.place_view_toggle_above(hand_stack)

	# Opponent hand: mostly off-screen at top edge
	if opponent_space and opponent_hand:
		var rect := opponent_space.get_global_rect()
		var center_x := viewport_center_x if on_mobile else rect.position.x + rect.size.x * hand_center_x
		if on_mobile and not opponent_hand.managed_cards.is_empty():
			var c: Control = opponent_hand.managed_cards[0]
			center_x -= c.size.x * c.scale.x / 2.0
		var opp_base_y := rect.position.y - HandController.OPPONENT_HAND_EXPAND_OFFSET
		var opp_y_offset: float = _board.hand.raise_offset(false)
		opponent_hand.global_position = Vector2(center_x, opp_base_y + opp_y_offset)
		var width := rect.size.x * hand_width_pct
		if on_mobile:
			width = minf(width, MOBILE_MAX_HAND_WIDTH)
		opponent_hand.max_width = width
		opponent_hand.arrange_cards(false)

	if on_mobile:
		_place_mobile_top_left(opponent_hand)


## Where a mobile hand button stack starts: at `beside_hand` (its hand's left
## edge), or in the safe area's corner on a narrow screen, which leaves the
## boards the most room (hunterdurbin/godzilla-sim-issue-tracker#389).
func _mobile_stack_left(beside_hand: float) -> float:
	var min_left: float = _board.mobile.left_edge()
	return min_left if _board.mobile.is_narrow() else maxf(min_left, beside_hand)


## The mobile layout's top-left corner: the opponent hand button stack at the
## top, left of the max-width hand edge (once that hand has cards), and under
## it the bot-cards toggle (at a bot table) and Save Game (where it is built),
## with the end screen's rematch deck pick under Save Game. The column is
## placed below the stack's row whether or not the stack has been
## (hunterdurbin/godzilla-sim-issue-tracker#316). On a narrow screen the deck
## pick is no wider than the column, which the boards keep clear of.
func _place_mobile_top_left(opponent_hand: Node2D) -> void:
	const STACK_W := MobileLayout.HAND_STACK_W
	const STACK_H := 60.0
	const BUTTON_H := 36.0
	const GAP := 4.0
	const PICK_W := 240.0
	var opp_stack := _board.get_node("OpponentHandButtonStack") as HBoxContainer
	var narrow: bool = _board.mobile.is_narrow()
	# Use generous minimum top padding to avoid iOS screen-edge gesture zone
	# and to sit below the phase label
	var top_pad := maxf(40.0, _board.mobile.safe_area.top + 24.0)
	var dealt: bool = opponent_hand != null and not opponent_hand.managed_cards.is_empty()
	if dealt or narrow:
		var cards_left: float = opponent_hand.global_position.x - opponent_hand.max_width / 2.0 if dealt else 0.0
		opp_stack.anchor_left = 0.0
		opp_stack.anchor_right = 0.0
		opp_stack.anchor_top = 0.0
		opp_stack.anchor_bottom = 0.0
		opp_stack.offset_left = _mobile_stack_left(cards_left - STACK_W)
		opp_stack.offset_right = opp_stack.offset_left + STACK_W
		opp_stack.offset_top = top_pad
		opp_stack.offset_bottom = top_pad + STACK_H

	var left := _mobile_stack_left(opp_stack.offset_left)
	var top := top_pad + STACK_H + GAP
	# HandController.bot_cards_button
	var bot_btn: Button = _board.hand.bot_cards_button
	if bot_btn:
		# Save Game's size: the Japanese text is wider than the column at the
		# default one.
		if narrow:
			if not bot_btn.has_theme_font_size_override("font_size"):
				bot_btn.add_theme_font_size_override("font_size", 14)
		else:
			bot_btn.remove_theme_font_size_override("font_size")
		bot_btn.anchor_left = 0.0
		bot_btn.anchor_right = 0.0
		bot_btn.anchor_top = 0.0
		bot_btn.anchor_bottom = 0.0
		bot_btn.offset_left = left
		bot_btn.offset_right = left + STACK_W
		bot_btn.offset_top = top
		bot_btn.offset_bottom = top + BUTTON_H
		top += BUTTON_H + GAP
	var pick_place := Vector2(left, top)
	var save: Button = _board.system_menu.save_game_button
	if save:
		save.position = pick_place
		pick_place.y += save.size.y + GAP
	elif not narrow:
		pick_place = EndGameController.REMATCH_PICK_PLACE
	var pick: Control = _board.end_game.rematch_deck_select
	if pick:
		pick.custom_minimum_size.x = STACK_W if narrow else PICK_W
		pick.size.x = 0.0 # down to its minimum
		pick.position = pick_place


## Shrinks `btn`'s font until its text fits (mobile only; a no-op on desktop).
func fit_button_text(btn: Button, base_size: int = 18, min_size: int = 10) -> void:
	if not _board.mobile.is_mobile_layout:
		return
	btn.clip_text = true
	var font := btn.get_theme_font("font")
	# Account for Godot's internal button padding (~16px) plus corner radius inset
	var available_w := btn.size.x - 32.0
	var font_size := base_size
	while font_size > min_size:
		var text_w := font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if text_w <= available_w:
			break
		font_size -= 1
	btn.add_theme_font_size_override("font_size", font_size)


## Writes `text` on Confirm. On desktop Confirm keeps its scene width whatever
## it says, so Cancel beside it stays clear of the turn tracker
## (hunterdurbin/godzilla-sim-issue-tracker#425): a longer text is drawn
## smaller or on two lines (ButtonLabelFit), the button growing upwards.
func set_confirm_text(text: String) -> void:
	confirm_text = text
	if _board.mobile.is_mobile_layout:
		_board.btn_confirm.text = text
	else:
		_fit_desktop_confirm()


## A phase step was answered: Confirm's text, still shown, and the ones after
## it are 18 px where they fit.
func reset_confirm_font() -> void:
	if _board.mobile.is_mobile_layout:
		_board.btn_confirm.add_theme_font_size_override("font_size", 18)
		return
	_confirm_font_size = 18
	_fit_desktop_confirm()


## Desktop, once, from the board's _ready: from here on the action buttons'
## labels stay clear of their controller glyphs, at every device switch
## (hunterdurbin/godzilla-sim-issue-tracker#444). The buttons keep the place
## they have without a controller; the mobile pills are wide enough as they are.
func keep_labels_beside_glyphs() -> void:
	for btn: Button in [_board.btn_cancel, _board.btn_end_main]:
		btn.custom_minimum_size.x = btn.get_combined_minimum_size().x
		btn.clip_text = true # that width holds whatever the label needs
	GamepadHelper.gamepad_detected.connect(_fit_labels_beside_glyphs)
	GamepadHelper.pointer_detected.connect(_fit_labels_beside_glyphs)
	_fit_labels_beside_glyphs()


func _fit_labels_beside_glyphs() -> void:
	for btn: Button in [_board.btn_cancel, _board.btn_end_main]:
		btn.remove_theme_font_size_override("font_size")
		_leave_glyph_room(btn)
		var base_size := btn.get_theme_font_size("font_size")
		var width := btn.custom_minimum_size.x - btn.get_theme_stylebox("normal").get_minimum_size().x
		var size := ButtonLabelFit.one_line_size(btn.atr(btn.text), width, btn.get_theme_font("font"), base_size)
		if size != base_size:
			btn.add_theme_font_size_override("font_size", maxi(size, ButtonLabelFit.MIN_SIZE))
	if not confirm_text.is_empty(): # else it still has the scene's, disabled
		_fit_desktop_confirm()


## `btn`'s label is centred in what its glyph leaves of it: a left margin as
## wide as the glyph's room, none of ours without a glyph.
func _leave_glyph_room(btn: Button) -> void:
	var room := ControllerGlyph.label_room(btn)
	for style in LABEL_STYLES:
		btn.remove_theme_stylebox_override(style)
		var box := btn.get_theme_stylebox(style)
		if room > box.get_margin(SIDE_LEFT):
			box = box.duplicate()
			box.content_margin_left = room
			btn.add_theme_stylebox_override(style, box)


func _fit_desktop_confirm() -> void:
	var btn: Button = _board.btn_confirm
	_leave_glyph_room(btn)
	if _confirm_font_size == 0:
		_confirm_font_size = btn.get_theme_font_size("font_size")
	var font := btn.get_theme_font("font")
	var margins := btn.get_theme_stylebox("normal").get_minimum_size()
	var fitted := ButtonLabelFit.fit(confirm_text, btn.custom_minimum_size.x - margins.x, font, _confirm_font_size)
	btn.clip_text = true # its place holds whatever the text needs
	btn.text = fitted["text"]
	btn.add_theme_font_size_override("font_size", fitted["size"])
	# Cancel keeps the row's one-line height at the bottom of a taller row.
	_board.btn_cancel.custom_minimum_size.y = maxf(btn.custom_minimum_size.y,
			font.get_height(_confirm_font_size) + margins.y)


## The desktop layout's hand buttons, stacked between the hand and the
## action panel. Once, from the board's _ready (mobile has its own).
func apply_desktop_hand_button_stacks() -> void:
	# Stack buttons vertically on desktop between the hand and action panel.
	# Hide the HBoxContainers and reparent buttons to GameBoard for free positioning.
	_board.get_node("HandButtonStack").visible = false
	_board.get_node("OpponentHandButtonStack").visible = false

	var btn_w := 55.0
	var btn_h := 32.0
	var gap := 2.0
	var right_margin := 300.0 # Action panel left edge is at -270

	# Reparent to GameBoard so HBoxContainer can't override layout
	_board.hand_toggle_button.reparent(_board)
	_board.sort_hand_button.reparent(_board)
	_board.opponent_hand_toggle_button.reparent(_board)
	_board.opponent_sort_hand_button.reparent(_board)

	# Reset minimum sizes from .tscn so offset-based sizing works
	for btn: Button in [_board.hand_toggle_button, _board.sort_hand_button,
			_board.opponent_hand_toggle_button, _board.opponent_sort_hand_button]:
		btn.custom_minimum_size = Vector2.ZERO

	# Local player — bottom-right, stacked vertically
	for btn: Button in [_board.hand_toggle_button, _board.sort_hand_button]:
		btn.anchor_left = 1.0
		btn.anchor_right = 1.0
		btn.anchor_top = 1.0
		btn.anchor_bottom = 1.0
	_board.hand_toggle_button.offset_left = - (right_margin + btn_w)
	_board.hand_toggle_button.offset_right = - right_margin
	_board.hand_toggle_button.offset_bottom = - (btn_h + gap + 10.0)
	_board.hand_toggle_button.offset_top = _board.hand_toggle_button.offset_bottom - btn_h
	_board.sort_hand_button.offset_left = - (right_margin + btn_w)
	_board.sort_hand_button.offset_right = - right_margin
	_board.sort_hand_button.offset_bottom = -10.0
	_board.sort_hand_button.offset_top = _board.sort_hand_button.offset_bottom - btn_h

	# Opponent — top-right, stacked vertically (hidden in multiplayer)
	for btn: Button in [_board.opponent_hand_toggle_button, _board.opponent_sort_hand_button]:
		btn.visible = not _table.has_remote_seats()
		btn.anchor_left = 1.0
		btn.anchor_right = 1.0
		btn.anchor_top = 0.0
		btn.anchor_bottom = 0.0
	_board.opponent_hand_toggle_button.offset_left = - (right_margin + btn_w)
	_board.opponent_hand_toggle_button.offset_right = - right_margin
	_board.opponent_hand_toggle_button.offset_top = 10.0
	_board.opponent_hand_toggle_button.offset_bottom = 10.0 + btn_h
	_board.opponent_sort_hand_button.offset_left = - (right_margin + btn_w)
	_board.opponent_sort_hand_button.offset_right = - right_margin
	_board.opponent_sort_hand_button.offset_top = 10.0 + btn_h + gap
	_board.opponent_sort_hand_button.offset_bottom = 10.0 + btn_h * 2 + gap

	# The bot-cards toggle (HandController.bot_cards_button) below the sort button
	var bot_btn: Button = _board.hand.bot_cards_button
	if bot_btn:
		bot_btn.anchor_left = 1.0
		bot_btn.anchor_right = 1.0
		bot_btn.anchor_top = 0.0
		bot_btn.anchor_bottom = 0.0
		var bot_top := 10.0 + btn_h * 2 + gap * 2
		bot_btn.offset_left = - (right_margin + btn_w)
		bot_btn.offset_right = - right_margin
		bot_btn.offset_top = bot_top
		bot_btn.offset_bottom = bot_top + btn_h
		bot_btn.custom_minimum_size = Vector2.ZERO


## Turns each seat's hand face up or down for this screen; run whenever who
## sees which hand may have changed.
func update_hand_visibility() -> void:
	for seat in range(_board.player_boards.size()):
		_board.board_for(seat).set_hand_face_down(_hand_face_down(seat))


## Whether `seat`'s hand shows face down at this screen (`hand_face_down`).
func _hand_face_down(seat: int) -> bool:
	return hand_face_down(_table, seat, _board.hand.bot_cards_shown(),
			_session.is_automated_seat(seat))


## Whether `seat`'s hand shows face down at a screen seated as `table`:
## multiplayer, every hand but this screen's; Solo v Bot, each bot's unless
## `bot_cards_shown` (HandController.bot_cards_button) and never the human's,
## at any seat (a replay's Play From Here seats you where you watched,
## hunterdurbin/godzilla-sim-issue-tracker#346); a lesson, the scripted
## seat's (`automated`); hotseat Solo, none. Pure (tests/unit/board/test_hand_face_down.gd).
static func hand_face_down(table: TableView, seat: int, bot_cards_shown: bool, automated: bool) -> bool:
	if table.has_remote_seats():
		return not table.shows_hand(seat)
	if table.has_kind(TableView.SeatKind.BOT):
		return table.kind(seat) == TableView.SeatKind.BOT and not bot_cards_shown
	if table.is_lesson():
		return automated
	return false
