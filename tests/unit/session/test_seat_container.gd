extends GdUnitTestSuite

## SeatContainer.player_board_scene, the board a seat builds for itself:
## the standard one by default, another when set, none when cleared, and a
## cleared slot stays cleared through a scene save
## (hunterdurbin/godzilla-sim-issue-tracker#380).

const OTHER_SCENE := "res://scenes/slots/Slot.tscn"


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
