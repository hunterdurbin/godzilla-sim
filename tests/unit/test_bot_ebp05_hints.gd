extends GdUnitTestSuite

## Bot hints for EBP05 cards (hunterdurbin/godzilla-sim-issue-tracker#59):
## the invasion-cost preference the invading monster declares
## (CardEffect.bot_prefers_invasion_cost: EBP05-015 / -017 / -019 want a
## MINUS ZERO cost) and the zone counter-power bonus a column-dependent card
## declares (CardEffect.get_bot_zone_cp_bonus: EBP05-044 Godzilla Tower),
## and the Rage-reduction hints against the EBP05-005 Rage floor and EBP03-004
## prevention (hunterdurbin/godzilla-sim-issue-tracker#80, #92).
## Each test drives one bot seam with a scripted board state.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const KG_015 := "EBP05-015" # rank 2: MINUS ZERO cost → destroy 1 (rank <= 6)
const KG_017 := "EBP05-017" # rank 3: MINUS ZERO cost → opponent Rage -1
const KG_019 := "EBP05-019" # rank 4 <Overlord>: 3 MINUS ZERO in discard
const MZ_INVADE_1 := "EBP05-014" # MINUS ZERO monster, invasion icon 1
const MZ_INVADE_2 := "EBP05-017" # MINUS ZERO monster, invasion icon 2
const GODZILLA_005 := "EBP05-005" # <Opponent's Turn> <Dominate> Rage floor 3
const RAGE_GUARD_004 := "EBP03-004" # opponent's effects cannot reduce its Rage
const RANK_SHIFT_015 := "res://tests/fixtures/effects/field_rank_shift_015.gd"
const TOWER := "EBP05-044"
const GRAVITY_BEAM := "EBP05-062" # strategy: halve the opponent's Rage
const MOTHRA_060 := "EBP03-060" # <Revenge> opponent Rage -1
const JET_JAGUAR_034 := "EBP03-034" # <Enter> discard a strategy: opponent Rage -1
const MOTHRA_042 := "EBP04-042" # <Enter> 3 rank 1 strategies in discard: opponent Rage -1
const GODZILLA_ESD02_005 := "ESD02-005" # <When Invading> opponent Rage -1
const VANILLA := "ESD01-008" # battle rank 2, 2000 CP, invasion icon 1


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


# --- Invasion cost preference -------------------------------------------------


func test_015_prefers_minus_zero_invasion_cost() -> void:
	var bot := _make_bot(
		{"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN"), Real.instance(MZ_INVADE_1)]},
		{"monster_zone": 2, "zone_cards": {4: Cards.battle(3, 6000, "TARGET")}})
	assert_int(bot.find_invade_card_with_steps(_me(bot), 1)).is_equal(1)
	assert_int(bot._find_best_invade_card(_me(bot))).is_equal(1)


func test_015_no_preference_without_a_destroy_target() -> void:
	# Nothing rank 6 or lower to destroy: the cost choice stays generic.
	var bot := _make_bot(
		{"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN"), Real.instance(MZ_INVADE_1)]},
		{"monster_zone": 2})
	assert_int(bot.find_invade_card_with_steps(_me(bot), 1)).is_equal(0)


func test_invade_2_icon_still_beats_preferred_invade_1() -> void:
	# _find_best_invade_card keeps the bigger icon first; the preference only
	# breaks ties within it.
	var bot := _make_bot(
		{"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Real.instance(MZ_INVADE_1), Cards.battle(1, 5000, "TWO", [], 2)]},
		{"monster_zone": 2, "zone_cards": {4: Cards.battle(3, 6000, "TARGET")}})
	assert_int(bot._find_best_invade_card(_me(bot))).is_equal(1)


func test_one_step_request_keeps_the_icon_of_the_first_match() -> void:
	# A preferred invade-2 cost must not answer a 1-step request: the
	# callers (zone 6 -> 7, combo max zone, rage guard) size it by icon.
	var bot := _make_bot(
		{"current_monster": Real.instance(KG_017), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN"), Real.instance(MZ_INVADE_2)]},
		{"monster_zone": 2, "rage": 2})
	assert_int(bot.find_invade_card_with_steps(_me(bot), 1)).is_equal(0)


func test_plain_monster_keeps_first_card() -> void:
	var bot := _make_bot(
		{"monster_zone": 2, "hand": [Cards.battle(1, 5000, "PLAIN"), Real.instance(MZ_INVADE_1)]},
		{"monster_zone": 2, "zone_cards": {4: Cards.battle(3, 6000, "TARGET")}})
	assert_int(bot.find_invade_card_with_steps(_me(bot), 1)).is_equal(0)


func test_017_prefers_minus_zero_only_while_opponent_has_rage() -> void:
	var opts := {"current_monster": Real.instance(KG_017), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN"), Real.instance(MZ_INVADE_1)]}
	var raged := _make_bot(opts.duplicate(true), {"monster_zone": 2, "rage": 2})
	assert_int(raged.find_invade_card_with_steps(_me(raged), 1)).is_equal(1)
	var calm := _make_bot(opts.duplicate(true), {"monster_zone": 2, "rage": 0})
	assert_int(calm.find_invade_card_with_steps(_me(calm), 1)).is_equal(0)


func test_019_prefers_minus_zero_when_it_completes_three() -> void:
	# Two MINUS ZERO cards in the discard pile: the cost makes the third.
	var discard: Array[Dictionary] = [Real.instance(MZ_INVADE_1, 1), Real.instance(KG_015, 1)]
	var bot := _make_bot(
		{"current_monster": Real.instance(KG_019), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN"), Real.instance(MZ_INVADE_1)]},
		{"monster_zone": 2})
	_me(bot).discard_pile.append_array(discard)
	assert_int(bot.find_invade_card_with_steps(_me(bot), 1)).is_equal(1)
	var effect := bot.effect_handler.get_effect(_me(bot).current_monster)
	assert_bool(effect.bot_can_fulfill_on_when_invading(_me(bot), _opp(bot))).is_true()


func test_019_cannot_fulfill_with_two_in_discard_and_no_cost_card() -> void:
	var bot := _make_bot(
		{"current_monster": Real.instance(KG_019), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN")]},
		{"monster_zone": 2})
	_me(bot).discard_pile.append_array([Real.instance(MZ_INVADE_1, 1), Real.instance(KG_015, 1)])
	var effect := bot.effect_handler.get_effect(_me(bot).current_monster)
	assert_bool(effect.bot_can_fulfill_on_when_invading(_me(bot), _opp(bot))).is_false()


func test_015_reads_the_field_rank_its_destroy_reads() -> void:
	# Printed rank 8, field rank 6 under the monster's -2: the destroy can
	# take it, so the MINUS ZERO cost is preferred.
	var monster := Real.instance(KG_015)
	monster["effect_script"] = RANK_SHIFT_015
	var bot := _make_bot(
		{"current_monster": monster, "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN"), Real.instance(MZ_INVADE_1)]},
		{"monster_zone": 2, "zone_cards": {4: Cards.battle(8, 6000, "BIG")}})
	assert_int(bot.find_invade_card_with_steps(_me(bot), 1)).is_equal(1)


func test_017_no_preference_when_the_rage_floor_holds() -> void:
	# The opponent's EBP05-005 keeps their Rage at 3 on our turn while it
	# dominates: the reduction does nothing, so the cost choice stays generic.
	var opts := {"current_monster": Real.instance(KG_017), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN"), Real.instance(MZ_INVADE_1)]}
	var held := _make_bot(opts.duplicate(true),
		{"current_monster": Real.instance(GODZILLA_005), "monster_zone": 3, "rage": 3})
	assert_int(held.find_invade_card_with_steps(_me(held), 1)).is_equal(0)
	var effect := held.effect_handler.get_effect(_me(held).current_monster)
	assert_bool(effect.bot_can_fulfill_on_when_invading(_me(held), _opp(held), held.effect_handler)).is_false()
	var above := _make_bot(opts.duplicate(true),
		{"current_monster": Real.instance(GODZILLA_005), "monster_zone": 3, "rage": 4})
	assert_int(above.find_invade_card_with_steps(_me(above), 1)).is_equal(1)
	assert_bool(effect.bot_can_fulfill_on_when_invading(_me(above), _opp(above), above.effect_handler)).is_true()


func test_017_no_preference_when_rage_reduction_is_prevented() -> void:
	# EBP03-004 (<Awakening4>) stops the opponent's effects from reducing
	# its owner's Rage on our turn.
	var bot := _make_bot(
		{"current_monster": Real.instance(KG_017), "monster_zone": 2,
			"hand": [Cards.battle(1, 5000, "PLAIN"), Real.instance(MZ_INVADE_1)]},
		{"current_monster": Real.instance(RAGE_GUARD_004), "monster_zone": 4, "rage": 2})
	assert_int(bot.find_invade_card_with_steps(_me(bot), 1)).is_equal(0)


func test_015_cannot_fulfill_without_a_destroy_target() -> void:
	var bot := _make_bot(
		{"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Real.instance(MZ_INVADE_1)]},
		{"monster_zone": 2, "zone_cards": {4: Cards.battle(7, 6000, "HIGH")}})
	var effect := bot.effect_handler.get_effect(_me(bot).current_monster)
	assert_bool(effect.bot_can_fulfill_on_when_invading(_me(bot), _opp(bot), bot.effect_handler)).is_false()


func test_kaiju_offers_the_preferred_invasion_cost() -> void:
	# The planner's classic cost pick (lowest sort value) spends the vanilla
	# battle card; the preferred MINUS ZERO cost must be a candidate too, so
	# the search can weigh the destroy it fires. Rollouts rebuild cards from
	# CardData: real cards only.
	var state := States.make_state({"current_player_id": 1,
		"p0": {"monster_zone": 2, "zone_cards": {4: Real.instance(VANILLA, 1)},
			"main_deck": [Real.instance(VANILLA, 2)]},
		"p1": {"current_monster": Real.instance(KG_015), "monster_zone": 2,
			"hand": [Real.instance(VANILLA), Real.instance(MZ_INVADE_1)],
			"main_deck": [Real.instance(VANILLA, 3)]}})
	state.turn_number = 3
	var bot := BotPlayer.new()
	bot.bot_player_id = 1
	bot.config = BotConfig.kaiju()
	bot.game_state = state
	var planner := KaijuPlanner.new(bot)
	var rollout := KaijuRollout.new(KaijuRollout.snapshot(state), 1, bot.config)
	var invade_indices: Array[int] = []
	for cand in planner._enumerate_candidates(rollout, 1, bot.config):
		if cand["action"] == CardEnums.ActionType.INVADE:
			invade_indices.append(cand["params"]["hand_index"])
	rollout.release()
	assert_array(invade_indices).contains_exactly_in_any_order([0, 1])


# --- Gravity Beam Rage guard (hunterdurbin/godzilla-sim-issue-tracker#80) ----


func test_062_cannot_fulfill_when_the_rage_floor_holds() -> void:
	# The opponent's EBP05-005 keeps their Rage at 3 on our turn while it
	# dominates: halving 3 would take 1, the floor takes it back.
	var held := _make_bot({"hand": [Real.instance(GRAVITY_BEAM)]},
		{"current_monster": Real.instance(GODZILLA_005), "monster_zone": 3, "rage": 3})
	var effect := held.effect_handler.get_effect(_me(held).hand[0])
	assert_bool(effect.bot_can_fulfill_on_enter(_me(held), _opp(held), held.effect_handler)).is_false()
	# Rage 4: halving takes 2, the floor lets 1 through.
	var above := _make_bot({"hand": [Real.instance(GRAVITY_BEAM)]},
		{"current_monster": Real.instance(GODZILLA_005), "monster_zone": 3, "rage": 4})
	assert_bool(effect.bot_can_fulfill_on_enter(_me(above), _opp(above), above.effect_handler)).is_true()


func test_062_cannot_fulfill_when_rage_reduction_is_prevented() -> void:
	# EBP03-004 (<Awakening4>) stops the opponent's effects from reducing
	# its owner's Rage.
	var bot := _make_bot({"hand": [Real.instance(GRAVITY_BEAM)]},
		{"current_monster": Real.instance(RAGE_GUARD_004), "monster_zone": 4, "rage": 4})
	var effect := bot.effect_handler.get_effect(_me(bot).hand[0])
	assert_bool(effect.bot_can_fulfill_on_enter(_me(bot), _opp(bot), bot.effect_handler)).is_false()


func test_062_without_a_handler_reads_the_printed_rage() -> void:
	var bot := _make_bot({"hand": [Real.instance(GRAVITY_BEAM)]}, {"rage": 2})
	var effect := bot.effect_handler.get_effect(_me(bot).hand[0])
	assert_bool(effect.bot_can_fulfill_on_enter(_me(bot), _opp(bot))).is_true()
	var low := _make_bot({"hand": [Real.instance(GRAVITY_BEAM)]}, {"rage": 1})
	assert_bool(effect.bot_can_fulfill_on_enter(_me(low), _opp(low))).is_false()


func test_062_scoring_penalises_the_held_rage() -> void:
	# The card scorer passes its EffectHandler to the on_enter hint: against
	# the floor, -062 loses exactly the unfulfilled-trigger penalty.
	var bot := _make_bot({"hand": [Real.instance(GRAVITY_BEAM)]},
		{"current_monster": Real.instance(GODZILLA_005), "monster_zone": 3, "rage": 3})
	var card: Dictionary = _me(bot).hand[0]
	var checked: int = bot._score_card(card, _me(bot), _opp(bot), false, false)
	bot.config.use_activation_check = false
	var unchecked: int = bot._score_card(card, _me(bot), _opp(bot), false, false)
	assert_int(checked).is_equal(unchecked - bot.config.unfulfilled_trigger_penalty)


# --- Rage -1 hints vs floor / prevention (hunterdurbin/godzilla-sim-issue-tracker#92)
# On the bot's turn the opponent's <Opponent's Turn> floor (EBP05-005 at
# Rage 3) and prevention (EBP03-004 <Awakening4>) are active: an <Enter> or
# <When Invading> -1 resolving now takes nothing.


func _floor_opp(rage: int) -> Dictionary:
	return {"current_monster": Real.instance(GODZILLA_005), "monster_zone": 3, "rage": rage}


func _guard_opp() -> Dictionary:
	return {"current_monster": Real.instance(RAGE_GUARD_004), "monster_zone": 4, "rage": 4}


func _enter_hint(card_id: String, opponent_opts: Dictionary, with_handler: bool = true) -> bool:
	var bot := _make_bot({"hand": [Real.instance(card_id)]}, opponent_opts)
	var effect := bot.effect_handler.get_effect(_me(bot).hand[0])
	if not with_handler:
		return effect.bot_can_fulfill_on_enter(_me(bot), _opp(bot))
	return effect.bot_can_fulfill_on_enter(_me(bot), _opp(bot), bot.effect_handler)


func _invading_hint(opponent_opts: Dictionary, with_handler: bool = true) -> bool:
	var bot := _make_bot({"current_monster": Real.instance(GODZILLA_ESD02_005), "monster_zone": 2},
		opponent_opts)
	var effect := bot.effect_handler.get_effect(_me(bot).current_monster)
	if not with_handler:
		return effect.bot_can_fulfill_on_when_invading(_me(bot), _opp(bot))
	return effect.bot_can_fulfill_on_when_invading(_me(bot), _opp(bot), bot.effect_handler)


func test_034_enter_hint_respects_floor_and_prevention() -> void:
	assert_bool(_enter_hint(JET_JAGUAR_034, _floor_opp(3))).is_false()
	assert_bool(_enter_hint(JET_JAGUAR_034, _floor_opp(4))).is_true()
	assert_bool(_enter_hint(JET_JAGUAR_034, _guard_opp())).is_false()


func test_042_enter_hint_respects_floor_and_prevention() -> void:
	assert_bool(_enter_hint(MOTHRA_042, _floor_opp(3))).is_false()
	assert_bool(_enter_hint(MOTHRA_042, _floor_opp(4))).is_true()
	assert_bool(_enter_hint(MOTHRA_042, _guard_opp())).is_false()


func test_esd02_005_when_invading_hint_respects_floor_and_prevention() -> void:
	assert_bool(_invading_hint(_floor_opp(3))).is_false()
	assert_bool(_invading_hint(_floor_opp(4))).is_true()
	assert_bool(_invading_hint(_guard_opp())).is_false()


func test_rage_minus_one_hints_without_a_handler_read_the_printed_rage() -> void:
	for card_id: String in [JET_JAGUAR_034, MOTHRA_042]:
		assert_bool(_enter_hint(card_id, _floor_opp(3), false)).is_true()
		assert_bool(_enter_hint(card_id, {"rage": 0}, false)).is_false()
	assert_bool(_invading_hint(_floor_opp(3), false)).is_true()
	assert_bool(_invading_hint({"rage": 0}, false)).is_false()


func _revenge_hint(opponent_opts: Dictionary) -> bool:
	var bot := _make_bot({"hand": [Real.instance(MOTHRA_060)]}, opponent_opts)
	var effect := bot.effect_handler.get_effect(_me(bot).hand[0])
	return effect.bot_can_fulfill_on_revenge(_me(bot), _opp(bot))


func test_060_revenge_hint_ignores_the_opponent_turn_floor() -> void:
	# Deliberate (hunterdurbin/godzilla-sim-issue-tracker#92): the floor and
	# prevention are <Opponent's Turn>, off on the turn -060 is usually
	# destroyed, so its <Revenge> hint reads the printed Rage.
	assert_bool(_revenge_hint(_floor_opp(3))).is_true()
	assert_bool(_revenge_hint(_guard_opp())).is_true()


# --- Godzilla Tower zone bonus ------------------------------------------------


func test_tower_zone_bonus_counts_monster_column_and_nearest_card() -> void:
	# Opponent monster in zone 3 (index 2): our zones 3 and 8 (2, 7) share its
	# column. Their zone 6 (index 5) card faces our zone 1 (index 0).
	var bot := _make_bot({"monster_zone": 4},
		{"monster_zone": 3, "zone_cards": {5: Cards.battle(5, 9000, "BIG"), 7: Cards.battle(2, 2000, "SMALL")}})
	var effect := bot.effect_handler.get_effect(Real.instance(TOWER))
	var me := _me(bot)
	var opp := _opp(bot)
	assert_int(effect.get_bot_zone_cp_bonus(me, opp, 0, bot.effect_handler)).is_equal(9000)
	# Monster column: +3000, plus the nearest facing card (their zone 8).
	assert_int(effect.get_bot_zone_cp_bonus(me, opp, 2, bot.effect_handler)).is_equal(5000)
	assert_int(effect.get_bot_zone_cp_bonus(me, opp, 7, bot.effect_handler)).is_equal(5000)
	assert_int(effect.get_bot_zone_cp_bonus(me, opp, 4, bot.effect_handler)).is_equal(0)


func test_picker_puts_tower_where_it_gains_most() -> void:
	var bot := _make_bot({"monster_zone": 4},
		{"monster_zone": 3, "zone_cards": {5: Cards.battle(5, 9000, "BIG"), 7: Cards.battle(2, 2000, "SMALL")}})
	var valid: Array[int] = [0, 1, 2, 6, 7]
	assert_int(bot._pick_battle_zone(valid, _me(bot), _opp(bot), Real.instance(TOWER))).is_equal(0)


func test_picker_prefers_monster_column_when_it_gains_most() -> void:
	var bot := _make_bot({"monster_zone": 4},
		{"monster_zone": 3, "zone_cards": {5: Cards.battle(5, 4000, "MID"), 7: Cards.battle(2, 2000, "SMALL")}})
	var valid: Array[int] = [0, 1, 2, 6, 7]
	var zone := bot._pick_battle_zone(valid, _me(bot), _opp(bot), Real.instance(TOWER))
	assert_bool(zone in [2, 7]).is_true()


# --- Hand dump (empty-hand payoffs) -------------------------------------------


func _dump_state(monster_id: String) -> GameState:
	# Our monster in zone 3; theirs in zone 4, so rank-2 battle cards play.
	var state := States.make_state({"current_player_id": 1,
		"p0": {"monster_zone": 4, "main_deck": [Real.instance(VANILLA, 5)]},
		"p1": {"current_monster": Real.instance(monster_id), "monster_zone": 3,
			"hand": [Real.instance(VANILLA, 1), Real.instance(VANILLA, 2), Real.instance(VANILLA, 3)],
			"main_deck": [Real.instance(VANILLA, 4)]}})
	state.turn_number = 9
	return state


func _kaiju_bot(state: GameState) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.bot_player_id = 1
	bot.config = BotConfig.kaiju()
	bot.game_state = state
	return bot


func test_empty_hand_payoff_detected_from_monster_zones_and_hand() -> void:
	var with_005 := KaijuRollout.new(KaijuRollout.snapshot(_dump_state("EBP05-005")), 1, BotConfig.kaiju())
	var planner := KaijuPlanner.new(_kaiju_bot(with_005.state()))
	assert_bool(planner._has_empty_hand_payoff(with_005.tm.effect_handler, with_005.state().players[1])).is_true()
	with_005.release()

	var state := _dump_state("EBP05-003")
	state.players[1].hand.append(Real.instance("EBP05-030"))
	var with_030 := KaijuRollout.new(KaijuRollout.snapshot(state), 1, BotConfig.kaiju())
	assert_bool(planner._has_empty_hand_payoff(with_030.tm.effect_handler, with_030.state().players[1])).is_true()
	with_030.release()

	var plain := KaijuRollout.new(KaijuRollout.snapshot(_dump_state("EBP05-003")), 1, BotConfig.kaiju())
	assert_bool(planner._has_empty_hand_payoff(plain.tm.effect_handler, plain.state().players[1])).is_false()
	plain.release()


func test_dump_line_spends_the_whole_hand() -> void:
	var state := _dump_state("EBP05-005")
	var bot := _kaiju_bot(state)
	var planner := KaijuPlanner.new(bot)
	var line: Dictionary = await planner._dump_hand_line(bot, KaijuRollout.snapshot(state), 1, "mid")
	assert_bool(line.has("steps")).is_true()
	# Invade first (its cost is one of the cards), then the other two plays.
	var actions: Array = line["steps"].map(func(step: Dictionary) -> int: return step["action"])
	assert_array(actions).contains_exactly([CardEnums.ActionType.INVADE,
			CardEnums.ActionType.PLAY_BATTLE, CardEnums.ActionType.PLAY_BATTLE])
	assert_bool(line.has("snap")).is_true()


func test_dump_line_gives_up_when_the_hand_cannot_empty() -> void:
	# Rank-7 battle cards are unplayable with their monster in zone 4: the
	# one invasion takes one of them, the other stays.
	var state := _dump_state("EBP05-005")
	state.players[1].hand.append(Real.instance("EBP05-030"))
	state.players[1].hand.append(Real.instance("EBP05-030", 1))
	var bot := _kaiju_bot(state)
	var planner := KaijuPlanner.new(bot)
	var line: Dictionary = await planner._dump_hand_line(bot, KaijuRollout.snapshot(state), 1, "mid")
	assert_bool(line.has("steps")).is_false()
	assert_int(line["expansions"]).is_greater(0)


func test_picker_keeps_zone_8_blocker_over_tower_bonus() -> void:
	# Opponent monster in zone 5: the proactive zone-8 defense wins.
	var bot := _make_bot({"monster_zone": 4},
		{"monster_zone": 5, "zone_cards": {5: Cards.battle(5, 9000, "BIG")}})
	var valid: Array[int] = [0, 1, 2, 6, 7]
	assert_int(bot._pick_battle_zone(valid, _me(bot), _opp(bot), Real.instance(TOWER))).is_equal(7)


func test_easy_bot_ignores_tower_bonus() -> void:
	# EASY skips column heuristics (consider_column_tags = false): the Tower
	# lands wherever a plain card would, same RNG draw for draw.
	var bot := _make_bot({"monster_zone": 4},
		{"monster_zone": 3, "zone_cards": {5: Cards.battle(5, 9000, "BIG")}})
	bot.config = BotConfig.easy()
	var valid: Array[int] = [0, 1, 2, 6, 7]
	seed(4242)
	var plain := bot._pick_battle_zone(valid, _me(bot), _opp(bot), Cards.battle(4, 0, "PLAIN"))
	seed(4242)
	var tower := bot._pick_battle_zone(valid, _me(bot), _opp(bot), Real.instance(TOWER))
	assert_int(tower).is_equal(plain)
