extends GdUnitTestSuite

## Reading a lesson file (hunterdurbin/godzilla-sim-issue-tracker#158; hunterdurbin/godzilla-sim-issue-tracker#152
## row 25: hand-editable data): the fixture's fields as written, and one
## error line per hand-editing mistake.

const FIXTURE := "res://tests/fixtures/lessons/every_step_kind.json"
const BOARDS := "res://assets/tutorial/boards"


func _minimal(steps: Array, script: Array = []) -> Dictionary:
	return {"format": 1, "snapshot": "lesson_05_battle_card.json", "script": script, "steps": steps}


func _explain(extra: Dictionary = {}) -> Dictionary:
	var step := {"kind": "explain", "text": "STR_X"}
	step.merge(extra, true)
	return step


func _errors_of(data: Dictionary) -> Array[String]:
	return Lesson.from_data(data, BOARDS).errors


func test_the_fixture_reads_as_written() -> void:
	var lesson := Lesson.load_file(FIXTURE)

	assert_array(lesson.errors).is_empty()
	assert_int(lesson.steps.size()).is_equal(11)
	assert_int(lesson.game_seed).is_equal(1)
	assert_int(int(lesson.snapshot["turn_number"])).is_equal(7)
	assert_int(lesson.script_entries.size()).is_equal(5)
	var first := lesson.steps[0]
	assert_bool(first.is_explain()).is_true()
	assert_str(first.text).is_equal("STR_TUTORIAL_FIXTURE_STEP_01")
	assert_array(first.spotlight).is_equal(["P2.Zone6"])
	assert_str(first.dialog).is_equal(LessonStep.DIALOG_BOTTOM)
	var play := lesson.steps[2]
	assert_bool(play.is_action()).is_true()
	assert_int(play.main_action_type()).is_equal(CardEnums.ActionType.PLAY_BATTLE)
	var counter := lesson.steps[5].wait
	assert_str(counter.moment).is_equal(LessonPlayerInput.COUNTER_CHECK)
	assert_int(counter.seat).is_equal(Lesson.HUMAN_SEAT)
	var destroy := lesson.steps[9]
	assert_int(destroy.wait.scripted_index).is_equal(3)
	assert_array(destroy.spotlight_after).is_equal(["P1.DiscardInfo"])


func test_a_minimal_lesson_has_no_errors() -> void:
	assert_array(_errors_of(_minimal([_explain()]))).is_empty()


func test_hand_editing_mistakes_are_each_reported() -> void:
	var cases := {
		"unknown key": _minimal([_explain({"spotlite": ["P1.Zone1"]})]),
		"unknown kind": _minimal([_explain({"kind": "quiz"})]),
		"missing text": _minimal([{"kind": "explain"}]),
		"bad dialog": _minimal([_explain({"dialog": "left"})]),
		"unknown moment": _minimal([_explain({"wait": {"moment": "lunch"}})]),
		"bad seat": _minimal([_explain({"wait": {"moment": "counter_check", "seat": "P3"}})]),
		"scripted action out of range": _minimal([_explain({"wait": {"scripted_action": 2}})], [{"action": "PASS"}]),
		"scripted action counted from 0": _minimal([_explain({"wait": {"scripted_action": 0}})], [{"action": "PASS"}]),
		"action step that waits": _minimal([
			{"kind": "action", "text": "STR_X", "action": {"action": "PASS"}, "wait": {"moment": "counter_check"}},
			_explain()]),
		"action step with no action": _minimal([{"kind": "action", "text": "STR_X"}, _explain()]),
		"unknown action": _minimal([{"kind": "action", "text": "STR_X", "action": {"action": "ATTACK"}}, _explain()]),
		"unknown choice": _minimal([{"kind": "action", "text": "STR_X", "action": {"choice": "pick"}}, _explain()]),
		"explain step with an action": _minimal([_explain({"action": {"action": "PASS"}})]),
		"goal is an action step": _minimal([{"kind": "action", "text": "STR_X", "action": {"action": "PASS"}}]),
		"spotlight_after without a wait": _minimal([_explain({"spotlight_after": ["P1.Zone1"]})]),
		"missing snapshot file": {"format": 1, "snapshot": "nope.json", "steps": [_explain()]},
		"wrong format": {"format": 2, "snapshot": "lesson_05_battle_card.json", "steps": [_explain()]},
		"no steps": _minimal([]),
	}
	for mistake: String in cases:
		assert_array(_errors_of(cases[mistake])).override_failure_message("%s: no error" % mistake).is_not_empty()


## A board commit always carries the play's zone (battle) or strategy zone
## (strategy), so an action step that leaves it out could never pass: the
## step names exactly one game action (row 18), its zone included.
func test_a_card_play_step_must_fix_its_zone() -> void:
	var battle := {"action": "PLAY_BATTLE", "card": "ESD02-009"}
	var strategy := {"action": "PLAY_STRATEGY", "card": "ESD01-016", "params": {}}
	for act: Dictionary in [battle, strategy]:
		var errors := _errors_of(_minimal([{"kind": "action", "text": "STR_X", "action": act}, _explain()]))
		assert_array(errors).override_failure_message("%s without its zone: no error" % act["action"]).is_not_empty()
	var fixed_battle := {"action": "PLAY_BATTLE", "card": "ESD02-009", "params": {"zone_index": 1}}
	var fixed_strategy := {"action": "PLAY_STRATEGY", "card": "ESD01-016", "params": {"strategy_index": 0}}
	for act: Dictionary in [fixed_battle, fixed_strategy]:
		assert_array(_errors_of(_minimal([{"kind": "action", "text": "STR_X", "action": act}, _explain()]))).is_empty()


func test_the_snapshot_path_is_relative_to_the_lesson_file_or_absolute() -> void:
	var relative := Lesson.from_data(_minimal([_explain()]), BOARDS)
	var data := _minimal([_explain()])
	data["snapshot"] = BOARDS.path_join("lesson_05_battle_card.json")
	var absolute := Lesson.from_data(data, "res://elsewhere")

	assert_array(relative.errors).is_empty()
	assert_array(absolute.errors).is_empty()
	assert_dict(absolute.snapshot).is_equal(relative.snapshot)


func test_an_action_step_allows_its_fixed_answers_and_nothing_else() -> void:
	var lesson := Lesson.from_data(_minimal([
		{"kind": "action", "text": "STR_X", "action": {"choice": "choose_option", "value": 0},
			"answers": [{"choice": "search_cards", "card": "ESD02-010"}, {"choice": "select_zones", "value": [1, 3]}]},
		_explain()]), BOARDS)
	var step := lesson.steps[0]

	assert_bool(step.allows_answer({"choice": "choose_option", "value": 0})).is_true()
	assert_bool(step.allows_answer({"choice": "choose_option", "value": 1})).is_false()
	assert_bool(step.allows_answer({"choice": "search_cards", "card": "ESD02-010"})).is_true()
	assert_bool(step.allows_answer({"choice": "search_cards", "card": "ESD02-007"})).is_false()
	assert_bool(step.allows_answer({"choice": "search_cards", "skip": true})).is_false()
	# Zones are a set; parsed numbers may be floats.
	assert_bool(step.allows_answer({"choice": "select_zones", "value": [3.0, 1]})).is_true()
	assert_bool(step.allows_answer({"choice": "select_zones", "value": [1]})).is_false()
	assert_bool(step.matches_choice_action({"choice": "search_cards", "card": "ESD02-010"})).is_false()
	assert_bool(lesson.steps[1].allows_answer({"choice": "choose_option", "value": 0})).is_false()
