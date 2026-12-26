extends GdUnitTestSuite

## The All Together board's opponent row (hunterdurbin/godzilla-sim-issue-tracker#231,
## hunterdurbin/godzilla-sim-issue-tracker#211 row 27): seat order, the turn player's board growing in place, the
## others shrinking, and equal boards on your own turn, at 3 and 4 seats.

const ROW := Vector2(1280.0, 300.0)
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")


func _usable_width() -> float:
	return ROW.x - AllTogetherLayout.GAP - AllTogetherLayout.RIGHT_INSET


func test_opponent_order_runs_next_player_to_previous_player() -> void:
	assert_array(AllTogetherLayout.opponent_order(0, 4)).is_equal([1, 2, 3])
	assert_array(AllTogetherLayout.opponent_order(0, 3)).is_equal([1, 2])
	assert_array(AllTogetherLayout.opponent_order(2, 4)).is_equal([3, 0, 1])


func test_your_turn_opponents_share_the_row_equally_at_four_seats() -> void:
	var rects := AllTogetherLayout.row_rects([1, 2, 3] as Array[int], 0, ROW)
	assert_int(rects.size()).is_equal(3)
	var w := (_usable_width() - 2 * AllTogetherLayout.GAP) / 3.0
	for seat in [1, 2, 3]:
		assert_float(rects[seat].size.x).is_equal_approx(w, 0.01)
		assert_float(rects[seat].position.y).is_equal(0.0)
		# Width-limited: no taller than the board draws at that width.
		assert_float(rects[seat].size.y).is_equal_approx(
				minf(ROW.y, w / PlayerBoardScript.VISIBLE_ASPECT), 0.01)
	# Seat order left to right, no overlap, clear of the system buttons.
	assert_bool(rects[1].end.x <= rects[2].position.x).is_true()
	assert_bool(rects[2].end.x <= rects[3].position.x).is_true()
	assert_bool(rects[3].end.x <= ROW.x - AllTogetherLayout.RIGHT_INSET + 0.01).is_true()


func test_opponents_turn_grows_that_board_to_half_the_row_at_four_seats() -> void:
	var rects := AllTogetherLayout.row_rects([1, 2, 3] as Array[int], 2, ROW)
	assert_float(rects[2].size.x).is_equal_approx(_usable_width() * 0.5, 0.01)
	for seat in [1, 3]:
		assert_float(rects[seat].size.x).is_less(rects[2].size.x)
		assert_float(rects[seat].size.y).is_less_equal(ROW.y * AllTogetherLayout.SHRUNK_HEIGHT + 0.01)
		assert_float(rects[seat].size.y).is_less(rects[2].size.y)
	assert_bool(rects[1].end.x <= rects[2].position.x).is_true()
	assert_bool(rects[2].end.x <= rects[3].position.x).is_true()


func test_opponents_turn_grows_that_board_to_sixty_percent_at_three_seats() -> void:
	var rects := AllTogetherLayout.row_rects([1, 2] as Array[int], 1, ROW)
	assert_float(rects[1].size.x).is_equal_approx(_usable_width() * 0.6, 0.01)
	assert_float(rects[1].size.y).is_equal_approx(
			minf(ROW.y, rects[1].size.x / PlayerBoardScript.VISIBLE_ASPECT), 0.01)
	assert_float(rects[2].size.x).is_equal_approx(_usable_width() * 0.4 - AllTogetherLayout.GAP, 0.01)
	assert_float(rects[2].size.y).is_less(rects[1].size.y)


func test_the_row_fills_its_width_on_every_turn() -> void:
	for turn in [0, 1, 2, 3]:
		var rects := AllTogetherLayout.row_rects([1, 2, 3] as Array[int], turn, ROW)
		assert_float(rects[3].end.x).is_equal_approx(ROW.x - AllTogetherLayout.RIGHT_INSET, 0.01)
		assert_float(rects[1].position.x).is_equal_approx(AllTogetherLayout.GAP, 0.01)


# --- build() for any local seat, on a fake board ------------------------------

## The GameBoard seat API AllTogetherLayout uses, on a bare Control.
const FAKE_BOARD_SOURCE := """extends Control
var player_boards: Array[Control] = []
var player_hands: Array[CardManager] = []
var _hand_spaces: Dictionary[int, Control] = {}
var effect_stack := FakeEffectStack.new()
class FakeEffectStack:
	var panel_top: float = -1.0
var system_menu := FakeSystemMenu.new()
class FakeSystemMenu:
	var save_game_button: Button = null
var turn_tracker := FakeTurnTracker.new()
class FakeTurnTracker:
	var standings: Control = null
var end_game := FakeEndGame.new()
class FakeEndGame:
	var rematch_deck_select: Control = null
var all_together_layout: Node = null
var look := FakeLook.new()
class FakeLook:
	func hide_card_preview() -> void:
		pass
var hand := FakeHand.new()
class FakeHand:
	var bot_cards_button: Button = null
	func raise_offset(_local: bool) -> float:
		return 0.0
func board_for(seat: int) -> Control:
	return player_boards[seat] if seat >= 0 and seat < player_boards.size() else null
func hand_for(seat: int) -> CardManager:
	return player_hands[seat] if seat >= 0 and seat < player_hands.size() else null
func hand_space_for(seat: int) -> Control:
	return _hand_spaces.get(seat, null)
func hand_space_nodes() -> Array[Control]:
	return [get_node("VBoxContainer/BoardArea/BoardColumn/Player1HandSpace"),
			get_node("VBoxContainer/BoardArea/BoardColumn/Player2HandSpace")] as Array[Control]
func assign_hand_spaces(spaces: Dictionary[int, Control]) -> void:
	_hand_spaces = spaces
func add_seat(pboard: Control, seat_hand: CardManager) -> void:
	player_hands[-1].add_sibling(seat_hand)
	player_boards.append(pboard)
	player_hands.append(seat_hand)
	pboard.hand_manager = seat_hand
"""

var _fake: Control
var _layout: AllTogetherLayout
var _column: Control


## A fake board shaped like GameBoard.tscn's board column (Player2HandSpace,
## Player2Board, Divider, Player1Board, Player1HandSpace), arranged for
## `local_seat` as BoardLayoutController.arrange_for_local_player does
## (seat 1 swaps the column and the mirrors), then built for `seats` (not
## built when `table` is false: Head-to-head, where GameBoard never calls
## `build`).
func _build_fake(seats: int, local_seat: int, table := true) -> void:
	var script := GDScript.new()
	script.source_code = FAKE_BOARD_SOURCE
	script.reload()
	_fake = auto_free(Control.new())
	_fake.set_script(script)
	_fake.name = "GameBoard"
	_fake.size = Vector2(1280, 720)
	var vbox := VBoxContainer.new()
	vbox.name = "VBoxContainer"
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fake.add_child(vbox)
	var top := Control.new()
	top.name = "TopSpacer"
	vbox.add_child(top)
	var area := HBoxContainer.new()
	area.name = "BoardArea"
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(area)
	_column = VBoxContainer.new()
	_column.name = "BoardColumn"
	_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area.add_child(_column)
	var spaces: Array[Control] = []
	for node_name in ["Player2HandSpace", "Player2Board", "Divider", "Player1Board", "Player1HandSpace"]:
		var node: Control
		if node_name.ends_with("Board"):
			node = load("res://scenes/board/PlayerBoard.tscn").instantiate()
			node.player_id = 1 if node_name == "Player2Board" else 0
			node.is_mirrored = node_name == "Player2Board"
			node.size_flags_vertical = Control.SIZE_EXPAND_FILL
		else:
			node = Control.new()
		node.name = node_name
		_column.add_child(node)
		if node_name.ends_with("HandSpace"):
			spaces.append(node)
	for seat in range(2):
		var hand := CardManager.new()
		hand.name = "Player%dHand" % (seat + 1)
		hand.layout_mode = CardManager.LayoutMode.HORIZONTAL
		hand.card_spacing = 120.0
		_fake.add_child(hand)
		_fake.player_hands.append(hand)
	var p1: Control = _column.get_node("Player1Board")
	var p2: Control = _column.get_node("Player2Board")
	_fake.player_boards.assign([p1, p2])
	p1.hand_manager = _fake.player_hands[0]
	p2.hand_manager = _fake.player_hands[1]
	_fake._hand_spaces = {0: _column.get_node("Player1HandSpace"), 1: _column.get_node("Player2HandSpace")} as Dictionary[int, Control]
	# Whose turn it is: a session with no engine and no broadcast yet (seat 0).
	var session := GameSession.new()
	session.name = "GameSession"
	var sync := Node.new()
	sync.name = "MultiplayerSync"
	session.add_child(sync)
	_fake.add_child(session)
	_layout = AllTogetherLayout.new()
	_layout.name = "AllTogetherLayout"
	_fake.add_child(_layout)
	_fake.all_together_layout = _layout
	add_child(_fake)
	if local_seat == 1:
		# BoardLayoutController.arrange_for_local_player
		_column.move_child(_fake.hand_space_for(0), 0)
		_column.move_child(p1, 1)
		_column.move_child(_column.get_node("Divider"), 2)
		_column.move_child(p2, 3)
		_column.move_child(_fake.hand_space_for(1), 4)
		p1.toggle_mirrored()
		p2.toggle_mirrored()
	if table:
		_layout.build(seats, local_seat)


func _check_built(seats: int, local_seat: int) -> void:
	var row: Control = _fake.get_node("VBoxContainer/OpponentRow")
	assert_int(_fake.player_boards.size()).is_equal(seats)
	assert_int(_fake.player_hands.size()).is_equal(seats)
	for seat in range(seats):
		assert_int(_fake.board_for(seat).player_id).is_equal(seat)
		assert_object(_fake.board_for(seat).hand_manager).is_same(_fake.hand_for(seat))
		# Every hand laid out as the scene's.
		assert_int(_fake.hand_for(seat).layout_mode).is_equal(CardManager.LayoutMode.HORIZONTAL)
		assert_float(_fake.hand_for(seat).card_spacing).is_equal(120.0)
	# Your board: the bottom of the column, unmirrored, your hand space under it.
	var own: Control = _fake.board_for(local_seat)
	var own_space: Control = _fake.hand_space_for(local_seat)
	assert_object(own.get_parent()).is_same(_column)
	assert_bool(own.is_mirrored).is_false()
	assert_object(own_space).is_not_null()
	assert_bool(own_space.visible).is_true()
	assert_int(own_space.get_index()).is_equal(_column.get_child_count() - 1)
	assert_int(own.get_index()).is_equal(_column.get_child_count() - 2)
	# Everyone else: in the row, in seat order, mirrored, no hand space.
	var order := AllTogetherLayout.opponent_order(local_seat, seats)
	for i in range(order.size()):
		var pboard: Control = _fake.board_for(order[i])
		assert_object(pboard.get_parent()).is_same(row)
		assert_int(pboard.get_index()).is_equal(i)
		assert_bool(pboard.is_mirrored).is_true()
		assert_object(_fake.hand_space_for(order[i])).is_null()
	for space: Control in _fake.hand_space_nodes():
		if space != own_space:
			assert_bool(space.visible).is_false()


func test_build_for_local_seat_0() -> void:
	_build_fake(4, 0)
	_check_built(4, 0)


func test_build_for_local_seat_1() -> void:
	_build_fake(4, 1)
	_check_built(4, 1)


func test_build_for_local_seat_2() -> void:
	_build_fake(4, 2)
	_check_built(4, 2)


func test_build_at_three_seats_for_local_seat_2() -> void:
	_build_fake(3, 2)
	_check_built(3, 2)


## The effect stack panel's top edge (GameBoard.effect_stack.panel_top) goes
## below the opponents' row once the chrome is arranged (a frame after
## `build`).
func test_effect_stack_panel_goes_below_the_row_at_a_table() -> void:
	_build_fake(4, 0)
	await get_tree().process_frame
	var row: Control = _fake.get_node("VBoxContainer/OpponentRow")
	var below_row := row.position.y + row.custom_minimum_size.y
	assert_float(below_row).is_greater(0.0)
	assert_float(_fake.effect_stack.panel_top).is_equal_approx(below_row, 0.01)


## The turn tracker's standings (TurnTrackerModule.standings) sit under
## the log, as wide (hunterdurbin/godzilla-sim-issue-tracker#233).
func test_standings_sit_under_the_log() -> void:
	_build_fake(4, 0)
	var log_panel := PanelContainer.new()
	log_panel.name = "LogPanel"
	log_panel.anchor_right = 0.2
	log_panel.anchor_bottom = 0.75
	log_panel.offset_left = 10.0
	log_panel.offset_right = 50.0
	_fake.add_child(log_panel)
	var standings := Control.new()
	standings.custom_minimum_size = Vector2(200, 90)
	_fake.add_child(standings)
	_fake.turn_tracker.standings = standings
	await get_tree().process_frame
	assert_float(standings.position.x).is_equal_approx(10.0, 0.01)
	assert_float(standings.position.y).is_equal_approx(720.0 * 0.75 + AllTogetherLayout.GAP, 0.01)
	assert_float(standings.size.x).is_equal_approx(1280.0 * 0.2 + 40.0, 0.01)
	assert_float(standings.size.y).is_equal_approx(90.0, 0.01)


## A LogPanel as GameBoard.tscn has it (left fifth, a quarter down to three
## quarters) and a standings panel, on the fake board.
func _add_log_and_standings() -> Array[Control]:
	var log_panel := PanelContainer.new()
	log_panel.name = "LogPanel"
	log_panel.anchor_top = 0.25
	log_panel.anchor_right = 0.2
	log_panel.anchor_bottom = 0.75
	log_panel.offset_left = 10.0
	log_panel.offset_right = 50.0
	_fake.add_child(log_panel)
	var standings := Control.new()
	standings.custom_minimum_size = Vector2(200, 90)
	_fake.add_child(standings)
	_fake.turn_tracker.standings = standings
	return [log_panel, standings] as Array[Control]


## Save Game (as SystemMenuController makes it) and the rematch deck pick
## (EndGameController's, hidden, at its Head-to-head place) on the fake
## board.
func _add_save_and_pick() -> Array[Control]:
	var save := Button.new()
	save.custom_minimum_size = Vector2(120, 36)
	save.size = Vector2(120, 36)
	save.position = Vector2(10, 90)
	_fake.add_child(save)
	_fake.system_menu.save_game_button = save
	var pick := VBoxContainer.new()
	pick.custom_minimum_size = Vector2(240, 60)
	pick.position = Vector2(10, 130)
	pick.visible = false
	_fake.add_child(pick)
	_fake.end_game.rematch_deck_select = pick
	return [save, pick] as Array[Control]


## The end screen's rematch deck pick goes under Save Game (below the row),
## not at its Head-to-head place over the first opponent's board, and the
## log starts under it only while it shows
## (hunterdurbin/godzilla-sim-issue-tracker#327).
func test_rematch_deck_pick_sits_under_save_game_and_the_log_makes_way() -> void:
	_build_fake(4, 0)
	var nodes := _add_save_and_pick()
	var save: Control = nodes[0]
	var pick: Control = nodes[1]
	var log_panel: Control = _add_log_and_standings()[0]
	await get_tree().process_frame
	var row: Control = _fake.get_node("VBoxContainer/OpponentRow")
	var below_row := row.position.y + row.custom_minimum_size.y
	var under_save := below_row + 36.0
	assert_float(save.position.y).is_equal_approx(below_row, 0.01)
	assert_float(pick.position.y).is_equal_approx(under_save + AllTogetherLayout.PICK_GAP, 0.01)
	assert_float(pick.position.x).is_equal_approx(10.0, 0.01)
	# Hidden: the log starts right under Save Game.
	assert_float(log_panel.offset_top).is_equal_approx(under_save + AllTogetherLayout.GAP, 0.01)
	# The end screen shows it: clear of every opponent's board, the log under it.
	pick.visible = true
	for seat in [1, 2, 3]:
		assert_bool(pick.get_global_rect().intersects(_fake.board_for(seat).get_global_rect())).is_false()
	assert_float(log_panel.offset_top).is_equal_approx(
			pick.position.y + 60.0 + AllTogetherLayout.GAP, 0.01)
	# The next match hides it: the log takes the space back.
	pick.visible = false
	assert_float(log_panel.offset_top).is_equal_approx(under_save + AllTogetherLayout.GAP, 0.01)


## The prompt's mini previews go above the standings, the log ending above
## them while they are up and the standings staying put
## (hunterdurbin/godzilla-sim-issue-tracker#332).
func test_preview_room_sits_above_the_standings_and_the_log_makes_way() -> void:
	_build_fake(4, 0)
	var nodes := _add_log_and_standings()
	var log_panel: Control = nodes[0]
	var standings: Control = nodes[1]
	await get_tree().process_frame
	var standings_top := standings.position.y
	var log_bottom := log_panel.get_global_rect().end.y
	assert_bool(_layout.has_preview_room()).is_true()
	_layout.set_preview_room(101.0)
	var bottom := _layout.preview_bottom()
	assert_float(bottom).is_equal_approx(standings_top - AllTogetherLayout.GAP, 0.01)
	assert_float(standings.position.y).is_equal_approx(standings_top, 0.01)
	# The log ends a GAP above the previews' top.
	assert_float(log_panel.get_global_rect().end.y).is_equal_approx(
			bottom - 101.0 - AllTogetherLayout.GAP, 0.01)
	# No previews up: the log reaches the standings again.
	_layout.set_preview_room(0.0)
	assert_float(log_panel.get_global_rect().end.y).is_equal_approx(log_bottom, 0.01)
	assert_float(standings.position.y).is_equal_approx(standings_top, 0.01)


## Releasing room never reserved changes nothing (no re-arrange).
func test_preview_room_release_with_nothing_reserved_is_a_no_op() -> void:
	_build_fake(4, 0)
	var log_panel: Control = _add_log_and_standings()[0]
	await get_tree().process_frame
	var log_rect := log_panel.get_global_rect()
	var arranged: Array[int] = [0]
	_layout.chrome_arranged.connect(func() -> void: arranged[0] += 1)
	_layout.set_preview_room(0.0)
	assert_int(arranged[0]).is_equal(0)
	assert_object(log_panel.get_global_rect()).is_equal(log_rect)


## The rematch pick showing with previews still up: the log keeps its
## minimum height under the pick instead of folding past its own top (it
## may then reach under the previews; the end screen clears them, so this
## is only the floor).
func test_pick_and_previews_together_keep_the_log_its_minimum_height() -> void:
	_build_fake(4, 0)
	var pick: Control = _add_save_and_pick()[1]
	var nodes := _add_log_and_standings()
	var log_panel: Control = nodes[0]
	var standings: Control = nodes[1]
	log_panel.custom_minimum_size = Vector2(0, 40)
	await get_tree().process_frame
	var standings_top := standings.position.y
	_layout.set_preview_room(300.0)
	pick.visible = true
	var rect := log_panel.get_global_rect()
	assert_float(rect.position.y).is_equal_approx(pick.get_global_rect().end.y + AllTogetherLayout.GAP, 0.01)
	assert_float(rect.size.y).is_greater_equal(40.0 - 0.01)
	assert_float(standings.position.y).is_equal_approx(standings_top, 0.01)


## A rematch drops the room: the log reaches the standings again.
func test_reset_drops_the_preview_room() -> void:
	_build_fake(4, 0)
	var log_panel: Control = _add_log_and_standings()[0]
	await get_tree().process_frame
	var log_bottom := log_panel.get_global_rect().end.y
	_layout.set_preview_room(101.0)
	_layout.reset()
	assert_float(log_panel.get_global_rect().end.y).is_equal_approx(log_bottom, 0.01)


## Head-to-head: no room, the previews keep their place above the prompt
## panel, and asking for room changes nothing.
func test_no_preview_room_at_head_to_head() -> void:
	_build_fake(2, 0, false)
	var log_panel: Control = _add_log_and_standings()[0]
	var offset := log_panel.offset_bottom
	assert_bool(_layout.has_preview_room()).is_false()
	_layout.set_preview_room(101.0)
	assert_float(log_panel.offset_bottom).is_equal(offset)


# --- SelectionController's prompt previews at a table ----------------------

## A SelectionController on the fake board, its prompt panel bottom-left as
## GameBoard.tscn's ActionPrompt, and a preview row 72×101 up (as
## `_show_prompt_previews` makes one), positioned.
func _selection_with_preview() -> SelectionController:
	var sel := SelectionController.new()
	sel.name = "SelectionController"
	_fake.add_child(sel)
	var panel := PanelContainer.new()
	panel.position = Vector2(10, 660)
	panel.size = Vector2(310, 50)
	_fake.add_child(panel)
	sel.action_prompt_panel = panel
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(72, 101)
	row.visible = false
	sel.add_child(row)
	sel._prompt_preview_root = row
	return sel


## At a table the preview sits above the standings, clear of the log; it
## follows the chrome when it re-arranges; once it goes, the log takes its
## room back (hunterdurbin/godzilla-sim-issue-tracker#332).
func test_selection_places_the_preview_above_the_standings() -> void:
	_build_fake(4, 0)
	var pick: Control = _add_save_and_pick()[1]
	var nodes := _add_log_and_standings()
	var log_panel: Control = nodes[0]
	var standings: Control = nodes[1]
	var sel := _selection_with_preview()
	await get_tree().process_frame # the deferred chrome and signal hookup
	var log_bottom := log_panel.get_global_rect().end.y
	await sel._position_prompt_previews()
	var row: Control = sel._prompt_preview_root
	assert_bool(row.visible).is_true()
	var rect := row.get_global_rect()
	assert_float(rect.end.y).is_equal_approx(standings.global_position.y - AllTogetherLayout.GAP, 0.01)
	assert_float(rect.position.x).is_equal_approx(10.0, 0.01)
	assert_bool(rect.intersects(standings.get_global_rect())).is_false()
	assert_float(log_panel.get_global_rect().end.y).is_less_equal(rect.position.y + 0.01)
	# A taller screen re-arranges the chrome (here through the pick): the
	# preview follows the standings.
	_fake.size = Vector2(1280, 800)
	pick.visible = true
	assert_float(row.get_global_rect().end.y).is_equal_approx(
			standings.global_position.y - AllTogetherLayout.GAP, 0.01)
	pick.visible = false
	_fake.size = Vector2(1280, 720)
	pick.visible = true
	pick.visible = false
	# The preview goes: a frame later the log reaches the standings again.
	sel._cleanup_prompt_previews()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_float(log_panel.get_global_rect().end.y).is_equal_approx(log_bottom, 0.01)


## Head-to-head (no `build`): the panel keeps its default top edge.
func test_effect_stack_panel_keeps_its_default_top_at_head_to_head() -> void:
	_build_fake(2, 0, false)
	await get_tree().process_frame
	assert_float(_fake.effect_stack.panel_top).is_equal(-1.0)


func test_row_height_is_the_tallest_board_any_turn_draws() -> void:
	var order: Array[int] = [1, 2, 3]
	var h := AllTogetherLayout.needed_row_height(order, ROW.x, 400.0)
	var grown := AllTogetherLayout.row_rects(order, 2, Vector2(ROW.x, 400.0))[2]
	assert_float(h).is_equal_approx(grown.size.y, 0.01)
	assert_float(AllTogetherLayout.needed_row_height(order, ROW.x, 100.0)).is_equal(100.0)


func test_unsupported_seat_count_shares_the_row_equally() -> void:
	var order: Array[int] = [1, 2, 3, 4]
	var rects := AllTogetherLayout.row_rects(order, 2, ROW)
	assert_float(rects[2].size.x).is_equal_approx(rects[1].size.x, 0.01)
