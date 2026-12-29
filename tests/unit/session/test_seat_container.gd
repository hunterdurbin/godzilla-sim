extends GdUnitTestSuite

## SeatContainer.player_board_scene, the board a seat builds for itself:
## the standard one by default, another when set, none when cleared, and a
## cleared slot stays cleared through a scene save
## (hunterdurbin/godzilla-sim-issue-tracker#380). A board placed by hand is
## found, by the seat and by BoardModule.get_card_scene, and gets the seat's
## values as a built one does (hunterdurbin/godzilla-sim-issue-tracker#388).

const OTHER_SCENE := "res://scenes/slots/Slot.tscn"
const BOARD_SCENE := "res://scenes/board/PlayerBoard.tscn"

var _saved_local_id: int = -1


func before_test() -> void:
	_saved_local_id = NetworkManager.local_player_id


func after_test() -> void:
	NetworkManager.local_player_id = _saved_local_id


## Enters the tree and waits out the deferred instantiation.
func _enter(seat: SeatContainer) -> SeatContainer:
	add_child(seat)
	await await_idle_frame()
	return seat


func _seat() -> SeatContainer:
	return auto_free(SeatContainer.new())


func test_a_seat_builds_the_standard_board_by_default() -> void:
	var seat: SeatContainer = await _enter(_seat())
	assert_int(seat.get_child_count()).is_equal(1)
	assert_str(seat.player_board.scene_file_path).is_equal("res://scenes/board/PlayerBoard.tscn")
	assert_bool(seat.player_board.has_method("text_scale")).is_true()


func test_a_set_scene_wins() -> void:
	var seat := _seat()
	seat.player_board_scene = OTHER_SCENE
	await _enter(seat)
	assert_int(seat.get_child_count()).is_equal(1)
	assert_str(seat.player_board.scene_file_path).is_equal(OTHER_SCENE)


func test_a_cleared_slot_leaves_the_seat_empty() -> void:
	var seat := _seat()
	seat.player_board_scene = ""
	await _enter(seat)
	assert_int(seat.get_child_count()).is_equal(0)
	assert_object(seat.player_board).is_null()


func test_a_cleared_slot_stays_cleared_through_a_scene_save() -> void:
	var seat := _seat()
	seat.player_board_scene = ""
	var packed := PackedScene.new()
	assert_int(packed.pack(seat)).is_equal(OK)
	var reloaded: SeatContainer = auto_free(packed.instantiate())
	assert_str(reloaded.player_board_scene).is_empty()


## A board as a designer drops one: in the scene before it enters the tree.
func _board_by_hand() -> Control:
	return (load(BOARD_SCENE) as PackedScene).instantiate()


func test_a_seat_with_a_board_placed_by_hand_builds_no_second() -> void:
	var seat := _seat()
	var box := Control.new() # any depth under the seat
	var placed := _board_by_hand()
	box.add_child(placed)
	seat.add_child(box)
	await _enter(seat)
	assert_int(seat.get_child_count()).is_equal(1)
	assert_object(seat.player_board).is_same(placed)


func test_the_card_scene_is_the_boards_under_the_game_board() -> void:
	var root: Control = auto_free(Control.new())
	root.name = "GameBoard"
	var placed := _board_by_hand()
	root.add_child(placed)
	var module := Node.new()
	root.add_child(module)
	add_child(root)
	var other := PackedScene.new()
	placed.card_scene = other # set once the board has drawn its own cards
	assert_object(BoardModule.get_card_scene(module)).is_same(other)


## A seat of `role` with a board placed by hand, entered on a client's peer.
func _enter_with_board_by_hand(role: SeatContainer.Role) -> SeatContainer:
	NetworkManager.local_player_id = 1
	var seat := _seat()
	seat.role = role
	seat.add_child(_board_by_hand())
	return await _enter(seat)


func test_a_board_placed_by_hand_gets_the_seats_player_before_it_lays_out() -> void:
	var seat := await _enter_with_board_by_hand(SeatContainer.Role.LOCAL)
	var board: Control = seat.player_board
	assert_int(board.player_id).is_equal(1)
	assert_int(board.viewer_seat).is_equal(1)
	assert_bool(board.is_mirrored).is_false()
	# The slots take the board's player as it lays itself out.
	assert_int(board.zone_slots[0].player_id).is_equal(1)


func test_a_board_placed_by_hand_on_the_opponents_side_is_mirrored() -> void:
	var seat := await _enter_with_board_by_hand(SeatContainer.Role.OPPONENT)
	var board: Control = seat.player_board
	assert_int(board.player_id).is_equal(0)
	assert_int(board.viewer_seat).is_equal(1)
	assert_bool(board.is_mirrored).is_true()
	assert_bool(board.get_node("BoardBg").flip_h).is_true()


func test_a_role_change_reaches_a_board_placed_by_hand() -> void:
	var seat := await _enter_with_board_by_hand(SeatContainer.Role.LOCAL)
	seat.swap()
	assert_int(seat.player_board.viewer_seat).is_equal(0)
	seat.swap()
	assert_int(seat.player_board.viewer_seat).is_equal(1)


func test_an_explicit_seat_keeps_the_mirroring_of_a_board_placed_by_hand() -> void:
	var top := _seat()
	top.role = SeatContainer.Role.PLAYER_1
	var mirrored := _board_by_hand()
	mirrored.is_mirrored = true
	top.add_child(mirrored)
	await _enter(top)
	assert_bool(mirrored.is_mirrored).is_true()
	assert_int(mirrored.player_id).is_equal(1)
	assert_int(mirrored.viewer_seat).is_equal(0) # the bottom side's player

	var bottom := _seat()
	bottom.role = SeatContainer.Role.PLAYER_0
	var plain := _board_by_hand()
	bottom.add_child(plain)
	await _enter(bottom)
	assert_bool(plain.is_mirrored).is_false()
	assert_int(plain.player_id).is_equal(0)
	assert_int(plain.viewer_seat).is_equal(0)
