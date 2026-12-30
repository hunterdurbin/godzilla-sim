extends GdUnitTestSuite

## The saved-match list popup (SavedMatchList) without the Extras screen: its
## buttons act on the kind's store. The store here is a list in memory, so no
## file is read or written.

const BuildKind := preload("res://tests/fixtures/build_kind.gd")
const NOT_OFFERED_EN := "All Together matches can't be opened in this version yet."
const NOT_OFFERED_JA := "「みんなで！ゴジカ」の対戦は、このバージョンではまだ開けません。"

var _host: Control
var _files: Array[Dictionary]
var _chosen: Array
var _emptied: int
var _build: Dictionary
var _locale: String


func before_test() -> void:
	_build = BuildKind.enter(BuildKind.EDITOR)
	_locale = TranslationServer.get_locale()
	GamepadHelper._cancel_swallow_frame = -100
	_host = auto_free(Control.new())
	add_child(_host)
	_files = [_entry("a"), _entry("b"), _entry("c")]
	_files[1]["is_favorite"] = true
	_chosen = []
	_emptied = 0


func after_test() -> void:
	TranslationServer.set_locale(_locale)
	BuildKind.restore(_build)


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
	return _over_files(SavedMatchKind.saves())


## `kind` with a store that reads and changes `_files`.
func _over_files(kind: SavedMatchKind) -> SavedMatchKind:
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


## The popup in front, null when none is open: a dialog is a child of its list.
func _top(under: Node = _host) -> PopupPanel:
	var top: PopupPanel = null
	for child in under.get_children():
		if child is PopupPanel and (child as PopupPanel).visible:
			top = child
	if top == null:
		return null
	var over := _top(top)
	return top if over == null else over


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


func test_saves_to_host_have_a_star_and_no_label_or_delete() -> void:
	var list := _open(_over_files(SavedMatchKind.saves_to_host()))
	var stars := range(3).map(func(row: int) -> String:
		return (_row_buttons(list, row)[0] as Button).text)
	assert_array(stars).is_equal([".", "*", "."])
	for row in range(3):
		assert_int(_row_buttons(list, row).size()).is_equal(2)
	assert_object(list._rows.landing()).is_same(_row_buttons(list, 0)[1])
	assert_int(list._rows._toolbar.size()).is_equal(2)
	(_row_buttons(list, 2)[1] as Button).pressed.emit()
	assert_array(_chosen).is_equal([["c", true]])


func test_the_star_of_a_save_to_host_toggles_the_favorite() -> void:
	var list := _open(_over_files(SavedMatchKind.saves_to_host()))
	(_row_buttons(list, 0)[0] as Button).pressed.emit()
	assert_bool(_file("a")["is_favorite"]).is_true()
	_toggle(list, "STR_EXTRAS_FAVORITES_ONLY")
	assert_int(list._rows._live_rows().size()).is_equal(2)
	assert_str(list._count.text).is_equal(tr("STR_EXTRAS_LIST_COUNT_FMT") % [2, 3, 2])


func test_a_list_whose_last_save_to_host_is_gone_closes_and_says_so() -> void:
	var list := _open(_over_files(SavedMatchKind.saves_to_host()))
	_files = [_entry("table")]
	_files[0]["table"] = int(GameState.Table.ALL_TOGETHER)
	_toggle(list, "STR_EXTRAS_CURRENT_VERSION")
	assert_object(_top()).is_null()
	assert_int(_emptied).is_equal(1)


func _toggle(list: SavedMatchList, key: String) -> void:
	for button: Button in list.find_children("*", "Button", true, false):
		if button.text == tr(key):
			button.button_pressed = not button.button_pressed


# --- Dialogs over the list ---

## One window can't have two exclusive children: the engine logs an error.
func test_the_dialogs_open_over_the_list_without_an_error() -> void:
	var list := _open(_kind())
	for key: String in ["STR_EXTRAS_LABEL", "X", "STR_EXTRAS_DELETE_ALL_RECENT"]:
		@warning_ignore("redundant_await")
		await assert_error(func() -> void: _press(key)).is_success()
		assert_object(_top()).is_not_same(list)
		_press("STR_COMMON_CANCEL")
		assert_object(_top()).is_same(list)
	assert_int(_files.size()).is_equal(3)


func test_a_closed_dialog_is_freed() -> void:
	var list := _open(_kind())
	_press("STR_EXTRAS_LABEL")
	var dialog := _top()
	_press("STR_COMMON_CANCEL")
	assert_bool(dialog.is_queued_for_deletion()).is_true()
	assert_bool(list.visible).is_true()


# --- The line saying why rows are greyed out ---

## "b", the favorite, is an All Together save.
func _with_an_all_together_save() -> void:
	_files[1]["table"] = int(GameState.Table.ALL_TOGETHER)


## The text between the title and the list's own controls, "" for none.
func _line_under_title(list: SavedMatchList) -> String:
	var labels: Array[Node] = list._notice.get_parent().get_children().filter(func(node: Node) -> bool:
		return node is Label and (node as Label).visible)
	assert_str((labels[0] as Label).text).is_equal(tr("STR_EXTRAS_LOAD_GAME"))
	return "" if labels.size() == 1 else (labels[1] as Label).text


func test_an_exported_build_says_why_all_together_saves_are_greyed_out() -> void:
	_with_an_all_together_save()
	for build: String in [BuildKind.STABLE, BuildKind.HOTFIX, BuildKind.UNSTABLE]:
		BuildKind.enter(build)
		for text: Array in [["en", NOT_OFFERED_EN], ["ja", NOT_OFFERED_JA]]:
			TranslationServer.set_locale(text[0])
			var list := _open(_kind())
			assert_str(_line_under_title(list)).is_equal(text[1])
			list.hide()


func test_a_build_that_offers_all_together_has_no_line() -> void:
	_with_an_all_together_save()
	assert_str(_line_under_title(_open(_kind()))).is_empty()


func test_no_line_without_an_all_together_save() -> void:
	BuildKind.enter(BuildKind.STABLE)
	assert_str(_line_under_title(_open(_kind()))).is_empty()


func test_a_save_greyed_out_for_another_reason_brings_up_no_line() -> void:
	BuildKind.enter(BuildKind.STABLE)
	var kind := _kind()
	kind._choosable = func(_save: Dictionary) -> bool: return false
	var list := _open(kind)
	assert_bool((_row_buttons(list, 0)[1] as Button).disabled).is_true()
	assert_str(_line_under_title(list)).is_empty()


func test_the_line_follows_the_rows_listed() -> void:
	_with_an_all_together_save()
	_files[1]["is_favorite"] = false
	_files[0]["is_favorite"] = true
	BuildKind.enter(BuildKind.STABLE)
	var list := _open(_kind())
	_toggle(list, "STR_EXTRAS_FAVORITES_ONLY")
	assert_str(_line_under_title(list)).is_empty()
	_toggle(list, "STR_EXTRAS_FAVORITES_ONLY")
	assert_str(_line_under_title(list)).is_equal(tr("STR_AT_NOT_IN_THIS_VERSION"))
	_press("X", 1)
	_press("STR_EXTRAS_CONFIRM")
	assert_str(_line_under_title(list)).is_empty()


## A second click on a filter must not land on a row that moved up under it.
func test_the_buttons_stay_in_place_when_the_line_goes() -> void:
	_with_an_all_together_save()
	_files[1]["is_favorite"] = false
	BuildKind.enter(BuildKind.STABLE)
	var list := _open(_kind())
	await get_tree().process_frame
	var filter: Control = list._rows._toolbar[2]
	var places := [filter.global_position.y, list._cancel.global_position.y]
	_toggle(list, "STR_EXTRAS_FAVORITES_ONLY")
	await get_tree().process_frame
	await get_tree().process_frame
	assert_str(_line_under_title(list)).is_empty()
	assert_array([filter.global_position.y, list._cancel.global_position.y]).is_equal(places)


func test_hosting_and_replays_have_no_line() -> void:
	_with_an_all_together_save()
	BuildKind.enter(BuildKind.STABLE)
	for kind: SavedMatchKind in [SavedMatchKind.saves_to_host(), SavedMatchKind.replays()]:
		assert_str(kind.notice_key(kind.shown(_files, false, false))).is_empty()
