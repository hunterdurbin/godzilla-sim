extends GdUnitTestSuite

## The saved-match list popup (SavedMatchList) without the Extras screen: its
## buttons act on the kind's store. The store here is a list in memory, so no
## file is read or written.

var _host: Control
var _files: Array[Dictionary]
var _chosen: Array
var _emptied: int


func before_test() -> void:
	GamepadHelper._cancel_swallow_frame = -100
	_host = auto_free(Control.new())
	add_child(_host)
	_files = [_entry("a"), _entry("b"), _entry("c")]
	_files[1]["is_favorite"] = true
	_chosen = []
	_emptied = 0


func _entry(path: String) -> Dictionary:
	return {"path": path, "timestamp": path, "player_names": ["Alice", "Bob"],
		"turn_number": 1, "mode": "solo", "deck_names": ["", ""], "label": "",
		"game_version": "", "is_favorite": false}


func _file(path: String) -> Dictionary:
	for file in _files:
		if file["path"] == path:
			return file
	return {}


## The saves kind over `_files`.
func _kind() -> SavedMatchKind:
	var kind := SavedMatchKind.saves()
	kind.store.read = func() -> Array[Dictionary]: return _files.duplicate(true)
	kind.store.toggle_favorite = func(path: String) -> void:
		_file(path)["is_favorite"] = not _file(path)["is_favorite"]
	kind.store.set_label = func(path: String, label: String) -> void: _file(path)["label"] = label
	kind.store.delete = func(path: String) -> void: _files.erase(_file(path))
	kind.store.delete_all_recent = func() -> void:
		_files = _files.filter(func(file: Dictionary) -> bool: return file["is_favorite"])
	return kind


func _open(kind: SavedMatchKind) -> SavedMatchList:
	var list := SavedMatchList.new(kind, func(entry: Dictionary) -> void:
		_chosen.append([entry["path"], _top() == null]))
	list.emptied.connect(func() -> void: _emptied += 1)
	_host.add_child(list)
	list.open(_files.duplicate(true))
	return list


## The popup in front, null when none is open.
func _top() -> PopupPanel:
	var top: PopupPanel = null
	for child in _host.get_children():
		if child is PopupPanel and (child as PopupPanel).visible:
			top = child
	return top


func _press(key: String, index := 0) -> void:
	var matching := _top().find_children("*", "Button", true, false).filter(func(button: Button) -> bool:
		return button.text == tr(key) and not button.is_queued_for_deletion())
	assert_int(matching.size()).override_failure_message("no button %s" % key).is_greater(index)
	(matching[index] as Button).pressed.emit()


func _row_buttons(list: SavedMatchList, row: int) -> Array[Control]:
	return PadRowList._buttons_of(list._rows._live_rows()[row])


func test_choosing_a_row_closes_the_list_first() -> void:
	var list := _open(_kind())
	(_row_buttons(list, 2)[1] as Button).pressed.emit()
	assert_array(_chosen).is_equal([["c", true]])


func test_a_managed_row_has_star_text_label_and_delete() -> void:
	var list := _open(_kind())
	assert_int(_row_buttons(list, 0).size()).is_equal(4)
	assert_object(list._rows.landing()).is_same(_row_buttons(list, 0)[1])
	assert_str((_row_buttons(list, 0)[0] as Button).text).is_equal(".")
	assert_str((_row_buttons(list, 1)[0] as Button).text).is_equal("*")


func test_the_star_toggles_the_favorite() -> void:
	var list := _open(_kind())
	(_row_buttons(list, 0)[0] as Button).pressed.emit()
	assert_bool(_file("a")["is_favorite"]).is_true()
	assert_str((_row_buttons(list, 0)[0] as Button).text).is_equal("*")


func test_the_label_dialog_saves_the_trimmed_label() -> void:
	var list := _open(_kind())
	_press("STR_EXTRAS_LABEL", 1)
	(_top().find_children("*", "LineEdit", true, false)[0] as LineEdit).text = "  final "
	_press("STR_DB_SAVE")
	assert_str(_file("b")["label"]).is_equal("final")
	assert_object(_top()).is_same(list)
	assert_str((_row_buttons(list, 1)[1] as Button).text).starts_with("[final] ")


func test_delete_waits_for_the_confirm() -> void:
	var list := _open(_kind())
	_press("X", 0)
	assert_int(_files.size()).is_equal(3)
	_press("STR_COMMON_CANCEL")
	assert_int(_files.size()).is_equal(3)
	_press("X", 0)
	_press("STR_EXTRAS_CONFIRM")
	assert_dict(_file("a")).is_empty()
	assert_int(list._rows._live_rows().size()).is_equal(2)


func test_delete_all_recent_keeps_the_favorites() -> void:
	var list := _open(_kind())
	_press("STR_EXTRAS_DELETE_ALL_RECENT")
	_press("STR_EXTRAS_CONFIRM")
	assert_int(list._rows._live_rows().size()).is_equal(1)
	assert_int(_emptied).is_equal(0)


func test_deleting_the_last_entry_closes_the_list_and_says_so() -> void:
	_files = [_entry("a")]
	_open(_kind())
	_press("X", 0)
	_press("STR_EXTRAS_CONFIRM")
	assert_object(_top()).is_null()
	assert_int(_emptied).is_equal(1)


func test_a_filter_that_hides_every_row_leaves_the_list_open_on_cancel() -> void:
	_files = [_entry("a")]
	var list := _open(_kind())
	_toggle(list, "STR_EXTRAS_FAVORITES_ONLY")
	assert_object(_top()).is_same(list)
	assert_int(_emptied).is_equal(0)
	assert_object(list._rows.landing()).is_same(list._cancel)


func test_a_kind_without_a_store_only_chooses_and_filters() -> void:
	var list := _open(SavedMatchKind.saves_to_host())
	assert_int(_row_buttons(list, 0).size()).is_equal(1)
	assert_object(list._rows.landing()).is_same(_row_buttons(list, 0)[0])
	# It keeps the entries it was opened with: a filter reads nothing again.
	_files = []
	_toggle(list, "STR_EXTRAS_FAVORITES_ONLY")
	assert_int(list._rows._live_rows().size()).is_equal(1)
	_toggle(list, "STR_EXTRAS_FAVORITES_ONLY")
	assert_int(list._rows._live_rows().size()).is_equal(3)
	assert_int(_emptied).is_equal(0)


func _toggle(list: SavedMatchList, key: String) -> void:
	for button: Button in list.find_children("*", "Button", true, false):
		if button.text == tr(key):
			button.button_pressed = not button.button_pressed
