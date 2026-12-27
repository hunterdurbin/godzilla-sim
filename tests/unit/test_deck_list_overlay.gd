extends GdUnitTestSuite

## The expanded list of a DeckListView picker hangs off the tree root, over
## every screen: it is open only while its picker is there and enabled
## (hunterdurbin/godzilla-sim-issue-tracker#383).

const DECK_SELECT := preload("res://scenes/deck_builder/DeckSelect.tscn")

var _picker: DeckListView


func before_test() -> void:
	_picker = DECK_SELECT.instantiate()
	add_child(_picker)
	_picker._on_picker_pressed()


func after_test() -> void:
	if is_instance_valid(_picker):
		_picker.free()


func test_locking_closes_the_open_list_and_returns_its_focus_context() -> void:
	var overlay := _picker._active_overlay
	assert_bool(GamepadHelper.is_top_context(overlay)).is_true()

	_picker.set_disabled(true)
	_picker.set_disabled(true)

	assert_object(_picker._active_overlay).is_null()
	await _assert_gone(overlay)


func test_enabling_leaves_the_list_open() -> void:
	var overlay := _picker._active_overlay

	_picker.set_disabled(false)

	assert_object(_picker._active_overlay).is_same(overlay)
	assert_bool(overlay.is_queued_for_deletion()).is_false()


## The row's menu and the folder picker belong to the list.
func test_locking_closes_what_the_list_opened() -> void:
	var overlay := _picker._active_overlay
	var list: DeckListView = overlay.find_children("*", "VBoxContainer", true, false) \
			.filter(func(n: Node) -> bool: return n is DeckListView)[0]
	list._on_row_action_requested("Some deck", Vector2.ZERO)
	list._open_folder_picker("Some deck")
	var windows := list.get_children().filter(func(n: Node) -> bool: return n is Window)
	assert_array(windows).has_size(2)

	_picker.set_disabled(true)

	await _assert_gone(overlay)
	for window: Variant in windows:
		assert_bool(is_instance_valid(window)).is_false()


func test_the_list_goes_with_its_screen() -> void:
	var overlay := _picker._active_overlay

	_picker.free()

	await _assert_gone(overlay)


func _assert_gone(overlay: Variant) -> void:
	await await_idle_frame()
	await await_idle_frame()
	assert_bool(is_instance_valid(overlay)).is_false()
	for context: Dictionary in GamepadHelper._focus_stack:
		assert_bool(is_instance_valid(context["owner"])).is_true()
