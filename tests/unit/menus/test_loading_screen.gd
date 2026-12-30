extends GdUnitTestSuite

## The start screen goes on to the main menu at once when there was no art to
## download, and holds a download's result long enough to read
## (hunterdurbin/godzilla-sim-issue-tracker#464).

const SCENE := "res://scenes/menus/LoadingScreen.tscn"


## Starts no download and changes no scene.
class StillScreen extends "res://scenes/menus/loading_screen.gd":
	var left: int = 0

	func _ready() -> void:
		pass

	func _go_to_main_menu() -> void:
		left += 1


var _screen: StillScreen


func before_test() -> void:
	var scene := (load(SCENE) as PackedScene).instantiate()
	scene.set_script(StillScreen)
	_screen = auto_free(scene)
	add_child(_screen)


func test_no_pause_when_all_art_is_there() -> void:
	_screen._on_download_complete(0, 479, 0)

	assert_int(_screen.left).is_equal(1)
	assert_str(_screen.status_label.text).is_equal(tr("STR_LS_UP_TO_DATE"))


func test_a_download_shows_its_result_first(downloaded: int, failed: int, _test_parameters := [
		[3, 0], [0, 2], [3, 2]]) -> void:
	_screen._on_download_complete(downloaded, 470, failed)

	assert_int(_screen.left).is_equal(0)
	assert_str(_screen.status_label.text).is_equal(tr("STR_LS_DONE_FMT") % [downloaded, 470, failed])
	await get_tree().create_timer(0.7).timeout
	assert_int(_screen.left).is_equal(1)
