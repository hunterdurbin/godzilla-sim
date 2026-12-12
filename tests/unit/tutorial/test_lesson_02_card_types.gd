extends GdUnitTestSuite

## Lesson 02, Card types (hunterdurbin/godzilla-sim-issue-tracker#162;
## script docs/tutorial/02-card-types.md), the shipped lesson file
## assets/tutorial/lessons/02_card_types.json played headless through
## LessonRunner from step 1 to its goal. Eight explain steps, no action step,
## no waits, no scripted opponent moves: steps 2-7 each show one enlarged
## card (Godzilla(1984), Godzilla(1993), Super-X, Heat Ray, Destoroyah
## Perfect Form, Super-X) with its callouts; step 8 is the goal. The
## board is the one Lesson 01 shares (turn 1, P1 main phase).

const LESSON := "res://assets/tutorial/lessons/02_card_types.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
const SUPER_X := "ESD02-009"
const STRINGS_EN := "res://translations/strings.en.translation"

var _runner: LessonRunner


func after_test() -> void:
	if _runner:
		_runner.exit()
	_runner = null


func _start() -> LessonRunner:
	var lesson := Lesson.load_file(LESSON)
	assert_array(lesson.errors).is_empty()
	_runner = LessonRunner.new(lesson)
	assert_bool(_runner.start()).is_true()
	return _runner


func _step() -> int:
	return _runner.current_index() + 1


func _frames(count: int = 3) -> void:
	for i in range(count):
		await get_tree().process_frame


func _you() -> PlayerState:
	return _runner.turn_manager.game_state.players[HUMAN]


## Next until step `n` (1-based) is current.
func _next_to(n: int) -> void:
	while _step() < n:
		if not _runner.next():
			break


## Every main-phase game action the board could ask for, as
## [action_type, card base id, params]: each card-playing ActionType with
## each of the human's hand cards (and none), each zone and strategy zone
## (and none); PASS (End Main) as the board sends it.
func _every_main_action() -> Array[Array]:
	var cards: Array[String] = [""]
	for card in _you().hand:
		var id := CardUtils.base_id(card)
		if id not in cards:
			cards.append(id)
	var param_sets: Array[Dictionary] = [{}]
	for z in range(8):
		param_sets.append({"zone_index": z})
	for s in range(3):
		param_sets.append({"strategy_index": s})
	var out: Array[Array] = []
	for action_type: int in CardEnums.ActionType.values():
		if action_type == CardEnums.ActionType.PASS:
			# End Main names no card and no zone.
			out.append([action_type, "", {}])
			continue
		for card_id in cards:
			for params in param_sets:
				out.append([action_type, card_id, params])
	return out


## The main-phase game actions the current step allows.
func _allowed_main_actions() -> Array[Array]:
	var out: Array[Array] = []
	for probe in _every_main_action():
		if _runner.allows_main_action(probe[0], probe[1], probe[2]):
			out.append(probe)
	return out


func _assert_no_answer_allowed() -> void:
	for entry: Dictionary in [
		{"choice": "select_zone", "value": 1},
		{"choice": "select_hand_card", "card": SUPER_X},
		{"choice": "choose_hand_discards", "cards": ["ESD01-016"]},
	]:
		assert_bool(_runner.allows_answer(entry)).is_false()


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := Lesson.load_file(LESSON)

	assert_array(lesson.errors).is_empty()
	assert_int(lesson.steps.size()).is_equal(8)
	assert_array(lesson.script_entries).is_empty()
	assert_int(lesson.game_seed).is_equal(1)
	var english: Translation = load(STRINGS_EN)
	var shown: Array[String] = []
	for step in lesson.steps:
		assert_str(step.kind).is_equal("explain")
		assert_object(step.wait).is_null()
		# Row 15: every step's text is a translation key with an English string.
		assert_str(str(english.get_message(step.text))) \
				.override_failure_message("%s has no English string" % step.text).is_not_empty()
		if step.card.is_empty():
			shown.append("")
			continue
		shown.append(str(step.card["card"]))
		var card_type: int = CardData.get_card_by_id(str(step.card["card"]))["card_type"]
		for callout: String in step.card["callouts"]:
			assert_dict(CardAnatomy.callout(card_type, callout)).is_not_empty()
			assert_str(str(english.get_message(CardAnatomy.label_key(callout)))).is_not_empty()
	assert_array(shown).is_equal(["", "ESD02-001", "ESD02-005", "ESD02-009", "ESD01-016",
		"ESD02-013", "ESD02-009", ""])


func test_the_cards_are_the_ones_the_script_names() -> void:
	# Card types and ranks as the script reads them (2.2.1-2.2.4).
	var expected := {
		"ESD02-001": [CardEnums.CardType.MONSTER, 1],
		"ESD02-005": [CardEnums.CardType.MONSTER, 3],
		"ESD02-009": [CardEnums.CardType.BATTLE, 4],
		"ESD01-016": [CardEnums.CardType.STRATEGY, 1],
		"ESD02-013": [CardEnums.CardType.BATTLE, 8],
	}
	for id: String in expected:
		var data: Dictionary = CardData.get_card_by_id(id)
		assert_int(int(data["card_type"])).is_equal(expected[id][0])
		assert_int(int(data["rank"])).is_equal(expected[id][1])


func test_the_lesson_plays_to_its_goal() -> void:
	_start()
	var completions: Array[int] = []
	_runner.completed.connect(func() -> void: completions.append(_step()))
	var diverged: Array[String] = []
	_runner.script_diverged.connect(func(reason: String) -> void: diverged.append(reason))

	# The shared board: turn 1, P1's main phase; every card the steps
	# enlarge is in the right place.
	assert_int(_runner.turn_manager.game_state.turn_number).is_equal(1)
	assert_int(_runner.turn_manager.game_state.current_player_id).is_equal(HUMAN)
	assert_str(CardUtils.base_id(_you().current_monster)).is_equal("ESD02-001")
	assert_int(_you().monster_zone).is_equal(1)
	var hand_ids: Array[String] = []
	for card in _you().hand:
		hand_ids.append(CardUtils.base_id(card))
	for id in ["ESD02-005", "ESD02-009", "ESD01-016", "ESD02-013"]:
		assert_bool(id in hand_ids).override_failure_message("%s not in hand" % id).is_true()

	# Steps 1-7: no game action or answer is allowed; Next each time.
	for n in range(1, 8):
		assert_int(_step()).is_equal(n)
		assert_bool(_runner.can_next()).is_true()
		assert_array(_allowed_main_actions()).is_empty()
		_assert_no_answer_allowed()
		assert_bool(_runner.next()).is_true()
	await _frames()

	# Step 8: the goal, reached by Next on the last step (no action step).
	assert_int(_step()).is_equal(8)
	assert_array(completions).is_equal([8])
	assert_bool(_runner.is_complete()).is_true()
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_empty()
	assert_array(diverged).is_empty()
	# Nothing was played: the board is still turn 1.
	assert_int(_runner.turn_manager.game_state.turn_number).is_equal(1)
	assert_int(_you().hand.size()).is_equal(6)


func test_back_returns_through_the_steps() -> void:
	_start()
	_next_to(4)
	assert_bool(_runner.back()).is_true()
	assert_int(_step()).is_equal(3)
	_next_to(8)
	assert_int(_step()).is_equal(8)
