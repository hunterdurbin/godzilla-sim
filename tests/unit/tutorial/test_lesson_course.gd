extends GdUnitTestSuite

## The tutorial's lesson registry (hunterdurbin/godzilla-sim-issue-tracker#159;
## hunterdurbin/godzilla-sim-issue-tracker#152 row 10): every lesson in the
## recommended order of docs/tutorial/README.md, each with a stable id, a
## title key and its lesson file; a lesson whose file has not landed yet is
## listed but not available.

const FIXTURE := "res://tests/fixtures/lessons/every_step_kind.json"


func test_the_course_lists_the_sixteen_lessons_in_the_recommended_order() -> void:
	var ids: Array[String] = []
	for entry: Dictionary in LessonCourse.LESSONS:
		ids.append(str(entry.id))
	assert_array(ids).is_equal([
		"01_board_tour", "02_card_types", "03_turn_flow", "04_gain_rage",
		"05_battle_card", "06_strategy_card", "07_monster_card_and_rank_up",
		"08_counter_phase", "09_advance_and_invasion_win", "10_enter",
		"11_awakening", "12_burst", "13_evolution", "14_revenge",
		"15_dominate", "16_when_invading",
	])


func test_every_lesson_has_a_translated_title_in_english_and_japanese() -> void:
	var locale_before := TranslationServer.get_locale()
	for locale: String in ["en", "ja"]:
		TranslationServer.set_locale(locale)
		for entry: Dictionary in LessonCourse.LESSONS:
			var key := str(entry.title)
			assert_str(TranslationServer.translate(key)) \
				.override_failure_message("%s has no %s text" % [key, locale]).is_not_equal(key)
	TranslationServer.set_locale(locale_before)


## hunterdurbin/godzilla-sim-issue-tracker#200: every shipped lesson's step
## text has its own Japanese (not the English fallback), with the English
## text's BBCode markup.
func test_every_shipped_step_has_japanese_text_with_the_english_markup() -> void:
	var locale_before := TranslationServer.get_locale()
	for entry: Dictionary in LessonCourse.LESSONS:
		if not LessonCourse.is_available(entry):
			continue
		var lesson := Lesson.load_file(str(entry.path))
		for step: LessonStep in lesson.steps:
			TranslationServer.set_locale("en")
			var en := TranslationServer.translate(step.text)
			TranslationServer.set_locale("ja")
			var ja := TranslationServer.translate(step.text)
			assert_str(ja).override_failure_message("%s has no ja text" % step.text) \
				.is_not_equal(step.text).is_not_equal(en)
			for tag: String in ["[b]", "[/b]", "[i]", "[/i]"]:
				assert_int(ja.count(tag)) \
					.override_failure_message("%s: %s count differs from the English" % [step.text, tag]) \
					.is_equal(en.count(tag))
	TranslationServer.set_locale(locale_before)


func test_a_lesson_is_available_only_when_its_file_exists() -> void:
	assert_bool(LessonCourse.is_available({"id": "fixture", "title": "", "path": FIXTURE})).is_true()
	assert_bool(LessonCourse.is_available(
		{"id": "missing", "title": "", "path": "res://lessons/no_such_lesson.json"})).is_false()


func test_next_available_skips_lessons_that_have_not_landed() -> void:
	var lessons: Array[Dictionary] = [
		{"id": "a", "title": "", "path": FIXTURE},
		{"id": "b", "title": "", "path": "res://lessons/no_such_lesson.json"},
		{"id": "c", "title": "", "path": FIXTURE},
	]
	assert_int(LessonCourse.next_available(lessons, 0)).is_equal(2)
	assert_int(LessonCourse.next_available(lessons, 1)).is_equal(2)


func test_the_last_available_lesson_has_no_next() -> void:
	var lessons: Array[Dictionary] = [
		{"id": "a", "title": "", "path": FIXTURE},
		{"id": "b", "title": "", "path": "res://lessons/no_such_lesson.json"},
	]
	assert_int(LessonCourse.next_available(lessons, 0)).is_equal(-1)
