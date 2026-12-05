extends GdUnitTestSuite

## EBP05 secondary bot planning (hunterdurbin/godzilla-sim-issue-tracker#62):
## Gigan's strategy-lock zone (CardEffect.bot_prefers_zone), a zone kept for
## the card it hosts (hosts_play_on_top: EBP05-031 Baby Godzilla), a play
## that makes hand cards cheaper (get_hand_play_rank_modifier: EBP05-023
## Mothra Larva) and the card-declared answer to an effect's own yes/no
## prompt (CardEffect.get_bot_choice: EBP05-001, EBP05-025). Each test drives
## one bot seam with a scripted board state.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const GIGAN := "EBP05-045" # rank 5; locks the strategy rank = its zone number
const BABY := "EBP05-031" # rank 2, 1000 CP; hosts Little Godzilla on top
const LITTLE := "EBP05-033" # rank 4 Little Godzilla, 3000 CP
const LARVA := "EBP05-023" # rank 2; red Godzilla/Rodan from hand rank -1
const RED_GODZILLA_5 := "EBP05-028" # rank 5 red Godzilla/Rodan, 3000 CP
const GODZILLA_2026 := "EBP05-001" # monster: Rage -1 → advance the opponent 1
const GODZILLA_1972 := "EBP05-025" # mills one; a <Step 2> card goes under it
const STEP_2 := "EBP05-023" # invasion icon 2
const VANILLA := "ESD01-008" # battle rank 2, 2000 CP, invasion icon 1
const YES_NO: Array[String] = ["Yes", "No"]
const PROMPT_001 := "STR_EFF_EBP05_001_CONFIRM"
const PROMPT_025 := "STR_EFF_EBP05_025_CONFIRM"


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


func _me(bot: BotPlayer) -> PlayerState:
	return bot.game_state.players[1]


func _opp(bot: BotPlayer) -> PlayerState:
	return bot.game_state.players[0]


# --- Gigan: the zone decides the locked strategy rank -------------------------


func test_gigan_prefers_the_zone_of_the_opponents_top_playable_strategy_rank() -> void:
	# Their monster in zone 6: strategies up to rank 6 play next turn.
	var bot := _make_bot({"monster_zone": 2}, {"monster_zone": 6})
	var effect := bot.effect_handler.get_effect(Real.instance(GIGAN))
	assert_bool(effect.bot_prefers_zone(_me(bot), _opp(bot), 5)).is_true()
	assert_bool(effect.bot_prefers_zone(_me(bot), _opp(bot), 4)).is_false()


func test_gigan_locks_the_top_playable_rank_their_discard_pile_shows() -> void:
	# A rank-3 strategy (playable) and a rank-7 one (not yet) in their
	# discard pile: lock rank 3 over their zone's own number.
	var bot := _make_bot({"monster_zone": 2}, {"monster_zone": 6})
	_opp(bot).discard_pile.append_array([Cards.strategy(3, "S3"), Cards.strategy(7, "S7")])
	var effect := bot.effect_handler.get_effect(Real.instance(GIGAN))
	assert_bool(effect.bot_prefers_zone(_me(bot), _opp(bot), 2)).is_true()
	assert_bool(effect.bot_prefers_zone(_me(bot), _opp(bot), 5)).is_false()


func test_gigan_has_no_zone_preference_while_they_hold_a_strategy_in_play() -> void:
	var bot := _make_bot({"monster_zone": 2},
		{"monster_zone": 6, "strategy_zones": [Cards.strategy(2)]})
	var effect := bot.effect_handler.get_effect(Real.instance(GIGAN))
	assert_bool(effect.bot_prefers_zone(_me(bot), _opp(bot), 5)).is_false()


func test_picker_puts_gigan_in_its_lock_zone() -> void:
	# Zone 8 already holds our blocker, so the proactive zone-8 rule is idle.
	var bot := _make_bot({"monster_zone": 2, "zone_cards": {7: Cards.battle(2, 2000, "Z8")}},
		{"monster_zone": 6})
	var valid: Array[int] = [0, 4, 5, 6]
	assert_int(bot._pick_battle_zone(valid, _me(bot), _opp(bot), Real.instance(GIGAN))).is_equal(5)


func test_picker_keeps_zone_8_blocker_over_gigan_lock_zone() -> void:
	var bot := _make_bot({"monster_zone": 2}, {"monster_zone": 6})
	var valid: Array[int] = [0, 4, 5, 6, 7]
	assert_int(bot._pick_battle_zone(valid, _me(bot), _opp(bot), Real.instance(GIGAN))).is_equal(7)


# --- Baby Godzilla: its zone is kept for the Little Godzilla it hosts ---------


func _full_board_with_baby(hand: Array, deck: Array) -> BotPlayer:
	# Every zone but the monster's is taken; Baby Godzilla (1000 CP) is the
	# lowest, so an overwrite would land on it.
	var zones := {0: Real.instance(BABY), 7: Cards.battle(2, 1500, "LOW")}
	for z in [2, 3, 4, 5, 6]:
		zones[z] = Cards.battle(4, 9000, "BIG%d" % z)
	return _make_bot({"monster_zone": 2, "zone_cards": zones, "hand": hand, "main_deck": deck},
		{"monster_zone": 4})


func test_picker_does_not_overwrite_a_host_while_its_card_can_come() -> void:
	var bot := _full_board_with_baby([Real.instance(VANILLA)], [Real.instance(LITTLE)])
	var valid: Array[int] = [0, 7]
	assert_int(bot._pick_battle_zone(valid, _me(bot), _opp(bot), Real.instance(VANILLA))).is_equal(7)


func test_picker_overwrites_a_host_with_nothing_left_to_host() -> void:
	var bot := _full_board_with_baby([Real.instance(VANILLA)], [Real.instance(VANILLA, 1)])
	var valid: Array[int] = [0, 7]
	assert_int(bot._pick_battle_zone(valid, _me(bot), _opp(bot), Real.instance(VANILLA))).is_equal(0)


func test_hosted_card_still_goes_onto_its_host() -> void:
	# Little Godzilla is rank 4 with their monster in zone 3: only Baby
	# Godzilla's zone takes it, ignoring its rank.
	var bot := _full_board_with_baby([Real.instance(LITTLE)], [])
	_opp(bot).monster_zone = 3
	var little: Dictionary = _me(bot).hand[0]
	var valid := bot.rules_engine.get_valid_zones_for_card(little, _me(bot), _opp(bot))
	assert_array(valid).contains_exactly([0])
	assert_int(bot._pick_battle_zone(valid, _me(bot), _opp(bot), little)).is_equal(0)


func test_kaiju_cycle_dump_skips_a_kept_host() -> void:
	# Not countering this turn (their threat is far out of reach): the
	# planner offers a cycling dump onto its lowest-CP occupied zone, which
	# must not be Baby Godzilla's while a Little Godzilla is in the deck.
	var state := States.make_state({"current_player_id": 1,
		"p0": {"monster_zone": 4, "rage": 5, "main_deck": [Real.instance(VANILLA, 9)]},
		"p1": {"monster_zone": 2,
			"zone_cards": {0: Real.instance(BABY), 2: Real.instance(VANILLA, 1)},
			"hand": [Real.instance(VANILLA, 2)],
			"main_deck": [Real.instance(LITTLE)]}})
	state.turn_number = 5
	var bot := BotPlayer.new()
	bot.bot_player_id = 1
	bot.config = BotConfig.kaiju()
	bot.game_state = state
	var planner := KaijuPlanner.new(bot)
	var rollout := KaijuRollout.new(KaijuRollout.snapshot(state), 1, bot.config)
	var occupied_targets: Array[int] = []
	for cand in planner._enumerate_candidates(rollout, 1, bot.config):
		if cand["action"] == CardEnums.ActionType.PLAY_BATTLE \
				and rollout.state().players[1].zone_has_cards(cand["params"]["zone_index"]):
			occupied_targets.append(cand["params"]["zone_index"])
	rollout.release()
	assert_array(occupied_targets).contains_exactly([2])


# --- Mothra Larva: a play that makes hand cards cheaper ------------------------


func test_larva_scores_for_the_hand_card_it_makes_playable() -> void:
	# Their monster in zone 4: the rank-5 red Godzilla plays only at rank -1.
	var with_target := _make_bot({"monster_zone": 2,
		"hand": [Real.instance(LARVA), Real.instance(RED_GODZILLA_5)]}, {"monster_zone": 4})
	var without := _make_bot({"monster_zone": 2,
		"hand": [Real.instance(LARVA), Real.instance(VANILLA)]}, {"monster_zone": 4})
	var larva_with: int = with_target._score_card(_me(with_target).hand[0], _me(with_target), _opp(with_target), false, false)
	var larva_without: int = without._score_card(_me(without).hand[0], _me(without), _opp(without), false, false)
	assert_int(larva_with - larva_without).is_equal(with_target.config.hand_unlock_bonus)
	assert_int(with_target.config.hand_unlock_bonus).is_greater(0)


func test_larva_gets_nothing_for_a_card_already_playable() -> void:
	var bot := _make_bot({"monster_zone": 2,
		"hand": [Real.instance(LARVA), Real.instance(RED_GODZILLA_5)]}, {"monster_zone": 5})
	assert_int(bot._hand_unlock_count(_me(bot).hand[0], _me(bot), _opp(bot))).is_equal(0)


func test_larva_unlock_counts_only_one_rank_out_of_reach() -> void:
	# Zone 3: rank 5 needs -2, more than one Larva gives.
	var bot := _make_bot({"monster_zone": 2,
		"hand": [Real.instance(LARVA), Real.instance(RED_GODZILLA_5)]}, {"monster_zone": 3})
	assert_int(bot._hand_unlock_count(_me(bot).hand[0], _me(bot), _opp(bot))).is_equal(0)
	_opp(bot).monster_zone = 4
	assert_int(bot._hand_unlock_count(_me(bot).hand[0], _me(bot), _opp(bot))).is_equal(1)


func test_gigan_claims_its_zone_in_the_first_assignment_pass() -> void:
	var bot := _make_bot({"monster_zone": 2}, {"monster_zone": 6})
	assert_bool(bot._card_has_zone_preference(Real.instance(GIGAN))).is_true()
	_opp(bot).place_strategy(0, Cards.strategy(2), 1)
	assert_bool(bot._card_has_zone_preference(Real.instance(GIGAN))).is_false()


# --- Card-declared answers to an effect's own yes/no prompt -------------------


## The bot's answer to `prompt` while `card`'s ability resolves for it.
func _answer_during(bot: BotPlayer, card: Dictionary, prompt_key: String) -> int:
	var out := {"pick": -1}
	await bot.effect_handler.check_timing.run_effect(1, card,
		func() -> void: out["pick"] = bot._score_choice_options(YES_NO, tr(prompt_key)))
	return out["pick"]


func test_001_pays_rage_to_advance_an_opponent_short_of_zone_5() -> void:
	var bot := _make_bot({"current_monster": Real.instance(GODZILLA_2026), "monster_zone": 3, "rage": 1},
		{"monster_zone": 3})
	assert_int(await _answer_during(bot, _me(bot).current_monster, PROMPT_001)).is_equal(0)


func test_001_declines_to_advance_an_opponent_into_zone_6() -> void:
	var bot := _make_bot({"current_monster": Real.instance(GODZILLA_2026), "monster_zone": 5, "rage": 1},
		{"monster_zone": 5})
	assert_int(await _answer_during(bot, _me(bot).current_monster, PROMPT_001)).is_equal(1)


func test_001_answers_only_its_own_prompt() -> void:
	# Another yes/no shown while -001 resolves (e.g. a nested replacement
	# prompt) is left to the keyword scorer (first option here).
	var bot := _make_bot({"current_monster": Real.instance(GODZILLA_2026), "monster_zone": 5, "rage": 1},
		{"monster_zone": 5})
	assert_int(await _answer_during(bot, _me(bot).current_monster, "STR_EFF_BTN_YES")).is_equal(0)


func test_001_trigger_counts_as_fulfillable_only_where_it_is_paid() -> void:
	var bot := _make_bot({"current_monster": Real.instance(GODZILLA_2026), "monster_zone": 3, "rage": 1},
		{"monster_zone": 3})
	var effect := bot.effect_handler.get_effect(_me(bot).current_monster)
	assert_bool(effect.bot_can_fulfill_on_phase_start(_me(bot), _opp(bot))).is_true()
	_opp(bot).monster_zone = 5
	assert_bool(effect.bot_can_fulfill_on_phase_start(_me(bot), _opp(bot))).is_false()


func test_025_trigger_counts_as_fulfillable_only_with_a_step_2_card_left() -> void:
	var bot := _make_bot({"monster_zone": 1, "main_deck": [Real.instance(VANILLA)]}, {"monster_zone": 4})
	var effect := bot.effect_handler.get_effect(Real.instance(GODZILLA_1972))
	assert_bool(effect.bot_can_fulfill_on_phase_start(_me(bot), _opp(bot))).is_false()
	_me(bot).main_deck.append(Real.instance(STEP_2))
	assert_bool(effect.bot_can_fulfill_on_phase_start(_me(bot), _opp(bot))).is_true()


func test_025_mills_for_a_step_2_card_when_nothing_is_underneath() -> void:
	var bot := _make_bot({"monster_zone": 1, "zone_cards": {2: Real.instance(GODZILLA_1972)},
		"main_deck": [Real.instance(VANILLA), Real.instance(STEP_2)]}, {"monster_zone": 4})
	assert_int(await _answer_during(bot, _me(bot).get_zone_top_card(2), PROMPT_025)).is_equal(0)


func test_025_declines_once_a_card_is_underneath() -> void:
	var bot := _make_bot({"monster_zone": 1, "zone_cards": {2: Real.instance(GODZILLA_1972)},
		"main_deck": [Real.instance(STEP_2)]}, {"monster_zone": 4})
	_me(bot).add_card_under_zone(2, Real.instance(STEP_2, 1))
	assert_int(await _answer_during(bot, _me(bot).get_zone_top_card(2), PROMPT_025)).is_equal(1)


func test_025_declines_with_no_step_2_card_left_in_the_deck() -> void:
	var bot := _make_bot({"monster_zone": 1, "zone_cards": {2: Real.instance(GODZILLA_1972)},
		"main_deck": [Real.instance(VANILLA)]}, {"monster_zone": 4})
	assert_int(await _answer_during(bot, _me(bot).get_zone_top_card(2), PROMPT_025)).is_equal(1)


func test_opponents_resolving_card_does_not_answer_for_the_bot() -> void:
	# The hint speaks for its owner only: the same -001 prompt with the
	# opponent's card active falls back to the keyword scorer (first option).
	var bot := _make_bot({"monster_zone": 5}, {"current_monster": Real.instance(GODZILLA_2026), "monster_zone": 5})
	var out := {"pick": -1}
	await bot.effect_handler.check_timing.run_effect(0, _opp(bot).current_monster,
		func() -> void: out["pick"] = bot._score_choice_options(YES_NO, tr(PROMPT_001)))
	assert_int(out["pick"]).is_equal(0)
