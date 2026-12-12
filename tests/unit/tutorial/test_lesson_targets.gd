extends GdUnitTestSuite

## The board elements a step's player gesture may press
## (hunterdurbin/godzilla-sim-issue-tracker#190): a press outside them pulses
## the dialog during an action step (the hunterdurbin/godzilla-sim-issue-tracker#190 decision, option (a)). An action
## step spotlights the first press of its game action (lesson 05: the Play
## Battle button), so its card, zone and the prompt's own buttons count too.


func _step(data: Dictionary) -> LessonStep:
	var lesson := Lesson.from_data({
		"format": 1,
		"snapshot": "res://assets/tutorial/boards/lesson_05_battle_card.json",
		"script": [],
		"steps": [data, {"kind": "explain", "text": "STR_X"}],
	}, "res://")
	assert_array(lesson.errors).is_empty()
	return lesson.steps[0]


func test_an_explain_step_targets_its_spotlight_only() -> void:
	var step := _step({"kind": "explain", "text": "STR_X", "spotlight": ["P2.Zone6"]})
	assert_array(LessonTargets.step_targets(step, step.spotlight)).contains_exactly(["P2.Zone6"])


func test_a_battle_card_play_targets_its_button_card_and_zone() -> void:
	var step := _step({"kind": "action", "text": "STR_X", "spotlight": ["ActionPanel/Row1/PlayBattle"],
			"action": {"action": "PLAY_BATTLE", "card": "ESD02-009", "params": {"zone_index": 1}}})
	assert_array(LessonTargets.step_targets(step, step.spotlight)).contains_exactly_in_any_order([
		"ActionPanel/Row1/PlayBattle", "card ESD02-009 @ Player1Hand", "P1.Zone2",
		"ActionPanel/Row0/Cancel", "ActionPanel/Row0/Confirm", "ActionPrompt", "ChoicePanel",
	])


func test_end_main_targets_the_end_main_button() -> void:
	var step := _step({"kind": "action", "text": "STR_X", "action": {"action": "PASS"}})
	assert_array(LessonTargets.step_targets(step, step.spotlight)).contains(["ActionPanel/Row2/EndMain"])


func test_a_strategy_play_targets_its_strategy_zone() -> void:
	var step := _step({"kind": "action", "text": "STR_X",
			"action": {"action": "PLAY_STRATEGY", "card": "ESD02-015", "params": {"strategy_index": 0}}})
	assert_array(LessonTargets.step_targets(step, [])).contains([
		"ActionPanel/Row1/PlayStrategy", "card ESD02-015 @ Player1Hand", "P1.Strategy1"])


func test_answers_target_the_cards_and_zones_they_name() -> void:
	var step := _step({"kind": "action", "text": "STR_X",
			"action": {"choice": "choose_hand_discards", "cards": ["ESD01-016"]},
			"answers": [{"choice": "select_zone", "value": 4}]})
	assert_array(LessonTargets.step_targets(step, [])).contains([
		"card ESD01-016 @ Player1Hand", "P1.Zone5", "P2.Zone5"])
