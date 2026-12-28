extends GdUnitTestSuite

## All Together replays and saves, listed from Extras in both kinds of build
## (hunterdurbin/godzilla-sim-issue-tracker#406): a stable release, which does
## not offer All Together, lists the files an unstable build left (desktop
## builds of both kinds share one user://) as that build does.

const BuildKind := preload("res://tests/fixtures/build_kind.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const DIR := "user://_test_all_together_files/"
const SEATS := 3

var _build: Dictionary
var _extras: Control


func before_test() -> void:
	_build = BuildKind.enter(BuildKind.UNSTABLE)
	DirAccess.make_dir_recursive_absolute(DIR)
	_extras = auto_free(load("res://scenes/menus/Extras.tscn").instantiate())
	add_child(_extras)


func after_test() -> void:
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


func _write_save() -> void:
	var names: Array[String] = ["A", "B", "C"]
	var data := GameSerializer.serialize_game_state(_state(), 0, "solo_bot", "", names)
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


func test_both_builds_list_an_all_together_replay_and_save() -> void:
	_write_save()
	_write_replay()
	for version: String in [BuildKind.UNSTABLE, BuildKind.STABLE]:
		BuildKind.enter(version)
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
