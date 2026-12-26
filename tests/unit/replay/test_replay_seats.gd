extends GdUnitTestSuite

## The replay viewer's seat questions from the replay alone (ReplaySeats;
## hunterdurbin/godzilla-sim-issue-tracker#346, part c of #235, spec Q252–Q255,
## Q259): the seat a replay opens from, the standings at a snapshot
## (counter points, the counter opponent's VS, isolation) and the save Play
## From Here builds.

const COUNTER := CardEnums.GamePhase.COUNTER
const MAIN := CardEnums.GamePhase.MAIN


func _players(seats: int, points: Array = []) -> Array:
	var out: Array = []
	for seat in range(seats):
		var ps := PlayerState.new(seat)
		if seat < points.size():
			ps.counter_points = int(points[seat])
		out.append(GameSerializer.serialize_player_state(ps))
	return out


func _snap(turn_seat: int, phase: int, counter_opponent: int, points: Array = [], seats: int = 4) -> Dictionary:
	return {
		"turn_number": 5, "current_player_id": turn_seat, "phase": phase, "sub_phase": 1,
		"is_boundary": true, "players": _players(seats, points), "log_lines": [],
		"counter_opponent_id": counter_opponent,
	}


func _at_replay(difficulties: Array[int], names: Array[String] = ["Ann", "Bot 1", "Bot 2", "Bot 3"]) -> ReplayData:
	var replay := ReplayData.new()
	replay.table = GameState.Table.ALL_TOGETHER
	replay.seat_count = difficulties.size()
	replay.player_names.assign(names.slice(0, difficulties.size()))
	replay.deck_names.assign(["A", "B", "C", "D"].slice(0, difficulties.size()))
	replay.bot_difficulties = difficulties
	replay.format = "rumble_west"
	replay.first_player_id = 2
	replay.game_seed = 77
	replay.snapshots.append(_snap(0, MAIN, -1, [], difficulties.size()))
	return replay


func _h2h_replay() -> ReplayData:
	var replay := ReplayData.new()
	replay.player_names = ["Ann", "Bob"] as Array[String]
	replay.deck_names = ["A", "B"] as Array[String]
	replay.first_player_id = 1
	replay.game_seed = 9
	replay.snapshots.append(_snap(1, MAIN, -1, [], 2))
	return replay


const HARD := BotConfig.Difficulty.HARD
const NO_BOT := LocalTableSetup.NO_BOT


func test_an_all_together_replay_opens_from_the_seat_no_bot_played() -> void:
	assert_int(ReplaySeats.recorder_seat(_at_replay([NO_BOT, HARD, HARD, HARD]))).is_equal(0)
	assert_int(ReplaySeats.recorder_seat(_at_replay([HARD, HARD, NO_BOT]))).is_equal(2)


func test_an_all_together_replay_opens_from_its_recorded_human_seat() -> void:
	var replay := _at_replay([HARD, HARD, HARD, HARD])
	replay.human_seat = 3
	assert_int(ReplaySeats.recorder_seat(replay)).is_equal(3)
	# Through a file: the key survives.
	var loaded := ReplayData.new()
	loaded.from_dict(JSON.parse_string(JSON.stringify(replay.to_dict())))
	assert_int(loaded.human_seat).is_equal(3)
	assert_int(ReplaySeats.recorder_seat(loaded)).is_equal(3)
	replay.human_seat = 9 # out of range: the fallback
	assert_int(ReplaySeats.recorder_seat(replay)).is_equal(0)


func test_a_head_to_head_replay_never_writes_a_human_seat() -> void:
	var replay := _h2h_replay()
	replay.human_seat = 1
	assert_bool(replay.to_dict().has("human_seat")).is_false()


func test_an_all_together_replay_with_no_human_seat_opens_from_seat_0() -> void:
	assert_int(ReplaySeats.recorder_seat(_at_replay([HARD, HARD, HARD]))).is_equal(0)
	var no_difficulties := _at_replay([HARD, HARD, HARD])
	no_difficulties.bot_difficulties = []
	assert_int(ReplaySeats.recorder_seat(no_difficulties)).is_equal(0)


func test_a_head_to_head_replay_opens_from_seat_0_with_two_seats() -> void:
	var replay := _h2h_replay()
	assert_int(ReplaySeats.recorder_seat(replay)).is_equal(0)
	assert_int(ReplaySeats.seat_count(replay)).is_equal(2)
	assert_array(ReplaySeats.standings(replay, replay.snapshots[0])).is_empty()


func test_seat_count_is_the_table_s_or_the_snapshot_s() -> void:
	assert_int(ReplaySeats.seat_count(_at_replay([NO_BOT, HARD, HARD]))).is_equal(3)
	var replay := _at_replay([NO_BOT, HARD, HARD])
	replay.seat_count = 2 # a file naming fewer seats than it snapshots
	replay.snapshots[0] = _snap(0, MAIN, -1, [], 4)
	assert_int(ReplaySeats.seat_count(replay)).is_equal(4)


func test_display_names_tell_a_clash_apart_whichever_seat_is_watched() -> void:
	var replay := _at_replay([NO_BOT, HARD, HARD], ["Ann", "Bot", "Bot"] as Array[String])
	assert_array(ReplaySeats.display_names(replay)).is_equal(["Ann", "Bot (2)", "Bot (3)"])
	assert_array(ReplaySeats.display_names(_h2h_replay())).is_equal(["Ann", "Bob"])


func test_standings_carry_points_turn_first_player_and_no_vs_outside_the_counter_choice() -> void:
	var replay := _at_replay([NO_BOT, HARD, HARD, HARD])
	var rows := ReplaySeats.standings(replay, _snap(1, MAIN, -1, [3, 0, 7, 1]))
	assert_int(rows.size()).is_equal(4)
	assert_array(rows.map(func(r: Dictionary) -> int: return r["points"])).is_equal([3, 0, 7, 1])
	assert_array(rows.map(func(r: Dictionary) -> bool: return r["turn"])).is_equal([false, true, false, false])
	assert_array(rows.map(func(r: Dictionary) -> bool: return r["first"])).is_equal([false, false, true, false])
	assert_array(rows.map(func(r: Dictionary) -> bool: return r["counter_opponent"])).is_equal([false, false, false, false])
	assert_array(rows.map(func(r: Dictionary) -> bool: return r["isolated"])).is_equal([false, false, false, false])
	assert_str(rows[1]["name"]).is_equal("Bot 1")


func test_a_counter_phase_tags_the_counter_opponent_and_isolates_the_rest() -> void:
	# AT-5.4.1, 5.4.2: seat 1's counter phase against seat 3.
	var replay := _at_replay([NO_BOT, HARD, HARD, HARD])
	var rows := ReplaySeats.standings(replay, _snap(1, COUNTER, 3))
	assert_array(rows.map(func(r: Dictionary) -> bool: return r["counter_opponent"])).is_equal([false, false, false, true])
	assert_array(rows.map(func(r: Dictionary) -> bool: return r["isolated"])).is_equal([true, false, true, false])


func test_a_counter_phase_snapshot_before_the_choice_isolates_no_one() -> void:
	# A non-boundary snapshot in the counter phase before the turn player
	# chose: counter_opponent_id -1.
	var replay := _at_replay([NO_BOT, HARD, HARD, HARD])
	var rows := ReplaySeats.standings(replay, _snap(1, COUNTER, -1))
	assert_array(rows.map(func(r: Dictionary) -> bool: return r["isolated"])).is_equal([false, false, false, false])
	assert_array(rows.map(func(r: Dictionary) -> bool: return r["counter_opponent"])).is_equal([false, false, false, false])


func test_a_snapshot_with_no_counter_opponent_key_isolates_no_one() -> void:
	var replay := _at_replay([NO_BOT, HARD, HARD])
	var snap := _snap(0, COUNTER, 2, [], 3)
	snap.erase("counter_opponent_id")
	assert_bool(ReplaySeats.is_isolated(replay, snap, 1)).is_false()


func test_play_from_here_at_head_to_head_is_the_solo_save_it_was() -> void:
	var replay := _h2h_replay()
	var snap := replay.snapshots[0]
	var data := ReplaySeats.play_from_here_save(replay, snap, 0)
	assert_str(data["mode"]).is_equal("solo")
	assert_int(int(data["current_player_id"])).is_equal(1)
	assert_int(int(data["current_phase"])).is_equal(MAIN)
	assert_int(int(data["current_sub_phase"])).is_equal(1)
	assert_int(int(data["first_player_id"])).is_equal(1)
	assert_int(int(data["game_seed"])).is_equal(9)
	assert_array(data["player_names"]).is_equal(["Ann", "Bob"])
	assert_bool(data.has("table")).is_false()
	assert_bool(data.has("human_seat")).is_false()
	assert_bool(GameSerializer.is_all_together_save(data)).is_false()
	assert_object(GameSerializer.local_table_from_save(data)).is_null()


func test_play_from_here_at_all_together_is_a_full_table_save_seating_you_in_the_watched_seat() -> void:
	var replay := _at_replay([NO_BOT, HARD, BotConfig.Difficulty.EASY, HARD])
	var snap := _snap(1, COUNTER, 3, [2, 4, 0, 1])
	var data := ReplaySeats.play_from_here_save(replay, snap, 2, BotConfig.Difficulty.NORMAL)
	assert_bool(GameSerializer.is_all_together_save(data)).is_true()
	assert_int(int(data["human_seat"])).is_equal(2)
	assert_str(data["mode"]).is_equal("solo_bot")
	assert_int(int(data["counter_opponent_id"])).is_equal(3)
	assert_str(data["format"]).is_equal("rumble_west")
	# You sit in seat 2: no bot there; the recorder's vacated seat a NORMAL bot.
	var normal := BotConfig.Difficulty.NORMAL
	assert_array(data["bot_difficulties"]).is_equal([normal, HARD, NO_BOT, HARD])
	assert_int((data["players"] as Array).size()).is_equal(4)
	assert_int(int(data["first_player_id"])).is_equal(2)
	assert_array(data["deck_names"]).is_equal(["A", "B", "C", "D"])
	# The save-table step reads it back as a four-seat table in its format.
	var setup := GameSerializer.local_table_from_save(data)
	assert_object(setup).is_not_null()
	assert_int(setup.seat_count()).is_equal(4)
	assert_str(setup.format).is_equal("rumble_west")
	assert_array(setup.difficulties).is_equal([normal, HARD, NO_BOT, HARD])
	assert_int(GameSerializer.human_seat_of_save(data)).is_equal(2)
	# A replay records no deck picks: the menu's selections stay.
	assert_array(GameSerializer.deck_picks_from_save(data)).is_empty()


func test_play_from_here_save_restores_the_counter_opponent_and_points() -> void:
	var replay := _at_replay([NO_BOT, HARD, HARD, HARD])
	var data := ReplaySeats.play_from_here_save(replay, _snap(1, COUNTER, 3, [2, 4, 0, 1]), 0)
	var tm := TurnManager.new()
	tm.player_input = ScriptedPlayerInput.new()
	tm.setup_from_save(data)
	assert_bool(tm.game_state.is_all_together()).is_true()
	assert_int(tm.game_state.seat_count()).is_equal(4)
	assert_int(tm.game_state.counter_opponent_id).is_equal(3)
	assert_int(tm.game_state.players[1].counter_points).is_equal(4)
	tm.teardown()
