extends GdUnitTestSuite

## The end of an All Together match (hunterdurbin/godzilla-sim-issue-tracker#227;
## hunterdurbin/godzilla-sim-issue-tracker#211 row 18, AT-3.3), beside its
## Head-to-head original:
##   one winner, nobody eliminated: the first win condition met ends the
##     match and every later one is ignored;
##   simultaneous wins go to the first player clockwise from the turn player
##     (changes 1.2.1);
##   a card that makes a player lose the game makes the turn player the one
##     winner (EBP03-013's ruling), one that makes a player win names them
##     (EBP04-089);
##   a concession abandons the match: it ends with no winner (GLOSSARY:
##     Abandoned match). At Head-to-head the opponent still wins (1.2.3).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const INVASION := "STR_LOG_REASON_INVASION_VICTORY"


func _deck(count: int, prefix: String) -> Array:
	var deck: Array = []
	for i in range(count):
		deck.append(Cards.battle(1, 5000, "%s%d" % [prefix, i]))
	return deck


## A fresh 4-seat table about to start p0's turn, every seat with a main deck.
func _flow_table(extra: Dictionary = {}) -> GameState:
	var opts := {"turn_number": 0}
	for pid in range(4):
		opts["p%d" % pid] = {"main_deck": _deck(12, "P%d-" % pid)}
	for key: String in extra:
		(opts[key] as Dictionary).merge(extra[key], true)
	return States.make_table(4, opts)


func _endings(tm: TurnManager) -> Array:
	var endings: Array = []
	tm.game_ended.connect(func(winner_id: int, reason: String) -> void: endings.append([winner_id, reason]))
	return endings


func _hand_index(player: PlayerState, id: String) -> int:
	for i in range(player.hand.size()):
		if str(player.hand[i].get("id", "")) == id:
			return i
	return -1


# --- Each win reason at 4 seats ---

func test_invasion_victory_ends_the_match_with_one_winner() -> void:
	var state := _flow_table({"p0": {"monster_zone": 8, "hand": [Cards.battle(1, 5000, "INV", [], 1)]}})
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	var endings := _endings(tm)
	tm.start_game(0)

	await tm.submit_action(CardEnums.ActionType.INVADE, {"hand_index": _hand_index(state.players[0], "INV")})

	assert_array(endings).contains_exactly([[0, INVASION]])
	assert_bool(tm.is_game_over).is_true()
	assert_int(tm.flow_state).is_equal(TurnManager.FlowState.GAME_OVER)
	tm.teardown()


func test_counter_point_victory_ends_the_match_with_one_winner() -> void:
	var state := States.make_table(4, {
		"p0": {"monster_zone": 2, "zone_cards": {0: Cards.battle(1, 9000)}},
		"p2": {
			"current_monster": Cards.monster(2, 5000, [CardEnums.CardTrait.GODZILLA], "P2-MON"),
			"monster_zone": 7,
			"monster_deck": Cards.monster_line(),
		},
	})
	state.players[0].counter_points = 8
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 2
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	var endings := _endings(tm)

	await tm.action_handler.resolve_counter(state)

	assert_array(endings).contains_exactly([[0, CounterResolver.REASON_COUNTER_POINT_VICTORY]])
	assert_bool(tm.is_game_over).is_true()
	tm.teardown()


func test_a_card_loss_makes_the_turn_player_the_one_winner() -> void:
	# EBP03-013: p2 loses on p1's turn, so p1 wins; nobody else is eliminated.
	var state := States.make_table(4, {"current_player_id": 1})
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	var endings := _endings(tm)

	tm.effect_handler.lose_game(2, "STR_LOG_REASON_NO_STRATEGIES")

	assert_array(endings).contains_exactly([[1, "STR_LOG_REASON_NO_STRATEGIES"]])
	tm.teardown()


func test_a_card_win_names_its_player() -> void:
	# EBP04-089 Inherited Life: the 30th card makes its owner the one winner.
	var state := States.make_table(4, {"current_player_id": 1})
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	var endings := _endings(tm)

	tm.effect_handler.win_game(3, "STR_LOG_REASON_INHERITED_LIFE")

	assert_array(endings).contains_exactly([[3, "STR_LOG_REASON_INHERITED_LIFE"]])
	tm.teardown()


func test_the_first_win_ends_the_match_and_later_wins_do_not_count() -> void:
	var state := States.make_table(4)
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	var endings := _endings(tm)

	tm.effect_handler.win_game(2, "STR_LOG_REASON_INHERITED_LIFE")
	state.game_over.emit(0, INVASION)
	tm.concede(1)

	assert_array(endings).contains_exactly([[2, "STR_LOG_REASON_INHERITED_LIFE"]])
	tm.teardown()


# --- Who wins a loss (RulesEngine.winner_when_player_loses) ---

func test_a_loss_is_won_by_the_turn_player_or_the_next_player_clockwise() -> void:
	for seats in [3, 4]:
		var state := States.make_table(seats, {"current_player_id": 1})
		assert_int(RulesEngine.winner_when_player_loses(state, 0)).is_equal(1)
		assert_int(RulesEngine.winner_when_player_loses(state, seats - 1)).is_equal(1)
		# The turn player itself loses: the first player clockwise from it.
		assert_int(RulesEngine.winner_when_player_loses(state, 1)).is_equal(2)


func test_head_to_head_a_loss_is_won_by_the_opponent() -> void:
	for turn_player in [0, 1]:
		var state := States.make_state({"current_player_id": turn_player})
		assert_int(RulesEngine.winner_when_player_loses(state, 0)).is_equal(1)
		assert_int(RulesEngine.winner_when_player_loses(state, 1)).is_equal(0)


# --- Simultaneous wins: clockwise from the turn player ---

## A table where every seat in `winners` stands in zone 9 and no zone 8 holds a
## battle card, so each meets the invasion win condition at once.
func _simultaneous(seats: int, turn_player: int, winners: Array) -> GameState:
	var state := States.make_table(seats, {"current_player_id": turn_player})
	for pid: int in winners:
		state.players[pid].monster_zone = 9
	return state


func test_simultaneous_wins_go_to_the_first_player_clockwise_from_the_turn_player() -> void:
	# [turn player, the seats that win at once, the winner]
	var cases := [
		[2, [1, 3], 3],
		[0, [1, 3], 1],
		[3, [1, 3], 3],
		[1, [1, 3], 1],
		[2, [0, 1], 0],
		[3, [0, 1, 2], 0],
	]
	for c: Array in cases:
		var state := _simultaneous(4, c[0], c[1])
		assert_int(States.make_rules(state).check_win_condition(state)) \
				.override_failure_message("turn player %d, winners %s" % [c[0], str(c[1])]) \
				.is_equal(c[2])


func test_simultaneous_wins_at_three_seats() -> void:
	var state := _simultaneous(3, 2, [0, 1])
	assert_int(States.make_rules(state).check_win_condition(state)).is_equal(0)
	state.current_player_id = 1
	assert_int(States.make_rules(state).check_win_condition(state)).is_equal(1)


func test_head_to_head_win_check_keeps_its_seat_order() -> void:
	var state := States.make_state({"current_player_id": 1})
	state.players[0].monster_zone = 9
	state.players[1].monster_zone = 9
	assert_int(States.make_rules(state).check_win_condition(state)).is_equal(0)


# --- Conceding ---

func test_a_concession_abandons_the_match_with_no_winner() -> void:
	var state := States.make_table(4, {"current_player_id": 1})
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	var endings := _endings(tm)
	var logged: Array[Dictionary] = []
	tm.log_message.connect(func(token: Dictionary) -> void: logged.append(token))

	tm.concede(2)

	assert_array(endings).contains_exactly([[TurnManager.NO_WINNER, GameLog.concede_reason_key(2)]])
	assert_bool(tm.is_game_over).is_true()
	assert_int(tm.flow_state).is_equal(TurnManager.FlowState.GAME_OVER)
	assert_int(logged.size()).is_equal(1)
	if logged.size() == 1:
		assert_str(str(logged[0].get("type"))).is_equal("game_over")
		assert_int(int(logged[0].get("winner_id"))).is_equal(TurnManager.NO_WINNER)
	# Nothing after it counts.
	tm.effect_handler.win_game(1, INVASION)
	assert_int(endings.size()).is_equal(1)
	tm.teardown()


func test_the_abandoned_match_log_line_names_the_conceder() -> void:
	var names := GameLog.player_names.duplicate()
	GameLog.player_names.assign(["Ann", "Bo", "Cy", "Di"])
	var line := GameLog.render_plain(GameLog.game_over(TurnManager.NO_WINNER, GameLog.concede_reason_key(2)))
	GameLog.player_names.assign(names)
	assert_str(line).contains("Cy")
	assert_str(line).not_contains("{")


func test_head_to_head_concession_is_won_by_the_opponent() -> void:
	for loser in [0, 1]:
		var state := States.make_state()
		var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
		var endings := _endings(tm)

		tm.concede(loser)

		assert_array(endings).contains_exactly([[1 - loser, GameLog.concede_reason_key(loser)]])
		tm.teardown()
