extends GdUnitTestSuite

## Table and seats (GLOSSARY: Table, Head-to-head, All Together, Previous
## player): GameState's N-seat helpers, the clockwise turn rotation, the
## All Together guard on get_opponent, and MatchFactory's seats and first
## player (hunterdurbin/godzilla-sim-issue-tracker#217;
## hunterdurbin/godzilla-sim-issue-tracker#211 rows 2, 4, 10, 15, 26).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")


func _ids(players: Array[PlayerState]) -> Array[int]:
	var ids: Array[int] = []
	for player in players:
		ids.append(player.player_id)
	return ids


# --- Head-to-head: unchanged ---

func test_a_new_game_state_seats_two_at_head_to_head() -> void:
	var state := GameState.new()
	assert_int(state.players.size()).is_equal(2)
	assert_int(state.seat_count()).is_equal(2)
	assert_int(state.table).is_equal(GameState.Table.HEAD_TO_HEAD)
	assert_bool(state.is_all_together()).is_false()
	assert_array(state.player_names).contains_exactly(["Player 1", "Player 2"])


func test_head_to_head_helpers_match_the_one_opponent() -> void:
	var state := GameState.new()
	for pid in range(2):
		assert_object(state.get_opponent(pid)).is_same(state.players[1 - pid])
		assert_int(state.previous_player(pid)).is_equal(1 - pid)
		assert_int(state.next_player(pid)).is_equal(1 - pid)
		assert_array(_ids(state.get_opponents(pid))).contains_exactly([1 - pid])
		assert_array(state.seat_order_from(pid)).contains_exactly([pid, 1 - pid])
	state.current_player_id = 1
	assert_object(state.get_opponent_of_current()).is_same(state.players[0])


func test_head_to_head_get_opponent_is_silent() -> void:
	var state := GameState.new()
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: state.get_opponent(0)).is_success()


# --- 3 and 4 seats ---

func test_three_seat_helpers_go_clockwise() -> void:
	var state := States.make_table(3)
	assert_int(state.table).is_equal(GameState.Table.ALL_TOGETHER)
	assert_int(state.seat_count()).is_equal(3)
	# Previous player = to your right (hunterdurbin/godzilla-sim-issue-tracker#211 row 10).
	assert_int(state.previous_player(0)).is_equal(2)
	assert_int(state.previous_player(1)).is_equal(0)
	assert_int(state.previous_player(2)).is_equal(1)
	assert_int(state.next_player(0)).is_equal(1)
	assert_int(state.next_player(2)).is_equal(0)
	assert_array(_ids(state.get_opponents(0))).contains_exactly([1, 2])
	assert_array(_ids(state.get_opponents(1))).contains_exactly([2, 0])
	assert_array(_ids(state.get_opponents(2))).contains_exactly([0, 1])
	assert_array(state.seat_order_from(2)).contains_exactly([2, 0, 1])


func test_four_seat_helpers_go_clockwise() -> void:
	var state := States.make_table(4)
	assert_int(state.seat_count()).is_equal(4)
	assert_array(state.player_names).contains_exactly(["Player 1", "Player 2", "Player 3", "Player 4"])
	for pid in range(4):
		assert_int(state.players[pid].player_id).is_equal(pid)
	assert_int(state.previous_player(0)).is_equal(3)
	assert_int(state.previous_player(1)).is_equal(0)
	assert_int(state.previous_player(3)).is_equal(2)
	assert_int(state.next_player(3)).is_equal(0)
	assert_array(_ids(state.get_opponents(0))).contains_exactly([1, 2, 3])
	assert_array(_ids(state.get_opponents(2))).contains_exactly([3, 0, 1])
	assert_array(_ids(state.get_opponents(3))).contains_exactly([0, 1, 2])
	assert_array(state.seat_order_from(1)).contains_exactly([1, 2, 3, 0])


func test_make_table_applies_per_seat_options() -> void:
	var state := States.make_table(4, {"current_player_id": 2, "p3": {"rage": 3, "monster_zone": 4}})
	assert_int(state.current_player_id).is_equal(2)
	assert_int(state.players[3].rage).is_equal(3)
	assert_int(state.players[3].monster_zone).is_equal(4)
	assert_int(state.players[1].monster_zone).is_equal(1)


func test_all_together_get_opponent_is_loud_and_returns_the_previous_player() -> void:
	var state := States.make_table(4)
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: state.get_opponent(1)) \
			.is_push_error(GameState.NO_SINGLE_OPPONENT_ERROR)
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: state.get_opponent_of_current()) \
			.is_push_error(GameState.NO_SINGLE_OPPONENT_ERROR)
	# The fallback (asserted outside the error monitor, which swallows the result).
	var fallback: Array[PlayerState] = []
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: fallback.append(state.get_opponent(1))) \
			.is_push_error(GameState.NO_SINGLE_OPPONENT_ERROR)
	assert_object(fallback[0]).is_same(state.players[0])


# --- Turn rotation ---

func _turn_order(state: GameState, turns: int) -> Array[int]:
	var input := ScriptedPlayerInput.new()
	var tm := States.make_turn_manager(state, input)
	var order: Array[int] = []
	tm.turn_started.connect(func(pid: int) -> void: order.append(pid))
	tm.start_game(0)
	for i in range(turns - 1):
		await tm.submit_action(CardEnums.ActionType.PASS)
	tm.teardown()
	return order


func _deck() -> Array:
	var deck: Array = []
	for i in range(20):
		deck.append(Cards.battle(1, 5000, "DECK-%d" % i))
	return deck


func test_four_seat_turns_rotate_clockwise() -> void:
	var opts := {"turn_number": 0}
	for pid in range(4):
		opts["p%d" % pid] = {"main_deck": _deck()}
	var order := await _turn_order(States.make_table(4, opts), 5)
	assert_array(order).contains_exactly([0, 1, 2, 3, 0])


func test_head_to_head_turns_alternate() -> void:
	var state := States.make_state({"turn_number": 0, "p0": {"main_deck": _deck()}, "p1": {"main_deck": _deck()}})
	var order := await _turn_order(state, 3)
	assert_array(order).contains_exactly([0, 1, 0])


# --- MatchFactory ---

func _factory_match(table: GameState.Table, seats: int) -> TurnManager:
	var config := SessionConfig.new()
	config.table = table
	config.seat_count = seats
	var tm := TurnManager.new()
	tm.player_input = ScriptedPlayerInput.new()
	MatchFactory.setup(tm, CardData, config)
	return tm


func test_match_factory_builds_every_seat() -> void:
	var tm := _factory_match(GameState.Table.ALL_TOGETHER, 4)
	var state := tm.game_state
	assert_int(state.players.size()).is_equal(4)
	assert_int(state.table).is_equal(GameState.Table.ALL_TOGETHER)
	for pid in range(4):
		assert_int(state.players[pid].hand.size()).is_equal(5)
		assert_bool(state.players[pid].current_monster.is_empty()).is_false()
		assert_str(state.player_names[pid]).is_equal("Player %d" % (pid + 1))
	tm.teardown()


func test_match_factory_picks_a_seeded_random_first_player_at_all_together() -> void:
	var picks: Array[int] = []
	for game_seed in range(12):
		seed(game_seed)
		var tm := _factory_match(GameState.Table.ALL_TOGETHER, 4)
		picks.append(tm.first_player_id)
		tm.teardown()
		# The match's seeded RNG decides it: the same seed, the same seat.
		seed(game_seed)
		var again := _factory_match(GameState.Table.ALL_TOGETHER, 4)
		assert_int(again.first_player_id).is_equal(tm.first_player_id)
		again.teardown()
	for pick in picks:
		assert_int(pick).is_between(0, 3)
	# Not always the same seat across seeds.
	assert_bool(picks.any(func(p: int) -> bool: return p != picks[0])).is_true()


func test_match_factory_leaves_head_to_head_first_player_to_the_session() -> void:
	var tm := _factory_match(GameState.Table.HEAD_TO_HEAD, 2)
	assert_int(tm.game_state.players.size()).is_equal(2)
	assert_int(tm.first_player_id).is_equal(0)
	tm.teardown()


# --- The most advanced player ---

func test_most_advanced_is_the_highest_monster_zone_in_the_given_order() -> void:
	var state := States.make_table(4, {"p1": {"monster_zone": 5}, "p2": {"monster_zone": 3},
		"p3": {"monster_zone": 5}})
	assert_int(state.most_advanced_zone(state.get_opponents(0))).is_equal(5)
	assert_array(_ids(state.most_advanced(state.get_opponents(0)))).contains_exactly([1, 3])
	assert_array(_ids(state.most_advanced(state.get_opponents(2)))).contains_exactly([3, 1])
	assert_int(state.most_advanced_zone([] as Array[PlayerState])).is_equal(0)
	assert_array(state.most_advanced([] as Array[PlayerState])).is_empty()


func test_closest_to_winning_is_furthest_then_counter_points_then_order() -> void:
	var state := States.make_table(4, {"p1": {"monster_zone": 5}, "p2": {"monster_zone": 3},
		"p3": {"monster_zone": 5}})
	assert_int(state.closest_to_winning([1, 2, 3] as Array[int])).is_equal(1)
	assert_int(state.closest_to_winning([3, 2, 1] as Array[int])).is_equal(3)
	state.players[2].counter_points = 9  # counter points only break a zone tie
	state.players[3].counter_points = 4
	assert_int(state.closest_to_winning([1, 2, 3] as Array[int])).is_equal(3)
	assert_int(state.closest_to_winning([] as Array[int])).is_equal(-1)


# --- Adjacent zones across the zone 8 pair (4.4.5.2) ---

func test_zone_8_adjacency_crosses_to_the_opponent_at_head_to_head() -> void:
	for pid in range(2):
		assert_array(CardEffect.get_adjacent_zone_refs(pid, 7, [1 - pid] as Array[int])).contains(
				[Vector2i(1 - pid, 7)] as Array[Vector2i])
