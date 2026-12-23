extends GdUnitTestSuite

## The HARD bot at an All Together table
## (hunterdurbin/godzilla-sim-issue-tracker#228;
## hunterdurbin/godzilla-sim-issue-tracker#211 row 20): its primary opponent
## is the one closest to winning, PICK_ANY target picks score cards across the
## pool, choose_opponent names the player closest to winning, and KAIJU plays
## as HARD. Head-to-head, the primary opponent is the opponent.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")


func _make_bot(state: GameState, seat: int = 0, config: BotConfig = null) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = config if config else BotConfig.hard()
	bot.config.action_delay = 0.0
	bot.bot_player_id = seat
	bot.game_state = state
	var session := States.make_session(state)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	return bot


# --- Primary opponent ---

func test_primary_opponent_is_the_most_advanced_opponent() -> void:
	var state := States.make_table(4, {"p1": {"monster_zone": 3}, "p2": {"monster_zone": 5}, "p3": {"monster_zone": 2}})
	assert_int(_make_bot(state).primary_opponent().player_id).is_equal(2)


func test_primary_opponent_tie_goes_to_the_most_counter_points() -> void:
	var state := States.make_table(4, {"p1": {"monster_zone": 5}, "p2": {"monster_zone": 5}, "p3": {"monster_zone": 5}})
	state.players[3].counter_points = 6
	state.players[2].counter_points = 2
	var bot := _make_bot(state)
	assert_int(bot.primary_opponent().player_id).is_equal(3)
	# The zone comes first: counter points only break a zone tie.
	state.players[1].monster_zone = 6
	assert_int(bot.primary_opponent().player_id).is_equal(1)


func test_primary_opponent_of_any_seat_excludes_the_bot() -> void:
	var state := States.make_table(4, {"p0": {"monster_zone": 7}, "p1": {"monster_zone": 2}, "p3": {"monster_zone": 4}})
	var bot := _make_bot(state, 2)
	assert_int(bot.primary_opponent().player_id).is_equal(0)
	assert_int(bot.primary_opponent(0).player_id).is_equal(3)


func test_primary_opponent_in_a_counter_phase_is_the_counter_opponent() -> void:
	# The isolated players drop out of get_opponents (AT-5.4.2).
	var state := States.make_table(4, {"p1": {"monster_zone": 6}, "p2": {"monster_zone": 3}})
	state.counter_opponent_id = 2
	state.current_phase = CardEnums.GamePhase.COUNTER
	assert_int(_make_bot(state).primary_opponent().player_id).is_equal(2)


func test_head_to_head_primary_opponent_is_the_opponent() -> void:
	var state := States.make_state({"p0": {"monster_zone": 2}, "p1": {"monster_zone": 6}})
	assert_int(_make_bot(state, 1).primary_opponent().player_id).is_equal(0)
	assert_int(_make_bot(state, 0).primary_opponent().player_id).is_equal(1)
	assert_int(_make_bot(state, 1).invasion_defender().player_id).is_equal(0)


func test_invasion_defender_is_the_previous_player() -> void:
	# AT-3.1.2: only the previous player's zone 8 blocks the invasion victory.
	var state := States.make_table(4, {"p2": {"monster_zone": 7}})
	assert_int(_make_bot(state, 1).invasion_defender().player_id).is_equal(0)
	assert_int(_make_bot(state, 0).invasion_defender().player_id).is_equal(3)


# --- Target picks across the pool ---

func test_target_pick_takes_the_board_with_the_best_target() -> void:
	# p1 is closer to winning, but p3 holds the most valuable card.
	var state := States.make_table(4, {
		"p1": {"monster_zone": 6, "zone_cards": {2: Cards.battle(2, 1000, "P1-WEAK")}},
		"p2": {"monster_zone": 2, "zone_cards": {3: Cards.battle(3, 3000, "P2-MID")}},
		"p3": {"monster_zone": 3, "zone_cards": {4: Cards.battle(4, 7000, "P3-BIG")}},
	})
	var bot := _make_bot(state)
	assert_int(bot.pick_target_board([1, 2, 3] as Array[int])).is_equal(3)
	assert_int(bot.pick_target_board([1, 2] as Array[int])).is_equal(2)


func test_target_pick_tie_goes_to_the_opponent_closest_to_winning() -> void:
	var state := States.make_table(4, {
		"p1": {"monster_zone": 2, "zone_cards": {3: Cards.battle(3, 3000, "P1")}},
		"p2": {"monster_zone": 5, "zone_cards": {3: Cards.battle(3, 3000, "P2")}},
	})
	assert_int(_make_bot(state).pick_target_board([1, 2] as Array[int])).is_equal(2)


func test_target_pick_clears_the_previous_players_zone_8_near_a_win() -> void:
	# The bot (seat 1) in zone 7: p0's zone-8 card blocks its invasion victory
	# (AT-3.1.2), so it beats a bigger card elsewhere; p2's zone 8 blocks nothing.
	var state := States.make_table(4, {
		"p0": {"monster_zone": 2, "zone_cards": {7: Cards.battle(1, 1000, "P0-Z8")}},
		"p1": {"monster_zone": 7},
		"p2": {"monster_zone": 2, "zone_cards": {7: Cards.battle(4, 7000, "P2-Z8")}},
	})
	var bot := _make_bot(state, 1)
	assert_int(bot.pick_target_board([2, 0] as Array[int])).is_equal(0)


func test_zone_target_on_a_non_primary_board_scores_that_board() -> void:
	# The prompt targets p2: the pick reads p2's cards, not the primary
	# opponent's (p1, whose zone index 4 holds the bigger card).
	var state := States.make_table(4, {
		"p1": {"monster_zone": 6, "zone_cards": {4: Cards.battle(4, 9000, "P1-BIG")}},
		"p2": {"monster_zone": 2, "zone_cards": {2: Cards.battle(3, 5000, "P2-MID"), 4: Cards.battle(1, 1000, "P2-WEAK")}},
	})
	var bot := _make_bot(state)
	assert_int(bot.pick_zone_target(2, [2, 4] as Array[int], "")).is_equal(2)


# --- choose_opponent ---

func _answer(bot: BotPlayer, candidates: Array[int], kind: PlayerInput.OpponentChoice) -> int:
	var pin := SignalPlayerInput.new()
	bot.player_input = pin
	pin.opponent_choice_requested.connect(bot._on_opponent_choice_requested)
	return await pin.choose_opponent(bot.bot_player_id, candidates, "", kind)


func test_choose_opponent_names_the_player_closest_to_winning() -> void:
	var state := States.make_table(4, {
		"p1": {"monster_zone": 3, "zone_cards": {4: Cards.battle(4, 9000, "P1-BIG")}},
		"p2": {"monster_zone": 5},
		"p3": {"monster_zone": 5},
	})
	state.players[3].counter_points = 3
	var bot := _make_bot(state)
	assert_int(await _answer(bot, [1, 2, 3] as Array[int], PlayerInput.OpponentChoice.PLAYER)).is_equal(3)
	# The counter-opponent tie (AT-5.4.1): the tied candidates' counter points decide.
	assert_int(await _answer(bot, [2, 3] as Array[int], PlayerInput.OpponentChoice.PLAYER)).is_equal(3)


func test_choose_opponent_in_a_target_pick_names_the_best_board() -> void:
	var state := States.make_table(4, {
		"p1": {"monster_zone": 3, "zone_cards": {4: Cards.battle(4, 9000, "P1-BIG")}},
		"p2": {"monster_zone": 5, "zone_cards": {2: Cards.battle(1, 1000, "P2-WEAK")}},
	})
	var bot := _make_bot(state)
	assert_int(await _answer(bot, [1, 2] as Array[int], PlayerInput.OpponentChoice.TARGET_BOARD)).is_equal(1)


# --- KAIJU ---

func test_kaiju_plays_as_hard_at_an_all_together_table() -> void:
	var bot := _make_bot(States.make_table(4), 0, BotConfig.kaiju())
	bot.adapt_config_to_table()
	assert_bool(bot.config.use_planner).is_false()
	assert_bool(bot.config.kaiju_use_counter_oracle).is_false()
	assert_float(bot.config.action_delay).is_equal(0.0)


func test_kaiju_keeps_the_planner_head_to_head() -> void:
	var bot := _make_bot(States.make_state({}), 1, BotConfig.kaiju())
	bot.adapt_config_to_table()
	assert_bool(bot.config.use_planner).is_true()
