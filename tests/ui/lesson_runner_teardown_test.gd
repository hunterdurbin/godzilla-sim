extends Node

## Leak check for the lesson step engine
## (hunterdurbin/godzilla-sim-issue-tracker#158): the fixture lesson
## (tests/fixtures/lessons/every_step_kind.json) left by Exit at step 1, by
## Exit while the engine is held for a later step, after Restart, and after
## completion. Each path must free the whole engine graph.
##
## Run (no "Leaked instance" line may appear; the run prints
## "LESSON RUNNER TEARDOWN: PASS" and quits):
##   godot --headless --verbose --path . res://tests/ui/LessonRunnerTeardownTest.tscn

const FIXTURE := "res://tests/fixtures/lessons/every_step_kind.json"


func _ready() -> void:
	for mode: String in ["exit", "exit_held", "restart", "complete"]:
		await _run(mode)
	print("LESSON RUNNER TEARDOWN: PASS")
	get_tree().quit()


func _run(mode: String) -> void:
	var runner := LessonRunner.new(Lesson.load_file(FIXTURE))
	assert(runner.start(), "%s: start" % mode)
	runner.input.hand_discard_requested.connect(func(_pid: int, _count: int) -> void: pass)
	if mode != "exit":
		await _advance(runner, 3)
		await runner.turn_manager.submit_action(CardEnums.ActionType.PLAY_BATTLE,
				{"hand_index": runner.input.hand_indices_by_id(0, ["ESD02-009"])[0], "zone_index": 1})
		await _advance(runner, 5)
		await runner.turn_manager.submit_action(CardEnums.ActionType.PASS)
		await _frames()
		assert(not runner.input.held_moment().is_empty(), "%s: held for step 7" % mode)
	if mode == "restart":
		assert(runner.restart(), "restart")
		await _advance(runner, 2)
	if mode == "complete":
		await _advance(runner, 9)
		runner.input.resolve_hand_discard(0, runner.input.hand_indices_by_id(0, ["ESD01-016"]))
		await _frames()
		await _advance(runner, 11)
		assert(runner.is_complete(), "complete")
	print("LESSON RUNNER TEARDOWN: %s at step %d held=%s" % [mode, runner.current_index() + 1, str(runner.input.held_moment())])
	runner.exit()
	await _frames()


func _advance(runner: LessonRunner, step: int) -> void:
	while runner.current_index() + 1 < step:
		if not runner.next():
			await _frames()


func _frames() -> void:
	for i in range(3):
		await get_tree().process_frame
