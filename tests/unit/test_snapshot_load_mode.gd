extends GdUnitTestSuite

## The match mode a loaded snapshot plays in (`GameSerializer.load_mode`),
## shared by Extras -> Load Game and the F4 board editor's Load. A lesson's
## preset board loaded outside LessonScene has no LessonRunner to resume and
## script it, so it plays as a normal SOLO board, not a frozen LESSON match.


func test_a_lesson_snapshot_loads_as_a_solo_game() -> void:
	assert_int(GameSerializer.load_mode(GameSerializer.MODE_LESSON, NetworkManager.Mode.SOLO_BOT)) \
			.is_equal(NetworkManager.Mode.SOLO)
	assert_int(GameSerializer.load_mode(GameSerializer.MODE_LESSON, NetworkManager.Mode.LESSON)) \
			.is_equal(NetworkManager.Mode.SOLO)


func test_solo_and_solo_bot_saves_load_in_their_own_mode() -> void:
	assert_int(GameSerializer.load_mode("solo", NetworkManager.Mode.LESSON)).is_equal(NetworkManager.Mode.SOLO)
	assert_int(GameSerializer.load_mode("solo_bot", NetworkManager.Mode.SOLO)).is_equal(NetworkManager.Mode.SOLO_BOT)


func test_an_unknown_mode_loads_in_the_fallback() -> void:
	assert_int(GameSerializer.load_mode("", NetworkManager.Mode.SOLO_BOT)).is_equal(NetworkManager.Mode.SOLO_BOT)
	assert_int(GameSerializer.load_mode("lan", NetworkManager.Mode.SOLO)).is_equal(NetworkManager.Mode.SOLO)


func test_a_load_from_inside_a_lesson_never_stays_a_lesson_match() -> void:
	# F4 Load on a lesson's board passes the running LESSON mode as fallback.
	assert_int(GameSerializer.load_mode("", NetworkManager.Mode.LESSON)).is_equal(NetworkManager.Mode.SOLO)
