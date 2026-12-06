extends GdUnitTestSuite

## EBP05 batch 2 KAIJU hints (hunterdurbin/godzilla-sim-issue-tracker#71):
## EBP05-057's mode choice (CardEffect.get_bot_choice) and EBP05-056's Rodan
## pick (CardEffect.get_bot_zone_target), and KAIJU leaving out a one-shot
## strategy whose effect would do nothing (bot_can_fulfill_on_enter), and
## KAIJU's projection of the opponent's next-turn plays reading a raise of
## their hand ranks (EBP05-065, get_opponent_battle_hand_rank_modifier),
## and EBP05-053's opponent's-turn destroy counting only when it can fire.
## Each test drives one bot seam with a scripted board state.

const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const FREEZING_MASER := "EBP05-057" # zone + adjacent rank <= 4, or 1 Destoroyah
const DESTOROYAH_6 := "EBP05-037" # Destoroyah Flying Form, rank 6
const VANILLA := "ESD01-008" # battle rank 2, 2000 CP
const URANIUM_HEAT_RAY := "EBP05-056" # destroys the column of a chosen own Rodan
const RODAN := "EBP05-032" # Rodan(1993), rank 3
const GODZILLA_R1 := "ESD01-001"
const BEAT_OF_DESTRUCTION := "EBP05-053" # opponent's counter phase: destroy 1
const MINUS_ZERO_R3 := "EBP05-017" # King Ghidorah, MINUS ZERO, rank 3
const GRAVITY_BEAM := "EBP05-062" # halves the opponent's Rage; nothing below 2
const HUNTER_NEBULA := "EBP05-065" # opponent's turn: their hand battle cards +1 rank
const PROMPT_057 := "STR_EFF_EBP05_057_CHOICE"


## Bot is player 1 (BotPlayer default); player 0 is the opponent.
func _make_bot(bot_opts: Dictionary, opponent_opts: Dictionary = {}) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = BotConfig.hard()
	bot.game_state = States.make_state({"current_player_id": 1, "p0": opponent_opts, "p1": bot_opts})
	var session := States.make_session(bot.game_state)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	return bot


func _maser_modes() -> Array[String]:
	return [tr("STR_EFF_EBP05_057_ZONE"), tr("STR_EFF_EBP05_057_DESTOROYAH")]


## The bot's answer to -057's mode prompt while it resolves for the bot.
func _maser_mode(bot: BotPlayer) -> int:
	var out := {"pick": -1}
	await bot.effect_handler.check_timing.run_effect(1, Real.instance(FREEZING_MASER),
		func() -> void: out["pick"] = bot._score_choice_options(_maser_modes(), tr(PROMPT_057)))
	return out["pick"]


# --- EBP05-057 Operation Freezing Maser!: which mode destroys more ----------


func test_057_takes_the_destoroyah_mode_when_the_zone_mode_hits_nothing() -> void:
	var bot := _make_bot({"monster_zone": 3}, {"monster_zone": 3, "zone_cards": {4: Real.instance(DESTOROYAH_6)}})
	assert_int(await _maser_mode(bot)).is_equal(1)


func test_057_takes_the_destoroyah_mode_over_a_single_low_rank_card() -> void:
	var bot := _make_bot({"monster_zone": 3}, {"monster_zone": 3,
		"zone_cards": {0: Real.instance(VANILLA), 4: Real.instance(DESTOROYAH_6)}})
	assert_int(await _maser_mode(bot)).is_equal(1)


func test_057_takes_the_zone_mode_when_it_destroys_two_or_more() -> void:
	var bot := _make_bot({"monster_zone": 3}, {"monster_zone": 3, "zone_cards": {
		0: Real.instance(VANILLA), 1: Real.instance(VANILLA, 1), 4: Real.instance(DESTOROYAH_6)}})
	assert_int(await _maser_mode(bot)).is_equal(0)


func test_057_takes_the_zone_mode_with_no_destoroyah_to_destroy() -> void:
	var bot := _make_bot({"monster_zone": 3}, {"monster_zone": 3, "zone_cards": {0: Real.instance(VANILLA)}})
	assert_int(await _maser_mode(bot)).is_equal(0)


func test_057_zone_pick_centres_where_it_destroys_most_even_on_an_empty_zone() -> void:
	# Rank 2 cards in their zones 1 and 3: centring on the empty zone 2 hits
	# both, which is what the mode choice counted.
	var bot := _make_bot({"monster_zone": 3}, {"monster_zone": 7, "zone_cards": {
		0: Real.instance(VANILLA), 2: Real.instance(VANILLA, 1), 4: Real.instance(DESTOROYAH_6)}})
	assert_int(await _maser_mode(bot)).is_equal(0)
	var out := {"pick": -1}
	await bot.effect_handler.check_timing.run_effect(1, Real.instance(FREEZING_MASER),
		func() -> void: out["pick"] = bot.pick_zone_target(0, [0, 1, 2, 3, 4, 5, 6, 7] as Array[int],
			tr("STR_EFF_EBP05_057_ZONE_PROMPT"), 4))
	assert_int(out["pick"]).is_equal(1)


# --- EBP05-056 Uranium Heat Ray: the Rodan whose column holds most cards ----


## The bot's own-zone pick for -056's Rodan prompt while it resolves.
func _rodan_pick(bot: BotPlayer, valid: Array[int]) -> int:
	var out := {"pick": -1}
	await bot.effect_handler.check_timing.run_effect(1, Real.instance(URANIUM_HEAT_RAY),
		func() -> void: out["pick"] = bot.pick_zone_target(1, valid, tr("STR_EFF_EBP05_056_PROMPT")))
	return out["pick"]


func test_056_picks_the_rodan_facing_the_most_opponent_cards() -> void:
	# Own zone 1 faces their zones 5-6; own zone 5 faces their zone 1.
	var rodans := {0: Real.instance(RODAN), 4: Real.instance(RODAN, 1)}
	var bot := _make_bot({"monster_zone": 3, "zone_cards": rodans}, {"monster_zone": 3,
		"zone_cards": {4: Real.instance(VANILLA), 5: Real.instance(VANILLA, 1)}})
	assert_int(await _rodan_pick(bot, [0, 4] as Array[int])).is_equal(0)
	bot = _make_bot({"monster_zone": 3, "zone_cards": rodans.duplicate(true)}, {"monster_zone": 3,
		"zone_cards": {0: Real.instance(VANILLA)}})
	assert_int(await _rodan_pick(bot, [0, 4] as Array[int])).is_equal(4)


func test_056_leaves_another_prompt_to_the_zone_priority() -> void:
	var bot := _make_bot({"monster_zone": 3, "zone_cards": {0: Real.instance(RODAN), 4: Real.instance(RODAN, 1)}},
		{"monster_zone": 3, "zone_cards": {4: Real.instance(VANILLA), 5: Real.instance(VANILLA, 1)}})
	var out := {"pick": -1}
	await bot.effect_handler.check_timing.run_effect(1, Real.instance(URANIUM_HEAT_RAY),
		func() -> void: out["pick"] = bot.pick_zone_target(1, [0, 4] as Array[int], "another prompt"))
	assert_int(out["pick"]).is_equal(bot._pick_own_zone_target([0, 4] as Array[int], bot.game_state.players[1]))


# --- KAIJU: no candidate for a one-shot strategy that would do nothing -------


func _kaiju_state(opponent_zone_cards: Dictionary) -> GameState:
	var state := GameState.new()
	state.turn_number = 5
	state.current_player_id = 1
	state.current_phase = CardEnums.GamePhase.MAIN
	state.current_sub_phase = 1
	for pid in range(2):
		var p := state.players[pid]
		p.player_id = pid
		p.current_monster = Real.instance(GODZILLA_R1, 10 + pid)
		p.monster_zone = 4
		for i in range(3):
			p.main_deck.append(Real.instance(VANILLA, 20 + pid * 10 + i))
	state.players[1].hand.append(Real.instance(FREEZING_MASER))
	for zone_idx: int in opponent_zone_cards:
		state.players[0].push_zone_card(zone_idx, opponent_zone_cards[zone_idx])
	return state


## The hand cards KAIJU offers as PLAY_STRATEGY candidates at the root.
func _strategy_candidates(state: GameState) -> Array[String]:
	var bot := BotPlayer.new()
	bot.config = BotConfig.kaiju()
	bot.game_state = state
	var planner := KaijuPlanner.new(bot)
	var rollout := KaijuRollout.new(KaijuRollout.snapshot(state), 1, bot.config)
	var out: Array[String] = []
	for cand in planner._enumerate_candidates(rollout, 1, bot.config):
		if cand["action"] == CardEnums.ActionType.PLAY_STRATEGY:
			out.append(cand["card_id"])
	rollout.release()
	return out


func test_kaiju_offers_a_one_shot_strategy_with_something_to_hit() -> void:
	assert_array(_strategy_candidates(_kaiju_state({1: Real.instance(VANILLA)}))).contains([FREEZING_MASER])


func test_kaiju_holds_a_one_shot_strategy_that_would_hit_nothing() -> void:
	assert_array(_strategy_candidates(_kaiju_state({}))).not_contains([FREEZING_MASER])


func test_kaiju_still_cycles_a_dead_one_shot_strategy_that_destroys_nothing() -> void:
	# Only destroy strategies are held: EBP05-062 with the opponent at 0 Rage
	# does nothing, but cycling it measurably beat holding it (#71 sims).
	var state := _kaiju_state({})
	state.players[1].hand.append(Real.instance(GRAVITY_BEAM))
	assert_array(_strategy_candidates(state)).contains([GRAVITY_BEAM])


# --- KAIJU: a raise of the opponent's hand ranks slows their next turn -------


func _evaluate(state: GameState) -> float:
	var config := BotConfig.kaiju()
	var rollout := KaijuRollout.new(KaijuRollout.snapshot(state), 1, config)
	var score := KaijuEvaluator.new(config).evaluate(rollout, 1, "mid")
	rollout.release()
	return score


func test_kaiju_counts_on_fewer_opponent_plays_under_a_hand_rank_raise() -> void:
	# The same board with and without EBP05-065 in our strategy zone: their
	# three hand battle cards are a rank further from playable on their turn,
	# so their projected counter grows less.
	var plain := _kaiju_state({})
	var trapped := _kaiju_state({})
	for state: GameState in [plain, trapped]:
		state.players[1].hand.clear()
		for i in range(3):
			state.players[0].hand.append(Real.instance(VANILLA, 40 + i))
	trapped.players[1].strategy_zones[0] = Real.instance(HUNTER_NEBULA)
	assert_float(_evaluate(trapped)).is_greater(_evaluate(plain))


# --- EBP05-053 Beat of Destruction: its destroy needs a rank III+ MINUS ZERO


func test_053_destroy_counts_as_fulfillable_only_when_it_would_fire() -> void:
	var bot := _make_bot({"current_monster": Real.instance(MINUS_ZERO_R3), "monster_zone": 4, "rage": 3},
		{"monster_zone": 3, "zone_cards": {0: Real.instance(VANILLA)}})
	var effect := bot.effect_handler.get_effect(Real.instance(BEAT_OF_DESTRUCTION))
	var me := bot.game_state.players[1]
	var opp := bot.game_state.players[0]
	assert_bool(effect.bot_can_fulfill_on_phase_start(me, opp, bot.effect_handler)).is_true()
	me.rage = 2
	assert_bool(effect.bot_can_fulfill_on_phase_start(me, opp, bot.effect_handler)).is_false()
	me.rage = 3
	me.current_monster = Real.instance(GODZILLA_R1)
	assert_bool(effect.bot_can_fulfill_on_phase_start(me, opp, bot.effect_handler)).is_false()
	me.current_monster = Real.instance(MINUS_ZERO_R3)
	opp.clear_zone(0)
	assert_bool(effect.bot_can_fulfill_on_phase_start(me, opp, bot.effect_handler)).is_false()
