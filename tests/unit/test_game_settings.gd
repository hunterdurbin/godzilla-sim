extends GdUnitTestSuite

## SteamOS auto-fullscreen must yield to Godot's built-in display flags.
## The engine consumes those flags before OS.get_cmdline_args() sees them,
## so GameSettings reads the raw argv (/proc/self/cmdline on Linux) and
## matches against this list — keep it in sync with Godot's CLI options.

const GameSettingsScript := preload("res://scripts/settings/game_settings.gd")


func test_contains_display_flag_matches_all_display_options() -> void:
	for flag: String in [
		"-f", "--fullscreen", "-w", "--windowed", "-m", "--maximized",
		"--resolution", "--position",
	]:
		var argv := PackedStringArray(["game_binary", flag])
		assert_bool(GameSettingsScript.contains_display_flag(argv)) \
				.override_failure_message("expected %s to be detected" % flag).is_true()


func test_contains_display_flag_ignores_other_args() -> void:
	var argv := PackedStringArray([
		"game_binary", "--path", "/some/where", "-s", "res://script.gd",
		"--verbose", "--", "--fullscreen-ish",
	])
	assert_bool(GameSettingsScript.contains_display_flag(argv)).is_false()


func test_contains_display_flag_empty_argv() -> void:
	assert_bool(GameSettingsScript.contains_display_flag(PackedStringArray())).is_false()


func test_parse_null_separated_argv_proc_cmdline_format() -> void:
	# /proc/self/cmdline is NUL-separated with a trailing NUL.
	var raw := _null_separated(["game_binary", "--windowed"])
	assert_that(GameSettingsScript.parse_null_separated_argv(raw)) \
			.is_equal(PackedStringArray(["game_binary", "--windowed"]))


func test_parse_null_separated_argv_no_trailing_null() -> void:
	var raw := _null_separated(["game_binary", "--resolution", "1920x1080"])
	raw.resize(raw.size() - 1)
	assert_that(GameSettingsScript.parse_null_separated_argv(raw)) \
			.is_equal(PackedStringArray(["game_binary", "--resolution", "1920x1080"]))


func test_parse_null_separated_argv_empty() -> void:
	assert_that(GameSettingsScript.parse_null_separated_argv(PackedByteArray())) \
			.is_equal(PackedStringArray())


func _null_separated(tokens: Array[String]) -> PackedByteArray:
	var raw := PackedByteArray()
	for token in tokens:
		raw.append_array(token.to_utf8_buffer())
		raw.append(0)
	return raw


## saves_disabled: no save writes settings.cfg while it is set
## (scripts/settings/README.md § Memory-only runs).
const PROBE_PATH := "user://test_game_settings_probe.cfg"


func after_test() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROBE_PATH))


func _probe_settings() -> GameSettingsScript:
	var settings: GameSettingsScript = auto_free(GameSettingsScript.new())
	settings.settings_path = PROBE_PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROBE_PATH))
	return settings


func test_save_writes_the_settings_file() -> void:
	var settings := _probe_settings()
	settings.use_mobile_layout = true
	settings.save()
	var config := ConfigFile.new()
	assert_int(config.load(PROBE_PATH)).is_equal(OK)
	assert_bool(config.get_value("advanced", "use_mobile_layout", false)).is_true()


func test_saves_disabled_skips_every_save() -> void:
	var settings := _probe_settings()
	settings.saves_disabled = true
	settings.use_mobile_layout = true
	settings.save()
	settings.set_locale(TranslationServer.get_locale())
	settings.save_reconnect_session("ROOM", true, "rumble_west", false)
	settings.clear_reconnect_session()
	assert_bool(FileAccess.file_exists(PROBE_PATH)).is_false()


func test_saves_disabled_keeps_the_saved_file() -> void:
	var settings := _probe_settings()
	settings.save()
	settings.saves_disabled = true
	settings.use_mobile_layout = true
	settings.save()
	var config := ConfigFile.new()
	assert_int(config.load(PROBE_PATH)).is_equal(OK)
	assert_bool(config.get_value("advanced", "use_mobile_layout", true)).is_false()


func test_saves_disabled_is_off_by_default() -> void:
	assert_bool(_probe_settings().saves_disabled).is_false()


## Total breakdown order (hunterdurbin/godzilla-sim-issue-tracker#238):
## battle zones first by default, saved and read back like every visual
## option, an unknown value clamped.
func test_total_breakdown_order_defaults_to_battle_zones_first() -> void:
	assert_int(_probe_settings().total_breakdown_order) \
			.is_equal(GameSettingsScript.TotalBreakdownOrder.BATTLE_FIRST)


func test_total_breakdown_order_persists() -> void:
	var settings := _probe_settings()
	settings.total_breakdown_order = GameSettingsScript.TotalBreakdownOrder.STRATEGY_FIRST
	settings.save()
	var fresh: GameSettingsScript = auto_free(GameSettingsScript.new())
	fresh.settings_path = PROBE_PATH
	fresh._load()
	assert_int(fresh.total_breakdown_order).is_equal(GameSettingsScript.TotalBreakdownOrder.STRATEGY_FIRST)


func test_total_breakdown_order_clamps_an_unknown_value() -> void:
	var fresh := _probe_settings()
	var config := ConfigFile.new()
	config.set_value("visual", "total_breakdown_order", 7)
	assert_int(config.save(PROBE_PATH)).is_equal(OK)
	fresh._load()
	assert_int(fresh.total_breakdown_order).is_equal(GameSettingsScript.TotalBreakdownOrder.STRATEGY_FIRST)
