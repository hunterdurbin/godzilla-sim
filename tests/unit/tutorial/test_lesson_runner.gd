extends GdUnitTestSuite

## The lesson step engine on the fixture lesson
## (hunterdurbin/godzilla-sim-issue-tracker#158; hunterdurbin/godzilla-sim-issue-tracker#152 rows 18, 19, 23, 26,
## 27 as amended): tests/fixtures/lessons/every_step_kind.json, on Lesson
## 05's preset board (assets/tutorial/boards/lesson_05_battle_card.json,
## rebuilt by .claude/skills/verify/scenarios/build_lesson_05_snapshot.gd).
## Its steps, 1-based as in the file:
##   1-2 explain (a card spotlight on 2), 3 action PLAY_BATTLE Super-X →
##   zone 2, 4 explain, 5 action PASS, 6 explain waiting for P1's counter
##   check, 7 for P2's start-phase draw, 8 for scripted action 1 (P2 plays
##   Godzilla(2023), whose 【Enter】 makes P1 discard to 4), 9 action: answer
##   that discard with Heat Ray, 10 explain waiting for scripted action 4
##   (P2's Ginza Annihilated destroy pick, an answer), 11 the goal.

const FIXTURE := "res://tests/fixtures/lessons/every_step_kind.json"
const HUMAN := Lesson.HUMAN_SEAT
const SCRIPTED := Lesson.SCRIPTED_SEAT

var _runner: LessonRunner


func after_test() -> void:
	if _runner:
		_runner.exit()
	_runner = null


func _start() -> LessonRunner:
	var lesson := Lesson.load_file(FIXTURE)
	assert_array(lesson.errors).is_empty()
	_runner = LessonRunner.new(lesson)
	assert_bool(_runner.start()).is_true()
	return _runner


## Stands in for the board: with a prompt signal connected the human's
## engine choices wait for a resolve_* call (unconnected, SignalPlayerInput
## answers with its default at once).
func _show_prompts() -> void:
	_runner.input.hand_discard_requested.connect(func(_pid: int, _count: int) -> void: pass)


## Lets deferred engine work run (ScriptedSeatDriver submits on idle).
func _frames(count: int = 3) -> void:
	for i in range(count):
		await get_tree().process_frame


## 1-based step number shown.
func _step() -> int:
	return _runner.current_index() + 1


func _hand_index(seat: int, card_id: String) -> int:
	var hand: Array[Dictionary] = _runner.turn_manager.game_state.players[seat].hand
	for i in range(hand.size()):
		if CardUtils.base_id(hand[i]) == card_id:
			return i
	return -1


func _play_super_x(zone_index: int) -> void:
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PLAY_BATTLE,
			{"hand_index": _hand_index(HUMAN, "ESD02-009"), "zone_index": zone_index})


## Next until step `n` (1-based) is current.
func _next_to(n: int) -> void:
	while _step() < n:
		if not _runner.next():
			break


## Steps 1-5 played: Super-X into zone 2, End Main.
func _play_turn_seven() -> void:
	_next_to(3)
	await _play_super_x(1)
	_runner.next()
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PASS)


func test_an_explain_step_passes_on_next_and_back_returns_through_it() -> void:
	_start()
	assert_int(_step()).is_equal(1)
	assert_bool(_runner.can_back()).is_false()

	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(2)
	assert_dict(_runner.current_step().card).is_equal(
		{"card": "ESD02-009", "at": "Player1Hand", "callouts": ["rank", "counter_power"]})

	assert_bool(_runner.back()).is_true()
	assert_int(_step()).is_equal(1)
	assert_bool(_runner.next()).is_true()
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(3)
	# An action step has no Next.
	assert_bool(_runner.can_next()).is_false()
	assert_bool(_runner.next()).is_false()
	assert_bool(_runner.back()).is_true()
	assert_int(_step()).is_equal(2)


func test_an_action_step_passes_only_when_its_game_action_resolves() -> void:
	_start()
	_next_to(3)
	assert_bool(_runner.allows_main_action(CardEnums.ActionType.PLAY_BATTLE, "ESD02-009", {"zone_index": 1})).is_true()
	assert_bool(_runner.allows_main_action(CardEnums.ActionType.PLAY_BATTLE, "ESD02-009", {"zone_index": 2})).is_false()
	assert_bool(_runner.allows_main_action(CardEnums.ActionType.PASS, "")).is_false()

	# A different game action (the same card into zone 3) resolves but does
	# not pass the step.
	await _play_super_x(2)
	assert_int(_step()).is_equal(3)

	_runner.restart()
	_next_to(3)
	await _play_super_x(1)

	assert_int(_step()).is_equal(4)
	# Back stops at the action step just passed (row 19).
	assert_bool(_runner.can_back()).is_false()
	assert_str(CardUtils.base_id(_runner.turn_manager.game_state.players[HUMAN].get_zone_top_card(1))).is_equal("ESD02-009")


func test_an_explain_step_waits_for_an_engine_moment() -> void:
	_start()
	var ready_steps: Array[int] = []
	_runner.step_ready.connect(func(i: int, _s: LessonStep) -> void: ready_steps.append(i + 1))
	_next_to(3)
	await _play_super_x(1)
	_runner.next()
	# P1's counter check is step 6's wait: End Main reaches it, and the
	# counter runs (6000 counter power against 6000 threat).
	var countered: Array[int] = []
	_runner.turn_manager.events.counter_succeeded.connect(
		func(pid: int, _cp: int, _t: int, _rt: int, _et: int) -> void: countered.append(pid))
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PASS)

	assert_int(_step()).is_equal(6)
	assert_array(countered).is_equal([HUMAN])
	assert_bool(ready_steps.has(6)).is_true()
	# Step 7's wait (P2's start-phase draw) holds the engine there while
	# step 6 is read.
	assert_dict(_runner.input.held_moment()).is_equal({"moment": LessonPlayerInput.START_DRAW, "seat": SCRIPTED})
	var hand_before := _runner.turn_manager.game_state.players[SCRIPTED].hand.size()

	assert_bool(_runner.next()).is_true()

	assert_int(_step()).is_equal(7)
	assert_bool(ready_steps.has(7)).is_true()
	assert_int(_runner.turn_manager.game_state.players[SCRIPTED].hand.size()).is_equal(hand_before + 1)


func test_an_explain_step_waits_for_scripted_game_actions_main_phase_and_answer() -> void:
	_start()
	_show_prompts()
	# What the board shows when step 10 becomes ready: the answer resolved.
	var zone_two_when_ready: Array[Dictionary] = []
	_runner.step_ready.connect(func(i: int, _s: LessonStep) -> void:
		if i + 1 == 10:
			zone_two_when_ready.append(_runner.turn_manager.game_state.players[HUMAN].get_zone_top_card(1)))
	await _play_turn_seven()
	_next_to(7)
	await _frames()
	var p2 := _runner.turn_manager.game_state.players[SCRIPTED]
	# Step 8's wait holds the engine before P2's first scripted game action.
	assert_dict(_runner.input.held_moment()).is_equal({"moment": LessonPlayerInput.SCRIPTED_ACTION, "seat": SCRIPTED})
	assert_str(CardUtils.base_id(p2.current_monster)).is_equal("ESD01-002")

	assert_bool(_runner.next()).is_true()
	await get_tree().process_frame

	assert_int(_step()).is_equal(8)
	assert_bool(_runner.is_waiting()).is_false()
	assert_str(CardUtils.base_id(p2.current_monster)).is_equal("ESD01-005")

	# Step 9 answers the 【Enter】 discard; step 10 waits for P2's destroy
	# pick (script entry 4, an answer given inside the GAIN_RAGE action).
	assert_bool(_runner.next()).is_true()
	await _frames()
	assert_array(_runner.input.pending_kinds()).is_equal(["hand_discard"])
	_runner.input.resolve_hand_discard(HUMAN, _runner.input.hand_indices_by_id(HUMAN, ["ESD01-016"]))
	await _frames()
	assert_int(_step()).is_equal(10)
	assert_bool(_runner.is_waiting()).is_false()
	assert_int(_runner.input.script_cursor(SCRIPTED)).is_greater_equal(4)
	assert_array(zone_two_when_ready).is_equal([{}])
	var p1 := _runner.turn_manager.game_state.players[HUMAN]
	assert_dict(p1.get_zone_top_card(1)).is_empty()
	assert_str(CardUtils.base_id(p1.get_zone_top_card(0))).is_equal("ESD02-009")


func test_a_fixed_answer_is_what_the_engine_receives() -> void:
	_start()
	_show_prompts()
	var asked: Array[int] = []
	_runner.input.hand_discard_requested.connect(func(_pid: int, _count: int) -> void: asked.append(_step()))
	await _play_turn_seven()
	_next_to(8)
	await get_tree().process_frame
	# The discard prompt is open on step 8; step 9 allows only Heat Ray.
	assert_array(asked).is_equal([8])
	assert_bool(_runner.allows_answer({"choice": "choose_hand_discards", "cards": ["ESD01-016"]})).is_false()
	assert_bool(_runner.next()).is_true()
	assert_int(_step()).is_equal(9)
	assert_bool(_runner.allows_answer({"choice": "choose_hand_discards", "cards": ["ESD02-012"]})).is_false()
	assert_bool(_runner.allows_answer({"choice": "choose_hand_discards", "cards": ["ESD01-016"]})).is_true()
	var answered: Array[Dictionary] = []
	_runner.input.choice_answered.connect(func(_seat: int, entry: Dictionary) -> void: answered.append(entry))

	_runner.input.resolve_hand_discard(HUMAN, _runner.input.hand_indices_by_id(HUMAN, ["ESD01-016"]))
	for i in range(5):
		await get_tree().process_frame

	assert_array(answered).is_equal([{"choice": "choose_hand_discards", "cards": ["ESD01-016"]}])
	var p1 := _runner.turn_manager.game_state.players[HUMAN]
	var discarded: Array[String] = []
	for card in p1.discard_pile:
		discarded.append(CardUtils.base_id(card))
	assert_array(discarded).contains(["ESD01-016"])
	assert_int(_step()).is_equal(10)


func test_restart_restores_the_snapshot_and_seed_at_step_one() -> void:
	_start()
	var first_roll := randi()
	_show_prompts()
	await _play_turn_seven()
	_next_to(7)
	await _frames()
	var old_tm := _runner.turn_manager

	assert_bool(_runner.restart()).is_true()
	var second_roll := randi()

	assert_int(_step()).is_equal(1)
	assert_bool(_runner.is_complete()).is_false()
	assert_object(_runner.turn_manager).is_not_same(old_tm)
	# The torn-down match ran nothing more.
	assert_bool(old_tm.is_game_over).is_true()
	assert_int(second_roll).is_equal(first_roll)
	var gs := _runner.turn_manager.game_state
	var snap := _runner.lesson.snapshot
	assert_int(gs.turn_number).is_equal(int(snap["turn_number"]))
	assert_int(gs.current_player_id).is_equal(int(snap["current_player_id"]))
	assert_int(gs.current_phase).is_equal(int(snap["current_phase"]))
	for seat in range(2):
		assert_str(_json(GameSerializer.serialize_player_state(gs.players[seat]))) \
				.is_equal(_json(snap["players"][seat]))
	# And it plays again from step 1.
	_next_to(3)
	await _play_super_x(1)
	assert_int(_step()).is_equal(4)


func test_completion_fires_on_the_goal_step() -> void:
	_start()
	_show_prompts()
	var completions: Array[int] = []
	_runner.completed.connect(func() -> void: completions.append(_step()))
	var diverged: Array[String] = []
	_runner.script_diverged.connect(func(reason: String) -> void: diverged.append(reason))
	await _play_turn_seven()
	while _step() < 9:
		_runner.next()
		await _frames()
	_runner.input.resolve_hand_discard(HUMAN, _runner.input.hand_indices_by_id(HUMAN, ["ESD01-016"]))
	await _frames()
	assert_int(_step()).is_equal(10)
	assert_array(completions).is_empty()
	# Past the last wait the game runs on; the played-out scripted seat is
	# held before its next main-phase action instead of diverging.
	await _runner.turn_manager.submit_action(CardEnums.ActionType.PASS)
	await _frames()
	assert_int(_runner.turn_manager.game_state.current_player_id).is_equal(SCRIPTED)
	assert_dict(_runner.input.held_moment()).is_equal({"moment": LessonPlayerInput.SCRIPTED_ACTION, "seat": SCRIPTED})

	assert_bool(_runner.next()).is_true()

	assert_int(_step()).is_equal(11)
	assert_array(completions).is_equal([11])
	assert_bool(_runner.is_complete()).is_true()
	assert_bool(_runner.can_next()).is_false()
	# The goal is the end: no game action is allowed any more.
	assert_bool(_runner.allows_main_action(CardEnums.ActionType.PASS, "")).is_false()
	assert_array(diverged).is_empty()


## `value` as canonical JSON (snapshot numbers parse as floats).
func _json(value: Variant) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(value)), "", true)


func test_a_different_answer_does_not_pass_the_action_step() -> void:
	_start()
	_show_prompts()
	await _play_turn_seven()
	while _step() < 9:
		_runner.next()
		await _frames()
	assert_bool(_runner.allows_answer({"choice": "choose_hand_discards", "cards": ["ESD02-012"]})).is_false()

	# The board refuses it; were it given anyway, the step would not pass.
	_runner.input.resolve_hand_discard(HUMAN, _runner.input.hand_indices_by_id(HUMAN, ["ESD02-012"]))
	await _frames()

	assert_int(_step()).is_equal(9)
