extends GdUnitTestSuite

## SfxManager preloads only the names in SOUND_NAMES: a name it does not list
## plays nothing (hunterdurbin/godzilla-sim-issue-tracker#315). Which literals
## are played is scripts/tools/check_sfx_names.py's half.


func test_the_game_setup_sound_is_loaded() -> void:
	assert_float(SfxManager.sound_length("game_setup")).is_greater(0.0)


func test_every_listed_sound_is_loaded() -> void:
	for sound_name: String in SfxManager.SOUND_NAMES:
		assert_float(SfxManager.sound_length(sound_name)) \
				.override_failure_message("no stream for %s" % sound_name) \
				.is_greater(0.0)
