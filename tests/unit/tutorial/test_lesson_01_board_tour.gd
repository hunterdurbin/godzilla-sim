extends GdUnitTestSuite

## Lesson 01, Board tour (hunterdurbin/godzilla-sim-issue-tracker#161;
## script docs/tutorial/01-board-tour.md), the shipped lesson file
## assets/tutorial/lessons/01_board_tour.json played headless through
## LessonRunner from step 1 to its goal. 15 explain steps, no action step,
## no scripted opponent moves, no waits: the lesson ends on Next at step 15.
## The board is the opening position shared with Lesson 02.

const LESSON := "res://assets/tutorial/lessons/01_board_tour.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT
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


func _opponent() -> PlayerState:
	return _runner.turn_manager.game_state.players[SCRIPTED]


## Every main-phase game action the board could ask for that the current
## step allows (each card-playing ActionType with each hand card and zone,
## and PASS), as [action_type, card base id, params].
func _allowed_main_actions() -> Array[Array]:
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
			if _runner.allows_main_action(action_type, "", {}):
				out.append([action_type, "", {}])
			continue
		for card_id in cards:
			for params in param_sets:
				if _runner.allows_main_action(action_type, card_id, params):
					out.append([action_type, card_id, params])
	return out


func test_the_lesson_file_reads_as_the_script() -> void:
	var lesson := Lesson.load_file(LESSON)

	assert_array(lesson.errors).is_empty()
	assert_int(lesson.steps.size()).is_equal(15)
	assert_array(lesson.script_entries).is_empty()
	assert_int(lesson.game_seed).is_equal(1)
	var english: Translation = load(STRINGS_EN)
	for step in lesson.steps:
		assert_str(step.kind).is_equal("explain")
		assert_object(step.wait).is_null()
		# Row 15: every step's text is a translation key with an English string.
		assert_str(str(english.get_message(step.text))) \
				.override_failure_message("%s has no English string" % step.text).is_not_empty()


func test_the_board_is_the_opening_position() -> void:
	_start()
	var gs := _runner.turn_manager.game_state

	assert_int(gs.turn_number).is_equal(1)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	assert_int(_you().hand.size()).is_equal(6)
	assert_int(_opponent().hand.size()).is_equal(5)
	assert_int(_you().main_deck.size()).is_equal(44)
	assert_int(_opponent().main_deck.size()).is_equal(45)
	for p: PlayerState in [_you(), _opponent()]:
		assert_int(p.monster_zone).is_equal(1)
		assert_int(p.rage).is_equal(0)
		assert_int(p.monster_deck.size()).is_equal(3)
		assert_int(p.discard_pile.size()).is_equal(0)
		assert_int(p.get_monster_rank()).is_equal(1)
	assert_str(CardUtils.base_id(_you().current_monster)).is_equal("ESD02-001")
	assert_str(CardUtils.base_id(_opponent().current_monster)).is_equal("ESD01-001")


func test_the_lesson_plays_to_its_goal_on_next() -> void:
	_start()
	var completions: Array[int] = []
	_runner.completed.connect(func() -> void: completions.append(_step()))
	var diverged: Array[String] = []
	_runner.script_diverged.connect(func(reason: String) -> void: diverged.append(reason))

	for n in range(1, 15):
		assert_int(_step()).is_equal(n)
		# An explain step allows no game action and Next always passes it.
		assert_array(_allowed_main_actions()).is_empty()
		assert_bool(_runner.can_next()).is_true()
		assert_bool(_runner.next()).is_true()
	await _frames()

	assert_int(_step()).is_equal(15)
	assert_array(completions).is_equal([15])
	assert_bool(_runner.is_complete()).is_true()
	assert_bool(_runner.can_next()).is_false()
	assert_array(_allowed_main_actions()).is_empty()
	assert_array(diverged).is_empty()
	# Nothing the tour does touches the game.
	assert_int(_runner.turn_manager.game_state.turn_number).is_equal(1)
	assert_int(_you().hand.size()).is_equal(6)


func test_back_returns_through_every_step() -> void:
	_start()
	for n in range(3):
		assert_bool(_runner.next()).is_true()
	assert_bool(_runner.can_back()).is_true()
	assert_bool(_runner.back()).is_true()
	assert_int(_step()).is_equal(3)
