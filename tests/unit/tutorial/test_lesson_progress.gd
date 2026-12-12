extends GdUnitTestSuite

## The tutorial's saved completion (hunterdurbin/godzilla-sim-issue-tracker#159;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 9, 23): a lesson the
## runner completes is saved locally and survives a reload; a lesson exited
## partway saves nothing. Played on the fixture lesson
## (tests/fixtures/lessons/every_step_kind.json, driven as in
## test_lesson_runner.gd).

const FIXTURE := "res://tests/fixtures/lessons/every_step_kind.json"
const LESSON_ID := "fixture_every_step_kind"
const HUMAN := Lesson.HUMAN_SEAT

var _runner: LessonRunner
var _path: String


func before_test() -> void:
	_path = "user://test_lesson_progress_%d.cfg" % Time.get_ticks_usec()


func after_test() -> void:
	if _runner:
		_runner.exit()
	_runner = null
	if FileAccess.file_exists(_path):
		DirAccess.remove_absolute(_path)


func _start() -> LessonRunner:
	var lesson := Lesson.load_file(FIXTURE)
	assert_array(lesson.errors).is_empty()
	_runner = LessonRunner.new(lesson)
	assert_bool(_runner.start()).is_true()
	return _runner


func _frames(count: int = 3) -> void:
	for i in range(count):
		await get_tree().process_frame


func _step() -> int:
	return _runner.current_index() + 1


func _hand_index(seat: int, card_id: String) -> int:
	var hand: Array[Dictionary] = _runner.turn_manager.game_state.players[seat].hand
	for i in range(hand.size()):
		if CardUtils.base_id(hand[i]) == card_id:
			return i
	return -1


## The fixture lesson played to its goal (as test_lesson_runner.gd's
## test_completion_fires_on_the_goal_step).
func _play_to_completion() -> void:
	_runner.input.hand_discard_requested.connect(func(_pid: int, _count: int) -> void: pass)
	while _step() < 3:
		_runner.next()
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": _hand_index(HUMAN, "ESD02-009"), "zone_index": 1})
	_runner.next()
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PASS)
	while _step() < 9:
		_runner.next()
		await _frames()
	_runner.input.resolve_hand_discard(HUMAN, _runner.input.hand_indices_by_id(HUMAN, ["ESD01-016"]))
	await _frames()
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PASS)
	await _frames()
	_runner.next()


func test_a_fresh_store_has_nothing_completed() -> void:
	var progress := LessonProgress.new(_path)
	assert_bool(progress.is_completed(LESSON_ID)).is_false()


func test_completion_is_saved_and_survives_a_reload() -> void:
	var progress := LessonProgress.new(_path)
	_start()
	progress.track(_runner, LESSON_ID)

	await _play_to_completion()

	assert_bool(_runner.is_complete()).is_true()
	assert_bool(progress.is_completed(LESSON_ID)).is_true()
	var reloaded := LessonProgress.new(_path)
	assert_bool(reloaded.is_completed(LESSON_ID)).is_true()
	assert_bool(reloaded.is_completed("some_other_lesson")).is_false()


func test_exiting_partway_saves_nothing() -> void:
	var progress := LessonProgress.new(_path)
	_start()
	progress.track(_runner, LESSON_ID)
	while _step() < 3:
		_runner.next()

	_runner.exit()

	assert_bool(progress.is_completed(LESSON_ID)).is_false()
	assert_bool(LessonProgress.new(_path).is_completed(LESSON_ID)).is_false()
	assert_bool(FileAccess.file_exists(_path)) \
		.override_failure_message("exiting partway wrote the progress file").is_false()


func test_a_completed_lesson_stays_completed_after_a_partway_replay() -> void:
	var progress := LessonProgress.new(_path)
	progress.mark_completed(LESSON_ID)
	_start()
	progress.track(_runner, LESSON_ID)
	_runner.exit()
	assert_bool(LessonProgress.new(_path).is_completed(LESSON_ID)).is_true()


## A lesson can complete inside `LessonRunner.start()` (its goal reached at
## once, e.g. a one-step lesson): tracking it afterwards, as lesson select
## does, still saves the checkmark.
func test_a_runner_that_completed_while_starting_is_saved() -> void:
	var lesson := Lesson.from_data({"format": 1, "snapshot": "lesson_05_battle_card.json",
			"script": [], "steps": [{"kind": "explain", "text": "STR_X"}]}, "res://assets/tutorial/boards")
	assert_array(lesson.errors).is_empty()
	_runner = LessonRunner.new(lesson)
	assert_bool(_runner.start()).is_true()
	assert_bool(_runner.is_complete()).override_failure_message("the one-step lesson did not complete at start").is_true()
	var progress := LessonProgress.new(_path)

	progress.track(_runner, LESSON_ID)

	assert_bool(LessonProgress.new(_path).is_completed(LESSON_ID)).is_true()
