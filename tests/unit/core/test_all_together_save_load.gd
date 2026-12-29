extends GdUnitTestSuite

## Save/load at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#268, #272 folded in): a save
## keeps every seat, the table, each seat's counter points and the counter
## opponent, so a load resumes the same table; a Head-to-head save written
## before these keys loads as Head-to-head; a save taken in the counter phase
## after the turn player chose among a tie resumes against that choice, with
## no second prompt (AT-5.4.1).
##
## The serializer resolves cards by id through CardData, so the cards are
## real vanilla ones (tests/README.md § Fixture policy, save/load suites):
## ESD01-001 (rank 1 monster, threat 6000), ESD02-013 (battle, 13000 CP).

const Real := preload("res://tests/fixtures/real_cards.gd")

const MONSTER := "ESD01-001"
const BATTLE := "ESD02-013"


## A 4-seat All Together state: every seat a rank-1 monster and a main deck.
func _at_state(zones: Array[int]) -> GameState:
	var state := GameState.new(4, GameState.Table.ALL_TOGETHER)
	state.turn_number = 7
	for pid in range(4):
		var p := state.players[pid]
		p.current_monster = Real.instance(MONSTER, pid)
		p.monster_zone = zones[pid]
		for i in range(6):
			p.main_deck.append(Real.instance(BATTLE, 100 * pid + i))
		state.player_names[pid] = "Seat %d" % pid
	return state


## The save as a file holds it: through JSON, where ints come back floats.
func _through_json(save: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(save, "\t"))


func _load(save: Dictionary, input: PlayerInput = null) -> TurnManager:
	var tm := TurnManager.new()
	tm.player_input = input if input else ScriptedPlayerInput.new()
	tm.setup_from_save(save)
	return tm


func _deck_names(names: Array) -> Array[String]:
	var out: Array[String] = []
	for n in names:
		out.append(str(n))
	return out


func test_a_four_seat_save_round_trips_table_seats_counter_points_and_counter_opponent() -> void:
	var state := _at_state([3, 5, 2, 6])
	state.current_player_id = 3
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.current_sub_phase = 1
	state.counter_opponent_id = 1
	state.players[0].counter_points = 2
	state.players[2].counter_points = 7
	state.players[3].counter_points = 4
	state.players[2].hand.append(Real.instance(BATTLE, 900))

	var save := _through_json(GameSerializer.serialize_game_state(
			state, 1, "solo_bot", "HARD", _deck_names(["A", "B", "C", "D"])))
	var tm := _load(save)
	var restored := tm.game_state

	assert_int(restored.table).is_equal(GameState.Table.ALL_TOGETHER)
	assert_bool(restored.is_all_together()).is_true()
	assert_int(restored.seat_count()).is_equal(4)
	assert_int(restored.current_player_id).is_equal(3)
	assert_int(restored.current_phase).is_equal(CardEnums.GamePhase.COUNTER)
	assert_int(restored.current_sub_phase).is_equal(1)
	assert_int(restored.counter_opponent_id).is_equal(1)
	assert_array(Array(restored.player_names)).contains_exactly(["Seat 0", "Seat 1", "Seat 2", "Seat 3"])
	var cp: Array[int] = []
	var zones: Array[int] = []
	for pid in range(4):
		var p := restored.players[pid]
		assert_int(p.player_id).is_equal(pid)
		assert_str(str(p.current_monster.get("id"))).is_equal("%s_T_%d" % [MONSTER, pid])
		assert_int(p.main_deck.size()).is_equal(6)
		cp.append(p.counter_points)
		zones.append(p.monster_zone)
	assert_array(cp).contains_exactly([2, 0, 7, 4])
	assert_array(zones).contains_exactly([3, 5, 2, 6])
	assert_int(restored.players[2].hand.size()).is_equal(1)
	assert_array(save["deck_names"]).contains_exactly(["A", "B", "C", "D"])
	tm.teardown()


func test_a_save_outside_the_counter_phase_keeps_no_counter_opponent() -> void:
	var state := _at_state([1, 1, 1, 1])
	state.current_phase = CardEnums.GamePhase.MAIN
	var tm := _load(_through_json(GameSerializer.serialize_game_state(
			state, 0, "solo", "", _deck_names(["A", "B", "C", "D"]))))
	assert_int(tm.game_state.counter_opponent_id).is_equal(-1)
	tm.teardown()


func test_an_old_head_to_head_save_without_the_new_keys_loads_as_head_to_head() -> void:
	var state := GameState.new()
	state.turn_number = 3
	state.current_player_id = 1
	state.current_phase = CardEnums.GamePhase.MAIN
	for pid in range(2):
		state.players[pid].current_monster = Real.instance(MONSTER, pid)
		state.players[pid].monster_zone = 2 + pid
	var save := _through_json(GameSerializer.serialize_game_state(
			state, 0, "solo", "", _deck_names(["A", "B"])))
	# A save written before #268: none of the keys it added.
	save.erase("table")
	save.erase("counter_opponent_id")
	for player_data: Dictionary in save["players"]:
		player_data.erase("counter_points")

	var tm := _load(save)
	var restored := tm.game_state

	assert_int(restored.table).is_equal(GameState.Table.HEAD_TO_HEAD)
	assert_bool(restored.is_all_together()).is_false()
	assert_int(restored.seat_count()).is_equal(2)
	assert_int(restored.counter_opponent_id).is_equal(-1)
	assert_int(restored.current_player_id).is_equal(1)
	for pid in range(2):
		assert_int(restored.players[pid].counter_points).is_equal(0)
		assert_int(restored.players[pid].monster_zone).is_equal(2 + pid)
	tm.teardown()


func test_a_head_to_head_save_is_written_as_before_and_loads_as_head_to_head() -> void:
	var state := GameState.new()
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 1
	for pid in range(2):
		state.players[pid].current_monster = Real.instance(MONSTER, pid)
	var save := GameSerializer.serialize_game_state(state, 0, "solo", "", _deck_names(["A", "B"]))
	# None of #268's keys: a Head-to-head save is the save written before it.
	assert_bool(save.has("table")).is_false()
	assert_bool(save.has("counter_opponent_id")).is_false()
	for player_data: Dictionary in save["players"]:
		assert_bool(player_data.has("counter_points")).is_false()
	var tm := _load(_through_json(save))
	assert_int(tm.game_state.table).is_equal(GameState.Table.HEAD_TO_HEAD)
	assert_int(tm.game_state.seat_count()).is_equal(2)
	# Resuming re-picks the Head-to-head counter opponent, as it always has.
	assert_int(tm.game_state.counter_opponent_id).is_equal(-1)
	tm.teardown()


func test_resuming_a_counter_check_save_counters_the_chosen_tied_opponent_without_a_prompt() -> void:
	# p2's turn; p3 and p0 tie as the most advanced opponents (zone 6), p1 is
	# behind (zone 2). The turn player chose p0 (AT-5.4.1), then the game was
	# saved at the counter check (counter sub-phase 1).
	var state := _at_state([6, 2, 1, 6])
	state.current_player_id = 2
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.current_sub_phase = 1
	state.players[2].push_zone_card(4, Real.instance(BATTLE, 999))
	assert_array(state.counter_opponent_candidates(2)).contains_exactly([3, 0])
	state.counter_opponent_id = 0
	var save := _through_json(GameSerializer.serialize_game_state(
			state, 0, "solo", "", _deck_names(["A", "B", "C", "D"])))

	var input := ScriptedPlayerInput.new()
	var tm := _load(save, input)
	var chosen: Array = []
	tm.events.counter_opponent_chosen.connect(func(turn_pid: int, opponent_id: int) -> void:
		chosen.append([turn_pid, opponent_id]))
	var scored: Array = []
	tm.events.counter_points_scored.connect(func(pid: int, points: int, total: int) -> void:
		scored.append([pid, points, total]))

	await tm.resume_game()

	assert_int(input.count_calls("choose_opponent")).is_equal(0)
	assert_array(chosen).is_empty()
	# The counter hit p0 (its rank-1 monster: 1 point to p2), not p3.
	assert_array(scored).contains_exactly([[2, 1, 1]])
	assert_int(tm.game_state.players[0].monster_zone).is_equal(5)  # 6 -> 5 (5.15.1.1)
	assert_int(tm.game_state.players[3].monster_zone).is_equal(6)
	tm.teardown()


# --- The table the load seats (review F1-F5) ---

## The session a local All Together table leaves: mixed bot difficulties
## and a format.
func _at_config() -> SessionConfig:
	var cfg := SessionConfig.new()
	cfg.table = GameState.Table.ALL_TOGETHER
	cfg.seat_count = 4
	cfg.format = "rumble_east"
	cfg.bot_difficulties = [LocalTableSetup.NO_BOT, BotConfig.Difficulty.HARD,
			BotConfig.Difficulty.EASY, BotConfig.Difficulty.NORMAL] as Array[int]
	return cfg


func test_an_all_together_save_keeps_the_bot_difficulties_and_format() -> void:
	var state := _at_state([1, 1, 1, 1])
	var save := _through_json(GameSerializer.serialize_game_state(
			state, 0, "solo_bot", "HARD", _deck_names(["A", "B", "C", "D"]), 0, _at_config()))

	var table := GameSerializer.local_table_from_save(save)

	assert_object(table).is_not_null()
	assert_array(Array(table.difficulties)).contains_exactly([LocalTableSetup.NO_BOT,
			BotConfig.Difficulty.HARD, BotConfig.Difficulty.EASY, BotConfig.Difficulty.NORMAL])
	assert_int(typeof(table.difficulties[1])).is_equal(TYPE_INT)
	assert_str(table.format).is_equal("rumble_east")
	assert_int(table.seat_count()).is_equal(4)


func test_an_all_together_save_without_difficulties_seats_one_per_saved_player() -> void:
	# The F4 board editor's save carries no per-seat difficulties: every seat
	# but the human's takes the session's bot config.
	var state := _at_state([1, 1, 1, 1])
	var save := _through_json(GameSerializer.serialize_game_state(
			state, 0, "solo_bot", "", _deck_names(["A", "B", "C", "D"])))
	var table := GameSerializer.local_table_from_save(save)
	assert_int(table.seat_count()).is_equal(4)
	assert_array(Array(table.difficulties)).contains_exactly([LocalTableSetup.NO_BOT,
			LocalTableSetup.NO_BOT, LocalTableSetup.NO_BOT, LocalTableSetup.NO_BOT])


func test_a_head_to_head_save_keeps_no_table_setup_even_with_a_config() -> void:
	var state := GameState.new()
	for pid in range(2):
		state.players[pid].current_monster = Real.instance(MONSTER, pid)
	var cfg := SessionConfig.new()
	cfg.format = "rumble_east"
	cfg.bot_difficulties = [LocalTableSetup.NO_BOT, BotConfig.Difficulty.HARD] as Array[int]
	var save := GameSerializer.serialize_game_state(state, 0, "solo_bot", "HARD", _deck_names(["A", "B"]), 0, cfg)
	assert_bool(save.has("bot_difficulties")).is_false()
	assert_bool(save.has("format")).is_false()
	assert_object(GameSerializer.local_table_from_save(_through_json(save))).is_null()


func test_save_metadata_names_every_seat_and_the_table() -> void:
	var state := _at_state([1, 1, 1, 1])
	var meta := GameSerializer.save_metadata(_through_json(GameSerializer.serialize_game_state(
			state, 0, "solo_bot", "", _deck_names(["A", "B", "", "D"]), 0, _at_config())))
	assert_int(int(meta["table"])).is_equal(GameState.Table.ALL_TOGETHER)
	assert_int(int(meta["seat_count"])).is_equal(4)
	assert_array(meta["player_names"]).contains_exactly(["Seat 0", "Seat 1", "Seat 2", "Seat 3"])
	assert_array(meta["deck_names"]).contains_exactly(["A", "B", "", "D"])


func test_save_metadata_of_an_old_head_to_head_save() -> void:
	var meta := GameSerializer.save_metadata({"player_names": ["P1"], "players": [{}, {}]})
	assert_int(int(meta["table"])).is_equal(GameState.Table.HEAD_TO_HEAD)
	assert_int(int(meta["seat_count"])).is_equal(2)
	assert_array(meta["player_names"]).contains_exactly(["P1", "?"])
	assert_array(meta["deck_names"]).contains_exactly(["", ""])


## JSON reads the turn back as a float; the save lists print it as is
## (hunterdurbin/godzilla-sim-issue-tracker#354).
func test_save_metadata_reads_the_turn_as_an_int() -> void:
	var meta := GameSerializer.save_metadata(_through_json({"turn_number": 5}))
	assert_str(str(meta["turn_number"])).is_equal("5")


func test_seats_line_joins_every_seat() -> void:
	assert_str(GameSerializer.seats_line(["A", "B"])).is_equal("A vs B")
	assert_str(GameSerializer.seats_line(["A", "", "C", "D"])).is_equal("A vs  vs C vs D")
	assert_str(GameSerializer.seats_line(["", "", ""])).is_equal("")


func test_a_kaiju_snapshot_of_an_all_together_table_is_an_error() -> void:
	# KAIJU plays Head-to-head only (BotConfig.difficulty_at_table): its
	# rollout snapshot keeps seats 0 and 1.
	var state := _at_state([1, 1, 1, 1])
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: KaijuRollout.snapshot(state)) \
			.is_push_error("[KaijuRollout] snapshot of a 4-seat table: KAIJU rolls out Head-to-head only, seats 0 and 1.")


## The human's seat (hunterdurbin/godzilla-sim-issue-tracker#346, Q292): an
## All Together save names it, and a load seats the human there with every
## other seat a bot; a save before the key seats the first seat no bot
## played, else seat 0. A Head-to-head save never carries it.
func test_an_all_together_save_round_trips_a_human_seat_other_than_0() -> void:
	var cfg := _at_config()
	cfg.bot_difficulties = [BotConfig.Difficulty.HARD, BotConfig.Difficulty.HARD,
			LocalTableSetup.NO_BOT, BotConfig.Difficulty.EASY] as Array[int]
	var save := _through_json(GameSerializer.serialize_game_state(
			_at_state([1, 1, 1, 1]), 0, "solo_bot", "", _deck_names(["A", "B", "C", "D"]), 0, cfg, 2))
	assert_int(int(save["human_seat"])).is_equal(2)
	assert_int(GameSerializer.human_seat_of_save(save)).is_equal(2)
	assert_int(int(GameSerializer.save_metadata(save)["human_seat"])).is_equal(2)
	var setup := GameSerializer.local_table_from_save(save)
	assert_array(setup.difficulties).is_equal([BotConfig.Difficulty.HARD, BotConfig.Difficulty.HARD,
			LocalTableSetup.NO_BOT, BotConfig.Difficulty.EASY])


func test_the_saved_human_seat_wins_over_the_difficulties() -> void:
	var save := _through_json(GameSerializer.serialize_game_state(
			_at_state([1, 1, 1, 1]), 0, "solo_bot", "", _deck_names(["A", "B", "C", "D"]), 0, _at_config(), 3))
	assert_int(GameSerializer.human_seat_of_save(save)).is_equal(3)
	assert_int(GameSerializer.local_table_from_save(save).difficulties[3]).is_equal(LocalTableSetup.NO_BOT)


func test_a_save_before_the_human_seat_seats_the_first_seat_no_bot_played_else_0() -> void:
	var save := _through_json(GameSerializer.serialize_game_state(
			_at_state([1, 1, 1, 1]), 0, "solo_bot", "", _deck_names(["A", "B", "C", "D"]), 0, _at_config()))
	assert_bool(save.has("human_seat")).is_false()
	assert_int(GameSerializer.human_seat_of_save(save)).is_equal(0)
	save["bot_difficulties"] = [2.0, 2.0, -1.0, 2.0]
	assert_int(GameSerializer.human_seat_of_save(save)).is_equal(2)
	save["bot_difficulties"] = [2.0, 2.0, 2.0, 2.0]
	assert_int(GameSerializer.human_seat_of_save(save)).is_equal(LocalTableSetup.HUMAN_SEAT)
	assert_int(GameSerializer.local_table_from_save(save).difficulties[0]).is_equal(LocalTableSetup.NO_BOT)


func test_a_head_to_head_save_carries_no_human_seat() -> void:
	var state := GameState.new(2, GameState.Table.HEAD_TO_HEAD)
	var save := GameSerializer.serialize_game_state(state, 0, "solo", "", _deck_names(["A", "B"]), 0, null, 1)
	assert_bool(save.has("human_seat")).is_false()
	assert_int(GameSerializer.human_seat_of_save(save)).is_equal(LocalTableSetup.HUMAN_SEAT)
