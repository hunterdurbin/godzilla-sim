extends GdUnitTestSuite

## GameSession.save_data: the running match as a save, and nothing while a
## save would lose part of it (hunterdurbin/godzilla-sim-issue-tracker#411).
## TurnManager.can_save decides (tests/unit/core/test_turn_manager_can_save.gd).

const SessionTree := preload("res://tests/fixtures/session_tree.gd")

var _tree: SessionTree
var _session: GameSession
var _mode_before: NetworkManager.Mode


func before_test() -> void:
	_mode_before = NetworkManager.mode
	NetworkManager.mode = NetworkManager.Mode.SOLO
	_tree = SessionTree.new(self)
	_session = _tree.session


func after_test() -> void:
	_tree.board.free()
	NetworkManager.mode = _mode_before


## Seat 1's main phase of turn 3, awaiting an action.
func _start() -> TurnManager:
	var tm := _session.start_host_session(CardData, 0,
			{"turn_number": 3, "current_player_id": 1, "current_phase": CardEnums.GamePhase.MAIN, "current_sub_phase": 1},
			SessionConfig.new())
	tm.resume_game()
	return tm


func test_no_match_gives_no_save() -> void:
	assert_dict(_session.save_data()).is_empty()


func test_a_match_awaiting_an_action_gives_its_save() -> void:
	_start()
	_session.first_player_id = 1

	var data := _session.save_data()

	assert_int(int(data["turn_number"])).is_equal(3)
	assert_int(int(data["current_player_id"])).is_equal(1)
	assert_int(int(data["first_player_id"])).is_equal(1)
	assert_str(str(data["mode"])).is_equal("solo")
	assert_int((data["players"] as Array).size()).is_equal(2)


func test_a_lesson_board_saves_as_a_lesson() -> void:
	_start()
	NetworkManager.mode = NetworkManager.Mode.LESSON
	assert_str(str(_session.save_data()["mode"])).is_equal(GameSerializer.MODE_LESSON)


func test_an_open_effect_question_gives_no_save_until_it_is_answered() -> void:
	var tm := _start()
	var pin := _session.player_input
	pin.choice_requested.connect(func(_p: int, _o: Array[String], _t: String) -> void: pass)
	var body := func() -> void:
		await tm.effect_handler.select_choice(0, ["a", "b"] as Array[String], "?")
	tm.effect_handler.check_timing.run_effect(0, {"id": "X"}, body)

	assert_dict(_session.save_data()).is_empty()
	pin.resolve_choice(0, 0)
	assert_dict(_session.save_data()).is_not_empty()
