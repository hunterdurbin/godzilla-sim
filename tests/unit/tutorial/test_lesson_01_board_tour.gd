extends GdUnitTestSuite

## Lesson 01, Board tour (hunterdurbin/godzilla-sim-issue-tracker#161;
## script docs/tutorial/01-board-tour.md), the shipped lesson file
## assets/tutorial/lessons/01_board_tour.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd). 15
## explain steps, no action step, no scripted opponent moves, no waits: the
## lesson ends on Next at step 15. The board is the opening position shared
## with Lesson 02.

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/01_board_tour.json"
const HUMAN := Lesson.HUMAN_SEAT

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


func test_the_lesson_file_reads_as_the_script() -> void:
	var kinds: Array[String] = []
	kinds.resize(15)
	kinds.fill("explain")
	var lesson := LessonPlay.check_file(LESSON, kinds)
	assert_int(lesson.steps.size()).is_equal(15)
	for step in lesson.steps:
		assert_object(step.wait).is_null()


func test_the_board_is_the_opening_position() -> void:
	_play = LessonPlay.new(LESSON)
	var gs := _play.state()

	assert_int(gs.turn_number).is_equal(1)
	assert_int(gs.current_player_id).is_equal(HUMAN)
	assert_int(gs.current_phase).is_equal(CardEnums.GamePhase.MAIN)
	assert_int(_play.you().hand.size()).is_equal(6)
	assert_int(_play.opponent().hand.size()).is_equal(5)
	assert_int(_play.you().main_deck.size()).is_equal(44)
	assert_int(_play.opponent().main_deck.size()).is_equal(45)
	for p: PlayerState in [_play.you(), _play.opponent()]:
		assert_int(p.monster_zone).is_equal(1)
		assert_int(p.rage).is_equal(0)
		assert_int(p.monster_deck.size()).is_equal(3)
		assert_int(p.discard_pile.size()).is_equal(0)
		assert_int(p.get_monster_rank()).is_equal(1)
	assert_str(CardUtils.base_id(_play.you().current_monster)).is_equal("ESD02-001")
	assert_str(CardUtils.base_id(_play.opponent().current_monster)).is_equal("ESD01-001")


func test_the_lesson_plays_to_its_goal_on_next() -> void:
	_play = LessonPlay.new(LESSON)

	# An explain step allows no game action and Next always passes it.
	_play.explain_through(1, 14)
	await _play.frames()

	_play.expect_goal(15)
	# Nothing the tour does touches the game.
	assert_int(_play.state().turn_number).is_equal(1)
	assert_int(_play.you().hand.size()).is_equal(6)


func test_back_returns_through_every_step() -> void:
	_play = LessonPlay.new(LESSON)
	for n in range(3):
		assert_bool(_play.runner.next()).is_true()
	assert_bool(_play.runner.can_back()).is_true()
	assert_bool(_play.runner.back()).is_true()
	assert_int(_play.step()).is_equal(3)
