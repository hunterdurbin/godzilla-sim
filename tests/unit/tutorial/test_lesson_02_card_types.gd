extends GdUnitTestSuite

## Lesson 02, Card types (hunterdurbin/godzilla-sim-issue-tracker#162;
## script docs/tutorial/02-card-types.md), the shipped lesson file
## assets/tutorial/lessons/02_card_types.json played headless through
## LessonRunner from step 1 to its goal (tests/fixtures/lesson_play.gd).
## Eight explain steps, no action step, no waits, no scripted opponent
## moves: steps 2-7 each show one enlarged card (Godzilla(1984),
## Godzilla(1993), Super-X, Heat Ray, Destoroyah Perfect Form, Super-X) with
## its callouts; step 8 is the goal. The board is the one Lesson 01 shares
## (turn 1, P1 main phase).

const LessonPlay := preload("res://tests/fixtures/lesson_play.gd")
const LESSON := "res://assets/tutorial/lessons/02_card_types.json"
const HUMAN := Lesson.HUMAN_SEAT
const STRINGS_EN := "res://translations/strings.en.translation"

var _play: LessonPlay


func after_test() -> void:
	if _play:
		_play.exit()
	_play = null


func test_the_lesson_file_reads_as_the_script() -> void:
	var kinds: Array[String] = []
	kinds.resize(8)
	kinds.fill("explain")
	var lesson := LessonPlay.check_file(LESSON, kinds)
	assert_int(lesson.steps.size()).is_equal(8)
	var english: Translation = load(STRINGS_EN)
	var shown: Array[String] = []
	for step in lesson.steps:
		assert_object(step.wait).is_null()
		if step.card.is_empty():
			shown.append("")
			continue
		shown.append(str(step.card["card"]))
		for callout: String in step.card["callouts"]:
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
	_play = LessonPlay.new(LESSON)

	# The shared board: turn 1, P1's main phase; every card the steps
	# enlarge is in the right place.
	assert_int(_play.state().turn_number).is_equal(1)
	assert_int(_play.state().current_player_id).is_equal(HUMAN)
	assert_str(CardUtils.base_id(_play.you().current_monster)).is_equal("ESD02-001")
	assert_int(_play.you().monster_zone).is_equal(1)
	var hand_ids: Array[String] = []
	for card in _play.you().hand:
		hand_ids.append(CardUtils.base_id(card))
	for id in ["ESD02-005", "ESD02-009", "ESD01-016", "ESD02-013"]:
		assert_bool(id in hand_ids).override_failure_message("%s not in hand" % id).is_true()

	# Steps 1-7: no game action or answer is allowed; Next each time.
	_play.explain_through(1, 7)
	await _play.frames()

	# Step 8: the goal, reached by Next on the last step (no action step).
	_play.expect_goal(8)
	# Nothing was played: the board is still turn 1.
	assert_int(_play.state().turn_number).is_equal(1)
	assert_int(_play.you().hand.size()).is_equal(6)


func test_back_returns_through_the_steps() -> void:
	_play = LessonPlay.new(LESSON)
	_play.next_to(4)
	assert_bool(_play.runner.back()).is_true()
	assert_int(_play.step()).is_equal(3)
	_play.next_to(8)
	assert_int(_play.step()).is_equal(8)
