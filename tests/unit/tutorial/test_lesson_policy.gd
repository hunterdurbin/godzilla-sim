extends GdUnitTestSuite

## The board's lesson IntentPolicy (hunterdurbin/godzilla-sim-issue-tracker#190;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 21, 27 as amended; ADR
## 0009) on the fixture lesson (tests/fixtures/lessons/every_step_kind.json):
## 1-2 explain, 3 action PLAY_BATTLE Super-X (ESD02-009) → zone 2
## (zone_index 1), 4 explain, 5 action PASS, ... 9 action: answer the
## 【Enter】 discard with Heat Ray (ESD01-016). Intents carry card instance
## ids, as the board builds them.

const FIXTURE := "res://tests/fixtures/lessons/every_step_kind.json"
const HUMAN := Lesson.HUMAN_SEAT
const PLAY_BATTLE := CardEnums.ActionType.PLAY_BATTLE
const SUPER_X := "ESD02-009"

var _runner: LessonRunner
var _policy: LessonPolicy


func before_test() -> void:
	var lesson := Lesson.load_file(FIXTURE)
	assert_array(lesson.errors).is_empty()
	_runner = LessonRunner.new(lesson)
	assert_bool(_runner.start()).is_true()
	_policy = LessonPolicy.new(_runner)


func after_test() -> void:
	_runner.exit()
	_runner = null
	_policy = null


func _next_to(n: int) -> void:
	while _runner.current_index() + 1 < n:
		if not _runner.next():
			break


## The instance id of the human's first hand card with base id `base`.
func _hand_id(base: String) -> String:
	for card: Dictionary in _runner.turn_manager.game_state.players[HUMAN].hand:
		if CardUtils.base_id(card) == base:
			return card["id"]
	return ""


## The instance id of a human hand card that is not `base`.
func _other_hand_id(base: String) -> String:
	for card: Dictionary in _runner.turn_manager.game_state.players[HUMAN].hand:
		if CardUtils.base_id(card) != base:
			return card["id"]
	return ""


func _probe(intent: BoardIntent) -> BoardIntent:
	intent.source = BoardIntent.PROBE
	return intent


func test_an_explain_step_allows_no_game_action() -> void:
	assert_bool(_policy.allows(BoardIntent.begin_action(HUMAN, PLAY_BATTLE, &"action_button"))).is_false()
	assert_bool(_policy.allows(BoardIntent.end_main(HUMAN, &"end_main_button"))).is_false()
	assert_bool(_policy.allows(BoardIntent.play(HUMAN, PLAY_BATTLE, _hand_id(SUPER_X), 1, &"drag"))).is_false()
	assert_bool(_policy.allows(BoardIntent.pick_hand_card(HUMAN, _hand_id(SUPER_X), -1, &"", &"drag"))).is_false()
	# Backing out of a staged action is never a game action.
	assert_bool(_policy.allows(BoardIntent.cancel(HUMAN, &"cancel_button"))).is_true()


func test_an_action_step_allows_its_staging_and_its_commit_only() -> void:
	_next_to(3)
	var super_x := _hand_id(SUPER_X)
	var other := _other_hand_id(SUPER_X)
	# The button, the card and the zone of the step's game action.
	assert_bool(_policy.allows(_probe(BoardIntent.begin_action(HUMAN, PLAY_BATTLE, &"")))).is_true()
	assert_bool(_policy.allows(BoardIntent.begin_action(HUMAN, CardEnums.ActionType.GAIN_RAGE, &"action_button"))).is_false()
	assert_bool(_policy.allows(BoardIntent.pick_hand_card(HUMAN, super_x, PLAY_BATTLE, &"", &"hand_card"))).is_true()
	assert_bool(_policy.allows(BoardIntent.pick_hand_card(HUMAN, other, PLAY_BATTLE, &"", &"hand_card"))).is_false()
	# A probe with the zone not yet chosen (zone -1) is the step's action.
	assert_bool(_policy.allows(_probe(BoardIntent.play(HUMAN, PLAY_BATTLE, super_x, -1, &"")))).is_true()
	assert_bool(_policy.allows(BoardIntent.play(HUMAN, PLAY_BATTLE, super_x, 1, &"zone_click"))).is_true()
	assert_bool(_policy.allows(BoardIntent.play(HUMAN, PLAY_BATTLE, super_x, 2, &"zone_click"))).is_false()
	assert_bool(_policy.allows(BoardIntent.end_main(HUMAN, &"end_main_button"))).is_false()
	assert_bool(_policy.allows(BoardIntent.begin_end_main(HUMAN, &"end_main_button"))).is_false()


func test_an_action_step_allows_the_drag_of_its_card_only() -> void:
	_next_to(3)
	assert_bool(_policy.allows(BoardIntent.pick_hand_card(HUMAN, _hand_id(SUPER_X), -1, &"", &"drag"))).is_true()
	assert_bool(_policy.allows(BoardIntent.pick_hand_card(HUMAN, _other_hand_id(SUPER_X), -1, &"", &"drag"))).is_false()
	assert_bool(_policy.allows(BoardIntent.play(HUMAN, CardEnums.ActionType.GAIN_RAGE, _hand_id(SUPER_X), -1, &"drag"))).is_false()


func test_after_back_nothing_is_allowed() -> void:
	_next_to(3)
	assert_bool(_runner.back()).is_true()
	assert_bool(_policy.allows(BoardIntent.begin_action(HUMAN, PLAY_BATTLE, &"action_button"))).is_false()


func test_the_end_main_step_allows_end_main_only() -> void:
	_next_to(3)
	await _runner.turn_manager.submit_action(PLAY_BATTLE,
			{"hand_index": _runner.input.hand_indices_by_id(HUMAN, [SUPER_X])[0], "zone_index": 1})
	_next_to(5)
	assert_int(_runner.current_index() + 1).is_equal(5)
	assert_bool(_policy.allows(BoardIntent.end_main(HUMAN, &"end_main_button"))).is_true()
	assert_bool(_policy.allows(BoardIntent.begin_end_main(HUMAN, &"end_main_button"))).is_true()
	assert_bool(_policy.allows(BoardIntent.begin_action(HUMAN, PLAY_BATTLE, &"action_button"))).is_false()


func test_the_scripted_seat_never_acts_through_the_board() -> void:
	_next_to(3)
	assert_bool(_policy.allows(BoardIntent.begin_action(Lesson.SCRIPTED_SEAT, PLAY_BATTLE, &"action_button"))).is_false()


func test_an_answer_step_allows_its_fixed_answer_only() -> void:
	_runner.input.hand_discard_requested.connect(func(_pid: int, _count: int) -> void: pass)
	_next_to(3)
	await _runner.turn_manager.submit_action(PLAY_BATTLE,
			{"hand_index": _runner.input.hand_indices_by_id(HUMAN, [SUPER_X])[0], "zone_index": 1})
	_next_to(5)
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PASS)
	for i in range(10):
		await get_tree().process_frame
		_next_to(9)
	assert_int(_runner.current_index() + 1).is_equal(9)
	var heat_ray := _hand_id("ESD01-016")
	var other := _other_hand_id("ESD01-016")
	assert_bool(_policy.allows(BoardIntent.toggle_hand_pick(HUMAN, &"hand_discard", heat_ray, &"hand_card"))).is_true()
	assert_bool(_policy.allows(BoardIntent.toggle_hand_pick(HUMAN, &"hand_discard", other, &"hand_card"))).is_false()
	var answer := BoardIntent.answer(HUMAN, &"hand_discard", &"confirm_button")
	answer.value = [heat_ray]
	assert_bool(_policy.allows(answer)).is_true()
	answer.value = [other]
	assert_bool(_policy.allows(answer)).is_false()
	assert_bool(_policy.allows(BoardIntent.end_main(HUMAN, &"end_main_button"))).is_false()


func test_acknowledging_a_reveal_is_never_refused() -> void:
	assert_bool(_policy.allows(BoardIntent.answer(HUMAN, &"cards_revealed", &"overlay"))).is_true()
