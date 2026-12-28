extends GdUnitTestSuite

## The All Together opponent pool and SINGLE resolution (docs/adr/0011;
## hunterdurbin/godzilla-sim-issue-tracker#222;
## hunterdurbin/godzilla-sim-issue-tracker#211 rows 6, 7, 12, 20): who
## ctx.opponents holds on each turn and phase, the effect controller's
## choose_opponent decision for a SINGLE ability when the pool holds more
## than one player, the pool-aware destroy picks, and Head-to-head never
## asking it.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const RECORDER := "test://opponent_pool_recorder"
## Ledger rows: SINGLE and NONE scopes (AllTogetherOpponentScope).
const SINGLE_ID := "EBP01-005"
const NONE_ID := "EBP01-001"


## Records the opponent each advance ability resolved against, and the pool.
class Recorder:
	extends CardEffect
	var seen: Array = []

	func on_monster_advance(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
		var pool: Array[int] = []
		for player in ctx.opponents:
			pool.append(player.player_id)
		seen.append({"opponent": ctx.opponent.player_id, "pool": pool})


func _ids(players: Array[PlayerState]) -> Array[int]:
	var ids: Array[int] = []
	for player in players:
		ids.append(player.player_id)
	return ids


func _recorded(id: String) -> Dictionary:
	var card := Cards.battle(1, 5000, id)
	card["effect_script"] = RECORDER
	return card


## A session at `state` whose player 0 has a recorded watcher `id` in zone 3,
## then player 0's monster advances one zone and the check timing resolves.
func _advance_with_watcher(state: GameState, id: String, input: ScriptedPlayerInput) -> Recorder:
	state.players[0].push_zone_card(3, _recorded(id))
	var s := States.make_session(state, input)
	var handler: EffectHandler = s["effect_handler"]
	var recorder := Recorder.new()
	handler.registry.register_for_test(RECORDER, recorder, ["on_monster_advance"])
	handler.advance_monster_to_zone(0, 2)
	await handler.check_timing.resolve()
	return recorder


# --- The pool ---

func test_pool_holds_every_opponent_on_your_own_turn() -> void:
	var state := States.make_table(4)
	assert_array(_ids(state.opponent_pool(0, 0, CardEnums.GamePhase.MAIN, true))).contains_exactly([1, 2, 3])
	assert_array(_ids(state.opponent_pool(2, 2, CardEnums.GamePhase.MAIN, true))).contains_exactly([3, 0, 1])


func test_pool_holds_only_the_turn_player_on_an_opponents_turn() -> void:
	var state := States.make_table(4)
	for phase: CardEnums.GamePhase in [CardEnums.GamePhase.MAIN, CardEnums.GamePhase.COUNTER]:
		assert_array(_ids(state.opponent_pool(0, 2, phase, true))).contains_exactly([2])
		assert_array(_ids(state.opponent_pool(3, 1, phase, true))).contains_exactly([1])


func test_pool_holds_only_the_counter_opponent_in_your_counter_phase() -> void:
	var state := States.make_table(3)
	# None chosen yet: every opponent.
	assert_array(_ids(state.opponent_pool(0, 0, CardEnums.GamePhase.COUNTER, true))).contains_exactly([1, 2])
	state.counter_opponent_id = 2
	assert_array(_ids(state.opponent_pool(0, 0, CardEnums.GamePhase.COUNTER, true))).contains_exactly([2])
	# Outside the counter phase the counter opponent narrows nothing.
	assert_array(_ids(state.opponent_pool(0, 0, CardEnums.GamePhase.END, true))).contains_exactly([1, 2])


func test_ctx_opponents_reads_the_pool_of_the_turn_and_phase_it_is_evaluated_in() -> void:
	var state := States.make_table(3)
	var ctx := EffectContext.create(state, 0, Cards.battle(1), null)
	assert_array(_ids(ctx.opponents)).contains_exactly([1, 2])
	state.current_player_id = 1
	assert_array(_ids(ctx.opponents)).contains_exactly([1])
	# A counter view of player 0's counter phase, during player 1's live
	# counter phase against player 2: player 1's counter opponent is not
	# player 0's, who has chosen none yet. Pins the liveness gate,
	# EffectContext.is_live (EffectQueries.is_live_view), that
	# GameState.opponent_pool takes as `live`
	# (hunterdurbin/godzilla-sim-issue-tracker#271).
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 2
	ctx.counter_view_pid = 0
	assert_array(_ids(ctx.opponents)).contains_exactly([1, 2])
	# A counter view of the live counter phase: its counter opponent.
	state.current_player_id = 0
	assert_array(_ids(ctx.opponents)).contains_exactly([2])


# --- A projected counter phase (hunterdurbin/godzilla-sim-issue-tracker#271) ---

## 4 seats: player 0's live counter phase against player 1, so players 2 and
## 3 are isolated (AT-5.4.2). Each player has a battle card in zone 3.
func _countering_table() -> GameState:
	var state := States.make_table(4, {
		"p0": {"zone_cards": {3: Cards.battle(1, 1000, "C0")}},
		"p1": {"zone_cards": {3: Cards.battle(1, 1000, "C1")}},
		"p2": {"zone_cards": {3: Cards.battle(1, 1000, "C2")}},
		"p3": {"zone_cards": {3: Cards.battle(1, 1000, "C3")}},
	})
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 1
	return state


func test_a_projected_counter_phase_pool_is_every_opponent() -> void:
	var state := _countering_table()
	# Live: the counter opponent; the isolated players are not there.
	assert_array(_ids(state.opponent_pool(0, 0, CardEnums.GamePhase.COUNTER, true))).contains_exactly([1])
	assert_array(_ids(state.get_opponents(2))).contains_exactly([0, 1])
	# Player 2's projected counter phase has chosen no counter opponent
	# (AT-5.4.1) and isolates no one: every opponent, clockwise.
	assert_array(_ids(state.opponent_pool(2, 2, CardEnums.GamePhase.COUNTER, false))).contains_exactly([3, 0, 1])
	assert_array(_ids(state.every_opponent(2))).contains_exactly([3, 0, 1])
	var projected := EffectContext.create(state, 2, state.players[2].get_zone_top_card(3), null)
	projected.counter_view_pid = 2
	assert_array(_ids(projected.opponents)).contains_exactly([3, 0, 1])
	var live := EffectContext.create(state, 0, state.players[0].get_zone_top_card(3), null)
	live.counter_view_pid = 0
	assert_array(_ids(live.opponents)).contains_exactly([1])


func test_a_projected_counter_phase_isolates_no_one() -> void:
	var state := _countering_table()
	var queries: EffectQueries = States.make_session(state)["effect_handler"].queries
	var c2: Dictionary = state.players[2].get_zone_top_card(3)
	var c3: Dictionary = state.players[3].get_zone_top_card(3)
	# Live: players 2 and 3 are isolated.
	assert_bool(queries.has_abilities(c2)).is_false()
	assert_bool(queries.has_abilities(c3)).is_false()
	assert_array(_ids(queries.view_opponents(2))).contains_exactly([0, 1])
	# Player 2's projected counter phase: its abilities, and player 3's, count.
	var projected: Dictionary = queries.in_counter_view(2, func() -> Dictionary:
		return {"c2": queries.has_abilities(c2), "c3": queries.has_abilities(c3),
				"opponents": _ids(queries.view_opponents(2))})
	assert_dict(projected).is_equal({"c2": true, "c3": true, "opponents": [3, 0, 1]})
	# A view of the live counter phase keeps the isolation.
	var live: Dictionary = queries.in_counter_view(0, func() -> Dictionary:
		return {"c2": queries.has_abilities(c2), "opponents": _ids(queries.view_opponents(0))})
	assert_dict(live).is_equal({"c2": false, "opponents": [1]})


func test_head_to_head_pool_is_always_the_one_opponent() -> void:
	var state := States.make_state()
	state.counter_opponent_id = 1
	for turn in range(2):
		for phase: CardEnums.GamePhase in [CardEnums.GamePhase.MAIN, CardEnums.GamePhase.COUNTER]:
			for pid in range(2):
				assert_array(_ids(state.opponent_pool(pid, turn, phase, true))).contains_exactly([1 - pid])
	var ctx := EffectContext.create(state, 1, Cards.battle(1), null)
	assert_int(ctx.opponent.player_id).is_equal(0)
	assert_array(_ids(ctx.opponents)).contains_exactly([0])


func test_swept_opponents_are_every_opponent_on_anyones_turn() -> void:
	# AT-6.2: a sweep of each player's cards chooses no opponent, so the
	# opponent pool does not bound it. Clockwise from the owner's left.
	var state := States.make_table(4)
	var ctx := EffectContext.create(state, 2, Cards.battle(1), null)
	for turn in range(4):
		state.current_player_id = turn
		assert_array(_ids(ctx.swept_opponents())).contains_exactly([3, 0, 1])
		assert_array(_ids(ctx.you_and_opponents())).contains_exactly([0, 1, 2, 3])
	var h2h_state := States.make_state()
	var h2h := EffectContext.create(h2h_state, 1, Cards.battle(1), null)
	for turn in range(2):
		h2h_state.current_player_id = turn
		assert_array(_ids(h2h.swept_opponents())).contains_exactly([0])
		assert_array(_ids(h2h.you_and_opponents())).contains_exactly([0, 1])


func test_swept_opponents_leave_out_the_isolated_players() -> void:
	# AT-5.4.2: player 0 counters player 1; players 2 and 3 are not there.
	var state := _countering_table()
	var turn_player := EffectContext.create(state, 0, Cards.battle(1), null)
	assert_array(_ids(turn_player.swept_opponents())).contains_exactly([1])
	assert_array(_ids(turn_player.you_and_opponents())).contains_exactly([0, 1])
	assert_array(_ids(EffectContext.create(state, 1, Cards.battle(1), null).swept_opponents())).contains_exactly([0])
	# Player 2's projected counter phase isolates no one.
	var projected := EffectContext.create(state, 2, Cards.battle(1), null)
	projected.counter_view_pid = 2
	assert_array(_ids(projected.swept_opponents())).contains_exactly([3, 0, 1])


# --- SINGLE resolution ---

func test_single_ability_asks_its_controller_when_the_pool_holds_more_than_one() -> void:
	var state := States.make_table(4)
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_opponent": [2]}
	var recorder: Recorder = await _advance_with_watcher(state, SINGLE_ID, input)

	var asks := input.calls_of("choose_opponent")
	assert_int(asks.size()).is_equal(1)
	if asks.size() == 1:
		assert_int(asks[0]["player_id"]).is_equal(0)
		assert_array(asks[0]["candidates"]).contains_exactly([1, 2, 3])
		assert_int(asks[0]["choice"]).is_equal(PlayerInput.OpponentChoice.PLAYER)
	assert_array(recorder.seen).contains_exactly([{"opponent": 2, "pool": [1, 2, 3]}])


func test_single_ability_takes_the_turn_player_on_an_opponents_turn_without_asking() -> void:
	var state := States.make_table(3, {"current_player_id": 1})
	var input := ScriptedPlayerInput.new()
	var recorder: Recorder = await _advance_with_watcher(state, SINGLE_ID, input)

	assert_int(input.count_calls("choose_opponent")).is_equal(0)
	assert_array(recorder.seen).contains_exactly([{"opponent": 1, "pool": [1]}])


func test_single_ability_takes_the_counter_opponent_in_your_counter_phase() -> void:
	var state := States.make_table(4)
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 3
	var input := ScriptedPlayerInput.new()
	var recorder: Recorder = await _advance_with_watcher(state, SINGLE_ID, input)

	assert_int(input.count_calls("choose_opponent")).is_equal(0)
	assert_array(recorder.seen).contains_exactly([{"opponent": 3, "pool": [3]}])


func test_a_pool_of_one_is_the_opponent_whatever_the_scope() -> void:
	# hunterdurbin/godzilla-sim-issue-tracker#421: seat 3's opponent on seat
	# 1's turn, and seat 0's in its counter phase against seat 2.
	for case: Array in [[3, 1, -1, 1], [0, 0, 2, 2]]:
		for id: String in [SINGLE_ID, NONE_ID, "EBP01-006", "EBP02-071"]:
			var state := States.make_table(4, {"current_player_id": case[1]})
			state.current_phase = CardEnums.GamePhase.COUNTER
			state.counter_opponent_id = case[2]
			var ctx := EffectContext.create(state, case[0], Cards.battle(1, 1000, id), null)
			assert_int(ctx.opponent.player_id).is_equal(case[3])


func test_ctx_opponent_follows_the_view_it_is_evaluated_in() -> void:
	# On seat 2's turn: seat 0's opponent is seat 2, but in a view of seat 0's
	# own counter phase the pool holds everyone, so it is left to the scope
	# (the previous player), and in a view of seat 1's it is seat 1.
	var state := States.make_table(4, {"current_player_id": 2})
	var ctx := EffectContext.create(state, 0, Cards.battle(1), null)
	assert_int(ctx.opponent.player_id).is_equal(2)
	ctx.counter_view_pid = 0
	assert_int(ctx.opponent.player_id).is_equal(3)
	ctx.counter_view_pid = 1
	assert_int(ctx.opponent.player_id).is_equal(1)


func test_a_named_opponent_is_kept_whatever_the_pool() -> void:
	var state := States.make_table(4, {"current_player_id": 1})
	var ctx := EffectContext.create(state, 0, Cards.battle(1), null)
	ctx.name_opponent(state.players[2])
	assert_int(ctx.opponent.player_id).is_equal(2)


func test_a_card_with_no_ledger_row_resolves_as_single() -> void:
	var state := States.make_table(3)
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_opponent": [1]}
	var recorder: Recorder = await _advance_with_watcher(state, "T-UNSCOPED", input)

	assert_int(input.count_calls("choose_opponent")).is_equal(1)
	assert_array(recorder.seen).contains_exactly([{"opponent": 1, "pool": [1, 2]}])


func test_other_scopes_are_not_resolved() -> void:
	var state := States.make_table(4)
	var input := ScriptedPlayerInput.new()
	var recorder: Recorder = await _advance_with_watcher(state, NONE_ID, input)

	assert_int(input.count_calls("choose_opponent")).is_equal(0)
	# Unresolved: the previous player.
	assert_array(recorder.seen).contains_exactly([{"opponent": 3, "pool": [1, 2, 3]}])


func test_head_to_head_never_asks_choose_opponent() -> void:
	for id in [SINGLE_ID, NONE_ID, "T-UNSCOPED"]:
		var state := States.make_state()
		var input := ScriptedPlayerInput.new()
		var recorder: Recorder = await _advance_with_watcher(state, id, input)
		assert_int(input.count_calls("choose_opponent")).is_equal(0)
		assert_array(recorder.seen).contains_exactly([{"opponent": 1, "pool": [1]}])


# --- PlayerInput.choose_opponent ---

func test_input_defaults_answer_the_first_candidate() -> void:
	const PLAYER := PlayerInput.OpponentChoice.PLAYER
	assert_int(PlayerInput.new().choose_opponent(0, [2, 3] as Array[int], "", PLAYER)).is_equal(2)
	assert_int(PlayerInput.new().choose_opponent(0, [] as Array[int], "", PLAYER)).is_equal(-1)
	var unconnected := SignalPlayerInput.new()
	@warning_ignore("redundant_await")
	var answer: int = await unconnected.choose_opponent(0, [3, 1] as Array[int], "", PLAYER)
	assert_int(answer).is_equal(3)


func test_signal_input_emits_the_request_and_takes_the_answer() -> void:
	var pin := SignalPlayerInput.new()
	var asked: Array = []
	pin.opponent_choice_requested.connect(
		func(pid: int, candidates: Array[int], _prompt: String, kind: PlayerInput.OpponentChoice) -> void:
			asked.append([pid, candidates, kind])
			pin.resolve_opponent_choice(pid, candidates[1]))
	var answer: int = await pin.choose_opponent(0, [1, 2, 3] as Array[int], "pick",
			PlayerInput.OpponentChoice.TARGET_BOARD)
	assert_int(answer).is_equal(2)
	assert_array(asked).contains_exactly([[0, [1, 2, 3], PlayerInput.OpponentChoice.TARGET_BOARD]])


func test_bot_answers_with_the_opponent_closest_to_winning() -> void:
	var state := States.make_table(4, {"p1": {"monster_zone": 3}, "p2": {"monster_zone": 5}, "p3": {"monster_zone": 5}})
	var bot := BotPlayer.new()
	bot.game_state = state
	# The most advanced; the first clockwise among a tie.
	assert_int(bot.pick_opponent([1, 2, 3] as Array[int], PlayerInput.OpponentChoice.PLAYER)).is_equal(2)
	assert_int(bot.pick_opponent([3, 1, 2] as Array[int], PlayerInput.OpponentChoice.PLAYER)).is_equal(3)
	assert_int(bot.pick_opponent([1] as Array[int], PlayerInput.OpponentChoice.PLAYER)).is_equal(1)


# --- Pool-aware destroy picks (PICK_ANY) ---

func _rank_at_most(max_rank: int) -> Callable:
	return func(card: Dictionary, _pid: int) -> bool: return int(card.get("rank", 99)) <= max_rank


func test_destroy_targets_among_picks_each_card_from_any_opponent() -> void:
	var state := States.make_table(3, {
		"p1": {"zone_cards": {2: Cards.battle(2, 1000, "P1-R2"), 4: Cards.battle(6, 1000, "P1-R6")}},
		"p2": {"zone_cards": {3: Cards.battle(4, 1000, "P2-R4")}},
	})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_opponent": [2], "select_zone": [3, 2]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	var destroyed: Array[Dictionary] = await handler.destroy_zone_targets_among(
			0, state.get_opponents(0), _rank_at_most(4), 3, "destroy")

	assert_array(destroyed.map(func(c: Dictionary) -> String: return c["id"])) \
			.contains_exactly_in_any_order(["P2-R4", "P1-R2"])
	assert_bool(state.players[1].zone_has_cards(2)).is_false()
	assert_bool(state.players[2].zone_has_cards(3)).is_false()
	assert_bool(state.players[1].zone_has_cards(4)).is_true()
	# Two valid cards in all: two picks. The board is asked only while both
	# boards still hold one.
	assert_array(input.calls_of("choose_opponent").map(func(c: Dictionary) -> Array: return c["candidates"])) \
			.contains_exactly([[1, 2]])
	assert_array(input.calls_of("choose_opponent").map(func(c: Dictionary) -> int: return c["choice"])) \
			.contains_exactly([PlayerInput.OpponentChoice.TARGET_BOARD])
	assert_array(input.calls_of("select_zone").map(func(c: Dictionary) -> int: return c["target"])) \
			.contains_exactly([2, 1])


func test_destroy_targets_among_skips_the_board_choice_when_one_board_has_targets() -> void:
	var state := States.make_table(3, {
		"p2": {"zone_cards": {3: Cards.battle(4, 1000, "P2-R4")}},
	})
	var input := ScriptedPlayerInput.new()
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	var destroyed: Dictionary = await handler.destroy_zone_target_among(
			0, state.get_opponents(0), _rank_at_most(4), "destroy")

	assert_str(str(destroyed.get("id", ""))).is_equal("P2-R4")
	assert_int(input.count_calls("choose_opponent")).is_equal(0)


func test_destroy_targets_among_one_target_is_the_one_board_pick() -> void:
	var state := States.make_state({"p1": {"zone_cards": {2: Cards.battle(2, 1000, "R2"), 5: Cards.battle(3, 1000, "R3")}}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zones": [[2, 5]]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	var destroyed: Array[Dictionary] = await handler.destroy_zone_targets_among(
			0, state.get_opponents(0), _rank_at_most(4), 3, "destroy")

	assert_int(destroyed.size()).is_equal(2)
	assert_int(input.count_calls("choose_opponent")).is_equal(0)
	assert_int(input.count_calls("select_zones")).is_equal(1)


## Records what EffectHandler.target_board_pick holds whenever the engine
## asks for a board or a zone (hunterdurbin/godzilla-sim-issue-tracker#232).
class PickRecorder:
	extends ScriptedPlayerInput
	var handler: EffectHandler
	var at_board: Array = []
	var at_zone: Array = []

	func choose_opponent(player_id: int, candidates: Array[int], prompt: String, choice: PlayerInput.OpponentChoice) -> int:
		var pick := handler.target_board_pick
		if pick == null:
			at_board.append(null)
		else:
			at_board.append({"zones": pick.zones.duplicate(true), "picked": pick.picked.duplicate(),
					"count": pick.count})
		return super(player_id, candidates, prompt, choice)

	func select_zone(player_id: int, target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, max_rank: int = -1) -> int:
		at_zone.append(handler.target_board_pick)
		return super(player_id, target_player_id, valid_zones, prompt, allow_skip, max_rank)

	func select_zones(player_id: int, target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, constraints: Dictionary = {}) -> Array[int]:
		at_zone.append(handler.target_board_pick)
		return super(player_id, target_player_id, valid_zones, count, up_to, prompt, constraints)


func test_a_board_pick_shows_each_boards_cards_and_the_picks_so_far() -> void:
	var state := States.make_table(4, {
		"p1": {"zone_cards": {2: Cards.battle(2, 1000, "P1-A"), 4: Cards.battle(3, 1000, "P1-B")}},
		"p2": {"zone_cards": {3: Cards.battle(4, 1000, "P2-A")}},
		"p3": {"zone_cards": {5: Cards.battle(6, 1000, "P3-R6")}},
	})
	var input := PickRecorder.new()
	input.answers = {"choose_opponent": [1, 2], "select_zone": [2, 3, 4]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]
	input.handler = handler

	await handler.destroy_zone_targets_among(0, state.get_opponents(0), _rank_at_most(4), 3, "destroy")

	# Asked for the board twice: the third card stands alone on player 1's
	# board (no prompt). Player 3 has no card the pick may take.
	assert_int(input.at_board.size()).is_equal(2)
	if input.at_board.size() != 2:
		return
	var first: Dictionary = input.at_board[0]
	assert_dict(first["zones"]).is_equal({1: [2, 4], 2: [3]})
	assert_array(first["picked"]).is_empty()
	assert_int(first["count"]).is_equal(3)
	var second: Dictionary = input.at_board[1]
	assert_dict(second["zones"]).is_equal({1: [4], 2: [3]})
	assert_array(second["picked"]).is_equal([Vector2i(1, 2)])
	# Cleared once the board is answered: never set while a zone is asked,
	# nor after the pick.
	assert_array(input.at_zone).is_equal([null, null, null])
	assert_object(handler.target_board_pick).is_null()


func test_a_head_to_head_pick_never_shows_a_board_pick() -> void:
	var state := States.make_state({"p1": {"zone_cards": {2: Cards.battle(2, 1000, "R2")}}})
	var input := PickRecorder.new()
	input.answers = {"select_zones": [[2]]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]
	input.handler = handler

	await handler.destroy_zone_targets_among(0, state.get_opponents(0), _rank_at_most(4), 1, "destroy")

	assert_array(input.at_board).is_empty()
	assert_int(input.count_calls("choose_opponent")).is_equal(0)
	assert_array(input.at_zone).is_equal([null])
	assert_object(handler.target_board_pick).is_null()


# --- The cards that computed their opponent themselves ---

func test_ebp02_071_destroys_three_across_the_opponents() -> void:
	# AT-6.2.3, JA 「1枚ずつ合計3枚」: three rank 4 or lower in total.
	var card := Real.instance("EBP02-071")
	var state := States.make_table(3, {
		"p1": {"zone_cards": {2: Cards.battle(2, 1000, "P1-A"), 4: Cards.battle(3, 1000, "P1-B")}},
		"p2": {"zone_cards": {3: Cards.battle(4, 1000, "P2-A"), 5: Cards.battle(5, 1000, "P2-R5")}},
	})
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_opponent": [1, 2, 1], "select_zone": [2, 3, 4]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	@warning_ignore("redundant_await")
	await handler.get_effect(card).on_enter(EffectContext.create(state, 0, card, handler))

	assert_int(state.players[1].get_battle_card_zone_indices().size()).is_equal(0)
	assert_array(state.players[2].get_battle_card_zone_indices()).contains_exactly([5])


func test_ebp03_013_the_turn_player_wins_at_an_all_together_table() -> void:
	var card := Real.instance("EBP03-013")
	var state := States.make_table(3, {"current_player_id": 2, "p0": {"current_monster": card}})
	state.current_phase = CardEnums.GamePhase.COUNTER
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	var winners: Array = []
	state.game_over.connect(func(winner_id: int, _reason: String) -> void: winners.append(winner_id))

	@warning_ignore("redundant_await")
	await handler.get_effect(card).on_phase_start(
			EffectContext.create(state, 0, card, handler), CardEnums.GamePhase.COUNTER)

	assert_array(winners).contains_exactly([2])


func test_ebp03_029_destroys_every_players_battle_cards() -> void:
	var card := Real.instance("EBP03-029")
	var state := States.make_table(3, {
		"p0": {"current_monster": card, "zone_cards": {4: Cards.battle(1, 1000, "OWN")}},
		"p1": {"zone_cards": {2: Cards.battle(1, 1000, "P1")}},
		"p2": {"zone_cards": {3: Cards.battle(1, 1000, "P2")}},
	})
	for i in range(7):
		state.players[0].monster_stack.append(Cards.battle(1, 1000, "UNDER%d" % i))
	var input := ScriptedPlayerInput.new()
	input.answers = {"choose_option": [0]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	@warning_ignore("redundant_await")
	await handler.get_effect(card).on_when_invading(EffectContext.create(state, 0, card, handler), 1, 2)

	for pid in range(3):
		assert_array(state.players[pid].get_battle_card_zone_indices()).is_empty()


## Counter power +1000 while <Dominate> holds (ctx.is_dominate).
class DominateCp:
	extends CardEffect

	func get_counter_power_modifier(ctx: EffectContext) -> int:
		return 1000 if ctx.is_dominate() else 0


func test_a_projected_counter_phase_counts_the_seats_own_dominate_cp() -> void:
	# Player 2 (zone 5) projects its counter phase during player 0's live
	# counter phase against player 1: its card has its abilities, and
	# <Dominate> compares against every opponent's monster (AT-5.4.1) — not
	# only player 1's.
	var state := _countering_table()
	state.players[0].monster_zone = 3
	state.players[1].monster_zone = 2
	state.players[2].monster_zone = 5
	state.players[3].monster_zone = 4
	var card := Cards.battle(1, 1000, "DOM")
	card["effect_script"] = "test://dominate_cp"
	state.players[2].push_zone_card(5, card)
	var handler: EffectHandler = States.make_session(state)["effect_handler"]
	handler.registry.register_for_test("test://dominate_cp", DominateCp.new(), ["get_counter_power_modifier"])
	var queries := handler.queries
	var projected_cp := func() -> int:
		return queries.in_counter_view(2, func() -> int: return queries.get_zone_cp_modifiers(2)[5])
	# Live, player 2 is isolated: no ability, no CP.
	assert_int(queries.get_zone_cp_modifiers(2)[5]).is_equal(0)
	assert_int(projected_cp.call()).is_equal(1000)
	# Player 3 (not player 0's counter opponent) overtakes player 2: no
	# <Dominate> in player 2's counter phase.
	state.players[3].monster_zone = 6
	assert_int(projected_cp.call()).is_equal(0)


func test_a_trigger_events_dominate_keeps_the_live_counter_opponent() -> void:
	# A trigger event is live (TriggerGate passes live = true), also with an
	# unset turn (-1 = the master's own): player 0's counter phase compares
	# against its counter opponent only, the isolated players not there.
	var state := _countering_table()
	state.players[0].monster_zone = 3
	state.players[1].monster_zone = 2
	state.players[2].monster_zone = 6
	assert_bool(TriggerFilters.dominate_holds(state, 0, -1, CardEnums.GamePhase.COUNTER, true)).is_true()
	assert_bool(TriggerFilters.dominate_holds(state, 0, 0, CardEnums.GamePhase.COUNTER, true)).is_true()
	# Not live (a projection), the isolated player 2 counts.
	assert_bool(TriggerFilters.dominate_holds(state, 0, 0, CardEnums.GamePhase.COUNTER, false)).is_false()
