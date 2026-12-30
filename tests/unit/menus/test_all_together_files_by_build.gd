extends GdUnitTestSuite

## All Together replays and saves by build kind
## (hunterdurbin/godzilla-sim-issue-tracker#406,
## hunterdurbin/godzilla-sim-issue-tracker#461): an exported build, stable or
## unstable, does not offer All Together. It lists the files a run that does
## left (desktop builds share one user://) as that run does, but opens no match
## from one. A Head-to-head save opens in every kind.

const BuildKind := preload("res://tests/fixtures/build_kind.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const DIR := "user://_test_all_together_files/"
const SEATS := 3

var _build: Dictionary
var _extras: Control


func before_test() -> void:
	_build = BuildKind.enter(BuildKind.EDITOR)
	DirAccess.make_dir_recursive_absolute(DIR)
	_extras = auto_free(load("res://scenes/menus/Extras.tscn").instantiate())
	add_child(_extras)
	GameSerializer.pending_load = {}


func after_test() -> void:
	GameSerializer.pending_load = {}
	BuildKind.restore(_build)
	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + file)
	DirAccess.remove_absolute(DIR)


func _state() -> GameState:
	var state := GameState.new(SEATS, GameState.Table.ALL_TOGETHER)
	for seat in range(SEATS):
		state.players[seat].current_monster = Real.instance("ESD01-001", seat)
		state.player_names[seat] = "Seat %d" % seat
	return state


func _save_data() -> Dictionary:
	var names: Array[String] = ["A", "B", "C"]
	return GameSerializer.serialize_game_state(_state(), 0, "solo_bot", "", names)


func _write_save() -> void:
	var data := _save_data()
	var file := FileAccess.open(DIR + "save.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func _write_replay() -> void:
	var replay := ReplayData.new()
	replay.table = GameState.Table.ALL_TOGETHER
	replay.seat_count = SEATS
	replay.player_names = ["Seat 0", "Seat 1", "Seat 2"] as Array[String]
	replay.deck_names = ["A", "B", "C"] as Array[String]
	assert_int(ReplayData.save_to_file(replay, DIR + "replay.json")).is_equal(OK)


## The one row the list shows for `entries`, its text.
func _listed_row(kind: SavedMatchKind, entries: Array[Dictionary]) -> String:
	_extras._show_saved_matches(kind, entries, func(_entry: Dictionary) -> void: pass)
	var list: SavedMatchList = _extras.get_child(-1)
	assert_int(kind.shown(entries, false, false).size()).is_equal(1)
	assert_bool(list.visible).is_true()
	list.hide()
	return kind.row_text(entries[0])


func test_every_build_lists_an_all_together_replay_and_save() -> void:
	_write_save()
	_write_replay()
	for build: String in [BuildKind.EDITOR, BuildKind.UNSTABLE, BuildKind.STABLE]:
		BuildKind.enter(build)
		var saves: Array[Dictionary] = []
		GameSerializer._scan_save_subdir(DIR, false, saves)
		var save: Array[Dictionary] = saves.filter(func(entry: Dictionary) -> bool:
			return str(entry["path"]).ends_with("save.json"))
		assert_str(_listed_row(SavedMatchKind.saves(), save)).contains("Seat 0 vs Seat 1 vs Seat 2")
		var replays: Array[Dictionary] = []
		ReplayData._scan_subdir(DIR, false, replays)
		var replay: Array[Dictionary] = replays.filter(func(entry: Dictionary) -> bool:
			return str(entry["path"]).ends_with("replay.json"))
		assert_str(_listed_row(SavedMatchKind.replays(), replay)).contains("Seat 0 vs Seat 1 vs Seat 2")


func test_only_a_build_that_offers_all_together_opens_its_saves() -> void:
	var head_to_head := {"players": [{}, {}]}
	for kind: Array in [[BuildKind.EDITOR, true], [BuildKind.UNSTABLE, false],
			[BuildKind.STABLE, false], [BuildKind.HOTFIX, false]]:
		BuildKind.enter(kind[0])
		assert_bool(AllTogetherSetup.can_open(_save_data())) \
			.override_failure_message("All Together save, %s" % kind[0]).is_equal(kind[1])
		assert_bool(AllTogetherSetup.can_open(head_to_head)).is_true()


## The rows' own buttons: the disabled look, and no press by mouse, key or pad.
func test_load_game_disables_the_row_of_a_save_it_cannot_open() -> void:
	for kind: Array in [[BuildKind.EDITOR, false], [BuildKind.UNSTABLE, true],
			[BuildKind.STABLE, true]]:
		BuildKind.enter(kind[0])
		var entries: Array[Dictionary] = [
			GameSerializer.save_metadata(_save_data()),
			GameSerializer.save_metadata({"players": [{}, {}]}),
		]
		for entry in entries:
			entry.merge({"path": "user://none.json", "is_favorite": false})
		var chosen: Array = []
		_extras._show_saved_matches(SavedMatchKind.saves(), entries,
				func(entry: Dictionary) -> void: chosen.append(entry))
		var list: SavedMatchList = _extras.get_child(-1)
		var rows := list._rows._live_rows()
		var disabled := rows.map(func(row: Control) -> Array: return PadRowList._buttons_of(row) \
				.map(func(button: Button) -> bool: return button.disabled))
		# Star, label and delete still manage the file.
		assert_array(disabled).is_equal([[false, kind[1], false, false], [false, false, false, false]])
		list.hide()


func test_every_replay_row_can_be_chosen_in_an_exported_build(kind: String,
		test_parameters := [[BuildKind.STABLE], [BuildKind.UNSTABLE]]) -> void:
	BuildKind.enter(kind)
	assert_bool(SavedMatchKind.replays().can_choose(
			{"table": int(GameState.Table.ALL_TOGETHER)})).is_true()


## Whatever led here, the file itself is checked before it is staged for the
## board.
func test_no_load_path_stages_an_all_together_save_in_an_exported_build(kind: String,
		test_parameters := [[BuildKind.STABLE], [BuildKind.UNSTABLE]]) -> void:
	_write_save()
	BuildKind.enter(kind)
	_extras._launch_load_game(DIR + "save.json")
	assert_dict(GameSerializer.pending_load).is_empty()
	_extras._host_online_with_save(DIR + "save.json")
	assert_dict(GameSerializer.pending_load).is_empty()
	var editor: BoardEditorOverlayUI = auto_free(BoardEditorOverlayUI.new())
	editor._status = auto_free(Label.new())
	editor._load_snapshot(DIR + "save.json")
	assert_dict(GameSerializer.pending_load).is_empty()
