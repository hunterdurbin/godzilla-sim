# GdUnit4 suite: the monster's zone has no look of its own. The marker says
# where the monster is (pad nav), but the slot takes the same colours and the
# same label as any other: the monster card travels after the marker moves,
# and a filled or captioned empty slot distracted from it.
extends GdUnitTestSuite

const SlotScene := preload("res://scenes/slots/Slot.tscn")


func _slot() -> Slot:
	var slot: Slot = auto_free(SlotScene.instantiate())
	add_child(slot)
	return slot


func _fill(slot: Slot) -> Color:
	var panel: Panel = slot.get_node("Background")
	return (panel.get_theme_stylebox("panel") as StyleBoxFlat).bg_color


## The fill in each state a slot can be in, empty and occupied.
func _fills(marked: bool) -> Array[Color]:
	var out: Array[Color] = []
	for occupied: bool in [false, true]:
		var slot := _slot()
		slot.is_occupied = occupied
		slot.set_monster_marker(marked)
		out.append(_fill(slot))
		slot.set_highlighted(true)
		out.append(_fill(slot))
		slot.set_selected(true)
		out.append(_fill(slot))
	return out


func test_marked_slot_at_rest_is_not_filled() -> void:
	var slot := _slot()
	slot.set_monster_marker(true)
	assert_that(_fill(slot)).is_equal(slot.slot_color)


func test_marker_does_not_change_the_fill_in_any_state() -> void:
	assert_array(_fills(true)).is_equal(_fills(false))


func test_empty_marked_slot_shows_its_zone_number() -> void:
	var slot := _slot()
	slot.zone_number = 3
	slot.set_monster_marker(true)
	var label: Label = slot.get_node("Label")
	assert_bool(label.visible).is_true()
	assert_str(label.text).is_equal("Z3")
