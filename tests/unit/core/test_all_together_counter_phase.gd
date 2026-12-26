extends GdUnitTestSuite

## The All Together counter phase (hunterdurbin/godzilla-sim-issue-tracker#221;
## hunterdurbin/godzilla-sim-issue-tracker#211 rows 10, 11, 16, 17), beside
## its Head-to-head original:
##   the counter opponent is the most advanced opponent, the turn player
##     choosing only among a tie, before the 7.4.1 check timing (AT-5.4.1);
##   the other opponents are isolated until the counter phase ends: their
##     cards lose their abilities and they leave the opponent pool (AT-5.4.2);
##   a counter scores counter points = the countered monster's rank, for the
##     turn player or a force_counter's counterer (AT-5.4.3), and 10 points
##     win (AT-5.4.4);
##   a monster that cannot rank up only retreats, and nobody loses (AT-5.4.5;
##     changes 5.15.1.2.1);
##   the countered player chooses which next-rank card to play (AT-4.1.1.1).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const WATCHER := "test://at_counter_phase_watcher"


## Records whose "at the start of an opponent's counter phase" ability
## triggered.
class Watcher:
	extends CardEffect
	var seen: Array[int] = []

	func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
		seen.append(ctx.owner.player_id)


func _deck(count: int, prefix: String) -> Array:
	var deck: Array = []
	for i in range(count):
		deck.append(Cards.battle(1, 5000, "%s%d" % [prefix, i]))
	return deck


func _watcher_card(id: String) -> Dictionary:
	var card := Cards.battle(1, 5000, id)
	card["effect_script"] = WATCHER
	return card


## A fresh n-seat table about to start p0's turn, every seat with a main deck,
## monster zones from `zones` (p1, p2, …).
func _flow_table(seats: int, zones: Array[int], extra: Dictionary = {}) -> GameState:
	var opts := {"turn_number": 0}
	for pid in range(seats):
		opts["p%d" % pid] = {"main_deck": _deck(12, "P%d-" % pid)}
	for i in range(zones.size()):
		opts["p%d" % (i + 1)]["monster_zone"] = zones[i]
	for key: String in extra:
		(opts[key] as Dictionary).merge(extra[key], true)
	return States.make_table(seats, opts)


func _register_watcher(tm: TurnManager) -> Watcher:
	var watcher := Watcher.new()
	tm.effect_handler.registry.register_for_test(WATCHER, watcher, ["on_phase_start"],
			{"on_phase_start": [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": false}]})
	return watcher


## p0's turn from its start through PASS: the counter phase, the end phase
## and p1's turn up to its main phase.
func _play_p0_turn(tm: TurnManager) -> void:
	tm.start_game(0)
	await tm.submit_action(CardEnums.ActionType.PASS)


# --- Choosing the counter opponent (AT-5.4.1; row 16) ---

func test_the_most_advanced_opponent_is_the_counter_opponent_without_a_prompt() -> void:
	var state := _flow_table(4, [2, 4, 3])
	var input := ScriptedPlayerInput.new()
	var tm := States.make_turn_manager(state, input)
	var chosen: Array = []
	tm.events.counter_opponent_chosen.connect(func(turn_pid: int, opponent_id: int) -> void:
		chosen.append([turn_pid, opponent_id]))

	await _play_p0_turn(tm)

	assert_array(chosen).contains_exactly([[0, 2]])
	assert_int(input.count_calls("choose_opponent")).is_equal(0)
	# The counter phase ended: nobody is the counter opponent any more.
	assert_int(state.counter_opponent_id).is_equal(-1)
	tm.teardown()


func test_the_turn_player_chooses_among_tied_most_advanced_opponents() -> void:
	var state := _flow_table(4, [5, 2, 5])
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_opponent": [3]}
	var tm := States.make_turn_manager(state, input)
	var chosen: Array = []
	tm.events.counter_opponent_chosen.connect(func(turn_pid: int, opponent_id: int) -> void:
		chosen.append([turn_pid, opponent_id]))

	await _play_p0_turn(tm)

	assert_array(chosen).contains_exactly([[0, 3]])
	assert_int(input.count_calls("choose_opponent")).is_equal(1)
	var prompt_call: Dictionary = input.calls.filter(func(c: Dictionary) -> bool: return c["kind"] == "choose_opponent")[0]
	assert_int(int(prompt_call["player_id"])).is_equal(0)
	assert_array(prompt_call["candidates"]).contains_exactly([1, 3])
	assert_int(prompt_call["choice"]).is_equal(PlayerInput.OpponentChoice.PLAYER)
	tm.teardown()


func test_candidates_are_the_tied_most_advanced_opponents_clockwise() -> void:
	var state := States.make_table(4, {
		"current_player_id": 2,
		"p0": {"monster_zone": 6}, "p1": {"monster_zone": 3}, "p3": {"monster_zone": 6},
	})
	assert_array(state.counter_opponent_candidates(2)).contains_exactly([3, 0])
	state.players[3].monster_zone = 4
	assert_array(state.counter_opponent_candidates(2)).contains_exactly([0])


func test_head_to_head_counter_opponent_is_the_opponent_without_a_prompt() -> void:
	var state := _flow_table(2, [3])
	var input := ScriptedPlayerInput.new()
	var tm := States.make_turn_manager(state, input)
	var chosen: Array = []
	tm.events.counter_opponent_chosen.connect(func(turn_pid: int, opponent_id: int) -> void:
		chosen.append([turn_pid, opponent_id]))

	await _play_p0_turn(tm)

	assert_array(chosen).contains_exactly([[0, 1]])
	assert_int(input.count_calls("choose_opponent")).is_equal(0)
	assert_int(state.counter_opponent_id).is_equal(-1)
	assert_bool(state.is_isolated(1)).is_false()
	tm.teardown()


# --- Isolation (AT-5.4.2; row 16) ---

func test_isolated_opponents_lose_their_abilities_until_the_counter_phase_ends() -> void:
	# p2 (zone 4) is the counter opponent; p1 and p3 are isolated.
	var state := _flow_table(4, [2, 4, 3], {
		"p1": {"zone_cards": {6: _watcher_card("W1")}},
		"p2": {"zone_cards": {6: _watcher_card("W2")}},
		"p3": {"zone_cards": {6: _watcher_card("W3")}},
	})
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	var watcher := _register_watcher(tm)
	var queries: EffectQueries = tm.effect_handler.queries
	var w1: Dictionary = state.players[1].get_zone_top_card(6)
	var w2: Dictionary = state.players[2].get_zone_top_card(6)
	var w3: Dictionary = state.players[3].get_zone_top_card(6)
	var sampled: Array = []
	tm.sub_phase_changed.connect(func(sub: int) -> void:
		if state.current_phase != CardEnums.GamePhase.COUNTER or sub != 1:
			return
		var pool: Array[int] = []
		for player in state.opponent_pool(0, 0, CardEnums.GamePhase.COUNTER, true):
			pool.append(player.player_id)
		sampled.append({
			"w1": queries.has_abilities(w1), "w2": queries.has_abilities(w2),
			"w3": queries.has_abilities(w3), "w3_effect": tm.effect_handler.queries.get_effect(w3) != null,
			"pool": pool,
		}))
	# Before the counter phase every card has its abilities.
	assert_bool(queries.has_abilities(w3)).is_true()

	await _play_p0_turn(tm)

	# Only the counter opponent's start-of-counter-phase ability triggered.
	assert_array(watcher.seen).contains_exactly([2])
	assert_int(sampled.size()).is_equal(1)
	assert_dict(sampled[0]).is_equal({"w1": false, "w2": true, "w3": false, "w3_effect": false, "pool": [2]})
	# Back afterwards (p1's turn now).
	assert_bool(queries.has_abilities(w1)).is_true()
	assert_bool(queries.has_abilities(w3)).is_true()
	assert_bool(state.is_isolated(3)).is_false()
	tm.teardown()


func test_an_isolated_players_hand_and_monster_lose_their_abilities() -> void:
	var state := States.make_table(3, {
		"p0": {"current_monster": Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "M0")},
		"p1": {"current_monster": Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "M1"),
				"monster_zone": 2, "hand": [Cards.battle(1, 5000, "H1")]},
		"p2": {"current_monster": Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "M2"), "monster_zone": 5},
	})
	var queries: EffectQueries = States.make_session(state)["effect_handler"].queries
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 2
	assert_bool(state.is_isolated(1)).is_true()
	assert_bool(queries.has_abilities(state.players[1].hand[0])).is_false()
	assert_bool(queries.has_abilities(state.players[1].current_monster)).is_false()
	assert_bool(queries.has_abilities(state.players[2].current_monster)).is_true()
	assert_bool(queries.has_abilities(state.players[0].current_monster)).is_true()


func _ids(players: Array[PlayerState]) -> Array[int]:
	var ids: Array[int] = []
	for player in players:
		ids.append(player.player_id)
	return ids


func test_isolated_opponents_drop_out_of_get_opponents() -> void:
	# Row 16: isolated opponents "drop out of every query and target until
	# the counter phase ends". p0's counter phase, counter opponent p2.
	var state := States.make_table(4)
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 2
	assert_array(_ids(state.get_opponents(0))).contains_exactly([2])
	assert_array(_ids(state.get_opponents(2))).contains_exactly([0])
	assert_array(_ids(state.get_opponents(1))).contains_exactly([2, 0])
	state.counter_opponent_id = -1
	assert_array(_ids(state.get_opponents(0))).contains_exactly([1, 2, 3])


func test_the_rank_limit_ignores_an_isolated_opponents_monster() -> void:
	# The counter opponent p1 playing a battle card by effect in p0's counter
	# phase: its limit is p0's zone (2), not isolated p2's (6) (AT-5.3.2.1,
	# AT-5.4.2).
	var state := States.make_table(3, {"p0": {"monster_zone": 2}, "p1": {"monster_zone": 3},
		"p2": {"monster_zone": 6}})
	assert_int(RulesEngine.battle_rank_limit(state, 1)).is_equal(6)
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 1
	assert_int(RulesEngine.battle_rank_limit(state, 1)).is_equal(2)


func test_head_to_head_get_opponents_ignores_the_counter_opponent() -> void:
	var state := States.make_state()
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 1
	assert_array(_ids(state.get_opponents(0))).contains_exactly([1])
	assert_array(_ids(state.get_opponents(1))).contains_exactly([0])


# --- Counter points (AT-5.4.3; row 17) ---

## p0's counter phase against counter opponent p2 (monster of `rank` in
## zone 7, threat 5000) at a 4-seat table; p0's 9000 CP lands.
func _counter_state(rank: int, p2_opts: Dictionary = {}) -> GameState:
	var p2 := {
		"current_monster": Cards.monster(rank, 5000, [CardEnums.CardTrait.GODZILLA], "P2-MON"),
		"monster_zone": 7,
		"monster_deck": Cards.monster_line(),
	}
	p2.merge(p2_opts, true)
	var state := States.make_table(4, {
		"p0": {"monster_zone": 2, "zone_cards": {0: Cards.battle(1, 9000)}},
		"p2": p2,
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 2
	return state


func _game_overs(state: GameState) -> Array:
	var endings: Array = []
	state.game_over.connect(func(winner_id: int, reason: String) -> void: endings.append([winner_id, reason]))
	return endings


func test_a_counter_scores_the_countered_monsters_rank() -> void:
	for rank in range(1, 5):
		var state := _counter_state(rank)
		var session := States.make_session(state)
		var scored: Array = []
		session["events"].counter_points_scored.connect(func(pid: int, points: int, total: int) -> void:
			scored.append([pid, points, total]))
		var endings := _game_overs(state)

		await session["action_handler"].resolve_counter(state)

		assert_array(scored).contains_exactly([[0, rank, rank]])
		assert_int(state.players[0].counter_points).is_equal(rank)
		assert_array(endings).is_empty()
		assert_int(state.players[2].monster_zone).is_equal(4)  # 7 -> 4 (5.15.1.1)


func test_the_counter_hits_the_counter_opponent_without_a_single_opponent_error() -> void:
	var state := _counter_state(1)
	var session := States.make_session(state)
	@warning_ignore("redundant_await")
	await assert_error(func() -> void: session["action_handler"].resolve_counter(state)).is_success()
	assert_int(state.players[2].current_monster.get("rank", 0)).is_equal(2)
	# p3 (the previous player) was not countered.
	assert_int(state.players[3].current_monster.get("rank", 0)).is_equal(1)


func test_a_failed_or_immune_counter_scores_nothing() -> void:
	var state := _counter_state(2, {"current_monster": Cards.monster(2, 20000)})
	var session := States.make_session(state)
	await session["action_handler"].resolve_counter(state)
	assert_int(state.players[0].counter_points).is_equal(0)


func test_a_burst_played_monster_scores_its_printed_rank() -> void:
	# A rank-3 card Burst-played on a rank-1 monster: it is the topmost
	# monster card and counts at its printed rank 3.
	var burst := Cards.monster(3, 5000, [CardEnums.CardTrait.GODZILLA], "BURST")
	var state := _counter_state(1, {"current_monster": burst})
	state.players[2].burst_monster = burst
	var session := States.make_session(state)
	await session["action_handler"].resolve_counter(state)
	assert_int(state.players[0].counter_points).is_equal(3)


func test_ten_counter_points_win() -> void:
	var state := _counter_state(2)
	state.players[0].counter_points = 8
	var input := ScriptedPlayerInput.new()
	var session := States.make_session(state, input)
	var endings := _game_overs(state)

	await session["action_handler"].resolve_counter(state)

	assert_int(state.players[0].counter_points).is_equal(10)
	assert_array(endings).contains_exactly([[0, CounterResolver.REASON_COUNTER_POINT_VICTORY]])
	# The game ended before the rank-up.
	assert_int(input.count_calls("choose_rankup")).is_equal(0)


func test_nine_counter_points_do_not_win() -> void:
	var state := _counter_state(1)
	state.players[0].counter_points = 8
	var session := States.make_session(state)
	var endings := _game_overs(state)
	await session["action_handler"].resolve_counter(state)
	assert_int(state.players[0].counter_points).is_equal(9)
	assert_array(endings).is_empty()


func test_head_to_head_counter_scores_no_points() -> void:
	var state := States.make_state({
		"p0": {"monster_zone": 2, "zone_cards": {0: Cards.battle(1, 9000)}},
		"p1": {"current_monster": Cards.monster(1, 5000), "monster_zone": 7, "monster_deck": Cards.monster_line()},
	})
	var session := States.make_session(state)
	var scored: Array = []
	session["events"].counter_points_scored.connect(func(pid: int, _p: int, _t: int) -> void: scored.append(pid))
	await session["action_handler"].resolve_counter(state)
	assert_array(scored).is_empty()
	assert_int(state.players[0].counter_points).is_equal(0)


# --- Retreat only (AT-5.4.5; rows 11, 17) ---

func test_rank_iv_only_retreats_without_game_over() -> void:
	var state := _counter_state(4)
	var input := ScriptedPlayerInput.new()
	var session := States.make_session(state, input)
	var endings := _game_overs(state)

	await session["action_handler"].resolve_counter(state)

	assert_array(endings).is_empty()
	assert_int(state.players[2].monster_zone).is_equal(4)  # 7 -> 4 (5.15.1.1)
	assert_int(state.players[2].current_monster.get("rank", 0)).is_equal(4)
	assert_int(input.count_calls("choose_rankup")).is_equal(0)
	assert_int(state.players[0].counter_points).is_equal(4)


func test_an_overlord_with_abilities_only_retreats_without_game_over() -> void:
	var overlord := Cards.monster(2, 5000, [CardEnums.CardTrait.GODZILLA], "P2-OVERLORD")
	overlord["overlord"] = true
	var state := _counter_state(2, {"current_monster": overlord})
	var session := States.make_session(state)
	var endings := _game_overs(state)

	await session["action_handler"].resolve_counter(state)

	assert_array(endings).is_empty()
	assert_int(state.players[2].monster_zone).is_equal(4)  # 7 -> 4
	assert_bool(state.players[2].current_monster.get("overlord", false)).is_true()
	assert_int(state.players[0].counter_points).is_equal(2)


func test_no_next_rank_card_or_a_trait_mismatch_only_retreats() -> void:
	for deck: Array in [[], [Cards.monster(2, 7000, [CardEnums.CardTrait.RODAN])]]:
		var state := _counter_state(1, {"monster_deck": deck})
		var session := States.make_session(state)
		var endings := _game_overs(state)
		await session["action_handler"].resolve_counter(state)
		assert_array(endings).is_empty()
		assert_int(state.players[2].monster_zone).is_equal(4)  # 7 -> 4
		assert_int(state.players[2].current_monster.get("rank", 0)).is_equal(1)
		assert_int(state.players[0].counter_points).is_equal(1)


func test_head_to_head_rank_iv_counter_still_wins() -> void:
	var state := States.make_state({
		"p0": {"monster_zone": 2, "zone_cards": {0: Cards.battle(1, 9000)}},
		"p1": {"current_monster": Cards.monster(4, 5000), "monster_zone": 7, "monster_deck": Cards.monster_line()},
	})
	var session := States.make_session(state)
	var endings := _game_overs(state)
	await session["action_handler"].resolve_counter(state)
	assert_array(endings).contains_exactly([[0, "STR_LOG_REASON_COUNTER_VICTORY"]])


# --- The countered player chooses the next-rank card (AT-4.1.1.1) ---

func test_the_countered_player_chooses_which_next_rank_card_to_play() -> void:
	var state := _counter_state(1, {"monster_deck": [
		Cards.monster(1, 5000, [CardEnums.CardTrait.GODZILLA], "R1"),
		Cards.monster(2, 7000, [CardEnums.CardTrait.GODZILLA], "R2-A"),
		Cards.monster(2, 7000, [CardEnums.CardTrait.GODZILLA], "R2-B"),
		Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "R3-A"),
		Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "R3-B"),
		Cards.monster(4, 11000, [CardEnums.CardTrait.GODZILLA], "R4-A"),
		Cards.monster(4, 11000, [CardEnums.CardTrait.GODZILLA], "R4-B"),
	]})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_rankup": [2]}
	var session := States.make_session(state, input)

	await session["action_handler"].resolve_counter(state)

	var prompt_call: Dictionary = input.calls.filter(func(c: Dictionary) -> bool: return c["kind"] == "choose_rankup")[0]
	assert_int(int(prompt_call["player_id"])).is_equal(2)
	assert_array(prompt_call["valid"]).contains_exactly([1, 2])
	assert_str(str(state.players[2].current_monster.get("id"))).is_equal("R2-B")


# --- force_counter (row 17) ---

func test_force_counter_credits_the_counterer() -> void:
	var state := _counter_state(3)
	state.current_phase = CardEnums.GamePhase.MAIN
	state.counter_opponent_id = -1
	var session := States.make_session(state)
	var endings := _game_overs(state)

	await session["action_handler"].force_counter(state, 2, 1)

	assert_int(state.players[1].counter_points).is_equal(3)
	assert_int(state.players[0].counter_points).is_equal(0)
	assert_int(state.players[2].current_monster.get("rank", 0)).is_equal(4)
	assert_array(endings).is_empty()


func test_force_counter_on_your_own_monster_scores_nothing() -> void:
	var state := _counter_state(2)
	state.current_phase = CardEnums.GamePhase.MAIN
	state.counter_opponent_id = -1
	var session := States.make_session(state)
	await session["action_handler"].force_counter(state, 2, 2)
	for player in state.players:
		assert_int(player.counter_points).is_equal(0)


func test_force_counter_can_win_and_retreats_only_at_rank_iv() -> void:
	var state := _counter_state(4)
	state.current_phase = CardEnums.GamePhase.MAIN
	state.counter_opponent_id = -1
	var session := States.make_session(state)
	var endings := _game_overs(state)
	await session["action_handler"].force_counter(state, 2, 3)
	# Rank IV: only retreats, nobody loses.
	assert_array(endings).is_empty()
	assert_int(state.players[2].monster_zone).is_equal(4)
	assert_int(state.players[3].counter_points).is_equal(4)

	state.players[3].counter_points = 6
	await session["action_handler"].force_counter(state, 2, 3)
	assert_array(endings).contains_exactly([[3, CounterResolver.REASON_COUNTER_POINT_VICTORY]])


# --- Log lines (hunterdurbin/godzilla-sim-issue-tracker#345, part b of #235) ---

func _types(tokens: Array, type: String) -> Array:
	return tokens.filter(func(t: Dictionary) -> bool: return t.get("type", "") == type)


func test_at_logs_the_counter_opponent_once_when_chosen() -> void:
	var state := _flow_table(4, [5, 2, 5])
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_opponent": [3]}
	var tm := States.make_turn_manager(state, input)
	var logged: Array = []
	tm.log_message.connect(func(token: Dictionary) -> void: logged.append(token))

	await _play_p0_turn(tm)

	var lines := _types(logged, "counter_opponent_chosen")
	assert_int(lines.size()).is_equal(1)
	assert_int(lines[0]["player_id"]).is_equal(0)
	assert_int(lines[0]["opponent_id"]).is_equal(3)
	tm.teardown()


func test_head_to_head_logs_no_counter_opponent_line() -> void:
	var state := _flow_table(2, [3])
	var tm := States.make_turn_manager(state, ScriptedPlayerInput.new())
	var logged: Array = []
	tm.log_message.connect(func(token: Dictionary) -> void: logged.append(token))

	await _play_p0_turn(tm)

	assert_array(_types(logged, "counter_opponent_chosen")).is_empty()
	tm.teardown()


func test_at_counter_logs_name_the_defender_and_the_points_once() -> void:
	var state := _counter_state(3)
	var session := States.make_session(state)
	var logged: Array = []
	session["effect_handler"].log_message.connect(func(token: Dictionary) -> void: logged.append(token))

	await session["action_handler"].resolve_counter(state)

	var wins := _types(logged, "counter_succeeded")
	assert_int(wins.size()).is_equal(1)
	assert_int(wins[0]["defender_id"]).is_equal(2)
	var points := _types(logged, "counter_points_scored")
	assert_int(points.size()).is_equal(1)
	assert_int(points[0]["player_id"]).is_equal(0)
	assert_int(points[0]["points"]).is_equal(3)
	assert_int(points[0]["total"]).is_equal(3)


func test_at_failed_counter_names_the_defender_and_scores_no_line() -> void:
	var state := _counter_state(2, {"current_monster": Cards.monster(2, 20000)})
	var session := States.make_session(state)
	var logged: Array = []
	session["effect_handler"].log_message.connect(func(token: Dictionary) -> void: logged.append(token))

	await session["action_handler"].resolve_counter(state)

	assert_int(_types(logged, "counter_failed")[0]["defender_id"]).is_equal(2)
	assert_array(_types(logged, "counter_points_scored")).is_empty()


func test_head_to_head_counter_tokens_are_unchanged() -> void:
	var state := States.make_state({
		"p0": {"monster_zone": 2, "zone_cards": {0: Cards.battle(1, 9000)}},
		"p1": {"current_monster": Cards.monster(1, 5000), "monster_zone": 7, "monster_deck": Cards.monster_line()},
	})
	var session := States.make_session(state)
	var logged: Array = []
	session["effect_handler"].log_message.connect(func(token: Dictionary) -> void: logged.append(token))

	await session["action_handler"].resolve_counter(state)

	assert_array(_types(logged, "counter_points_scored")).is_empty()
	for token: Dictionary in logged:
		assert_bool(token.has("defender_id")).is_false()


func test_force_counter_at_logs_exactly_one_points_line() -> void:
	var state := _counter_state(3)
	state.current_phase = CardEnums.GamePhase.MAIN
	state.counter_opponent_id = -1
	var session := States.make_session(state)
	var logged: Array = []
	session["effect_handler"].log_message.connect(func(token: Dictionary) -> void: logged.append(token))

	await session["action_handler"].force_counter(state, 2, 1)

	var lines := _types(logged, "counter_points_scored")
	assert_int(lines.size()).is_equal(1)
	assert_int(lines[0]["player_id"]).is_equal(1)
	assert_int(lines[0]["points"]).is_equal(3)
