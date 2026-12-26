extends GdUnitTestSuite

## The replay a host sends its client (EndGameController.rpc_receive_replay)
## is host input: only log tokens are saved, under a plain file name
## (hunterdurbin/godzilla-sim-issue-tracker#353).

var _paths: Array[String] = []


func after_test() -> void:
	for path: String in _paths:
		DirAccess.remove_absolute(path)
	_paths.clear()


## Receives `data` as a client does and returns the path it saved to.
func _received(data: Dictionary, file_name: String) -> String:
	var path := ReplayData.get_version_recent_dir(ReplayData._get_game_version()) + file_name
	_paths.append(path)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var end_game: EndGameController = auto_free(EndGameController.new())
	end_game.rpc_receive_replay(JSON.stringify(data).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP))
	return path


func test_only_log_tokens_are_saved() -> void:
	var token := {"type": "player_pass", "player_id": 1}
	var path := _received({"timestamp": "2001-02-03 04:05:06", "snapshots": [
			{"log_lines": ["[img]res://icon.svg[/img]", token, 3, ["x"], null]},
			{"log_lines": "[b]forged[/b]"},
			{},
	]}, "replay_20010203_040506.json")

	var saved := ReplayData.load_from_file(path)
	assert_array(saved.snapshots[0]["log_lines"]).has_size(1)
	assert_str(str(saved.snapshots[0]["log_lines"][0]["type"])).is_equal("player_pass")
	assert_array(saved.snapshots[1]["log_lines"]).is_empty()
	assert_bool(saved.snapshots[2].has("log_lines")).is_false()


func test_the_hosts_timestamp_cannot_leave_the_replay_folder() -> void:
	var path := _received({"timestamp": "/../..\\x", "snapshots": []}, "replay_" + "/../..\\x.json".validate_filename())

	assert_bool(FileAccess.file_exists(path)).is_true()


## A local file is read as written: replays from before tokens hold rendered
## BBCode lines.
func test_a_local_files_string_lines_are_kept() -> void:
	var replay := ReplayData.new()
	replay.from_dict({"snapshots": [{"log_lines": ["[b]old[/b]"]}]})

	assert_array(replay.snapshots[0]["log_lines"]).is_equal(["[b]old[/b]"])
