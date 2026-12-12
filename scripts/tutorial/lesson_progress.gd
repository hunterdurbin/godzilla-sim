class_name LessonProgress
extends RefCounted

## The tutorial's saved completion (hunterdurbin/godzilla-sim-issue-tracker#159;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 9, 23): which lessons
## the player has completed, saved locally (no online sync). Only the
## checkmark is saved: a lesson exited partway records nothing, so its next
## attempt starts at step 1. Keyed by the lesson's course id
## (`LessonCourse.LESSONS[i].id`), not its number, so reordering the course
## keeps every checkmark on its lesson.
##
## Its own file, not `user://settings.cfg`: progress is not a preference,
## and Options' reset paths never touch it.
##
##     var progress := LessonProgress.new()
##     progress.track(runner, "05_battle_card")   # saves on runner.completed
##     progress.is_completed("05_battle_card")

const DEFAULT_PATH := "user://tutorial_progress.cfg"
const SECTION := "completed"

var path: String
var _config := ConfigFile.new()


## Read the store at `file_path` (missing → nothing completed).
func _init(file_path: String = DEFAULT_PATH) -> void:
	path = file_path
	if FileAccess.file_exists(path):
		var err := _config.load(path)
		if err != OK:
			push_warning("[LessonProgress] could not read %s (error %d): starting empty" % [path, err])
			_config = ConfigFile.new()


func is_completed(lesson_id: String) -> bool:
	return bool(_config.get_value(SECTION, lesson_id, false))


## Record `lesson_id` as completed and save at once.
func mark_completed(lesson_id: String) -> void:
	if is_completed(lesson_id):
		return
	_config.set_value(SECTION, lesson_id, true)
	var err := _config.save(path)
	if err != OK:
		push_warning("[LessonProgress] could not save %s (error %d)" % [path, err])


## Record `lesson_id` when `runner` reaches its goal (`LessonRunner.completed`).
## Exit and Restart never complete, so they record nothing (row 23). A
## runner that already completed (inside `start()`, before the caller could
## track it) is recorded now.
func track(runner: LessonRunner, lesson_id: String) -> void:
	runner.completed.connect(mark_completed.bind(lesson_id))
	if runner.is_complete():
		mark_completed(lesson_id)
