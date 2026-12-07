extends GdUnitTestSuite

## Column-dependent zone picks use the facing column (rule 4.4.5.4;
## CardEffect.get_opponent_column_zones), not the opponent's same-index zone
## (hunterdurbin/godzilla-sim-issue-tracker#64).

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const COLUMN_PROBE := "res://tests/fixtures/effects/column_battle_probe.gd"
const GODZILLA_1974 := "EBP01-006" # monster: destroys rank <= 5 cards facing it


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


func _probe_card(script_path: String = COLUMN_PROBE) -> Dictionary:
	var card := Cards.battle(3, 4000, "COL-PROBE")
	card["effect_script"] = script_path
	return card


func test_opponent_column_zones_match_rule_4_4_5_4() -> void:
	# 4.4.5.4: a player's zone 1 ↔ opponent's zones 5 and 6; zone 2 ↔ 4 and 7;
	# zones 3 and 8 ↔ 3 and 8 (0-indexed below). The relation is symmetric.
	var expected := {0: [4, 5], 1: [3, 6], 2: [2, 7], 3: [1], 4: [0], 5: [0], 6: [1], 7: [2, 7]}
	for z: int in expected:
		var got := CardEffect.get_opponent_column_zones(z)
		got.sort()
		assert_array(got).is_equal(expected[z])
		for other in got:
			assert_bool(z in CardEffect.get_opponent_column_zones(other)).is_true()


func test_column_battle_picks_zone_facing_opponent_card() -> void:
	# Opponent's card in their zone 6 (idx 5) faces our zone 1 (idx 0), not
	# our zone 6. Bot monster in zone 2 (idx 1); its crush zones (idx 2, 3)
	# are not valid.
	var bot := _make_bot({"monster_zone": 2},
		{"monster_zone": 2, "zone_cards": {5: Cards.battle(2, 2000, "FACED")}})
	var valid: Array[int] = [5, 0]
	var me: PlayerState = bot.game_state.players[1]
	var opp: PlayerState = bot.game_state.players[0]
	assert_int(bot._pick_battle_zone(valid, me, opp, _probe_card())).is_equal(0)


func test_column_battle_skips_same_index_zone_that_faces_nothing() -> void:
	# Opponent's card in their zone 4 (idx 3) faces our zone 2 (idx 1), which
	# is not valid: no valid zone faces a card, so our zone 4 (idx 3) earns
	# no column pick and the generic priority decides (behind the monster
	# rule does not apply: opponent beyond zone 4).
	var bot := _make_bot({"monster_zone": 1},
		{"monster_zone": 5, "zone_cards": {3: Cards.battle(2, 2000, "OFF")}})
	var valid: Array[int] = [3, 5, 7]
	var me: PlayerState = bot.game_state.players[1]
	var opp: PlayerState = bot.game_state.players[0]
	var probe_zone := bot._pick_battle_zone(valid, me, opp, _probe_card())
	var plain_zone := bot._pick_battle_zone(valid, me, opp, Cards.battle(3, 4000, "PLAIN"))
	assert_int(probe_zone).is_equal(plain_zone)


func test_monster_column_battle_score_counts_cards_facing_the_monster() -> void:
	# EBP01-006 destroys only the opponent's cards facing its own zone: two
	# cards in its column (their zones 3 and 8) outscore two cards elsewhere.
	var facing := _make_bot({"monster_zone": 3},
		{"monster_zone": 2, "zone_cards": {2: Cards.battle(2, 2000, "A"), 7: Cards.battle(2, 2000, "B")}})
	var elsewhere := _make_bot({"monster_zone": 3},
		{"monster_zone": 2, "zone_cards": {0: Cards.battle(2, 2000, "A"), 4: Cards.battle(2, 2000, "B")}})
	var card := Real.instance(GODZILLA_1974)
	var facing_score := facing._score_card(card, facing.game_state.players[1], facing.game_state.players[0], false, false)
	var elsewhere_score := elsewhere._score_card(card, elsewhere.game_state.players[1], elsewhere.game_state.players[0], false, false)
	assert_int(facing_score).is_greater(elsewhere_score)


# --- EBP02-073 Bloody Chainsaw in play (hunterdurbin/godzilla-sim-issue-tracker#97) ---
# "<Your Turn> Whenever you play a battle card, <Destroy> all of your
# opponent's rank 6 or lower battle cards in the same column as that battle
# card." The bot places a battle card where that destroys most.

const CHAINSAW := "EBP02-073"


## Bot monster in zone 1, opponent's in zone 3: no behind-the-monster or
## zone-8 rule applies; the priority table puts our zone 6 (idx 5) before
## zone 4 (idx 3). Crush zones (idx 1, 2) are not offered.
func _chainsaw_bot(opp_zone_cards: Dictionary, with_chainsaw: bool = true) -> BotPlayer:
	var strategies: Array = [Real.instance(CHAINSAW)] if with_chainsaw else []
	return _make_bot({"monster_zone": 1, "strategy_zones": strategies},
		{"monster_zone": 3, "zone_cards": opp_zone_cards})


func _pick(bot: BotPlayer, valid: Array[int]) -> int:
	return bot._pick_battle_zone(valid, bot.game_state.players[1], bot.game_state.players[0],
			Cards.battle(3, 4000, "PLAIN"))


func test_chainsaw_places_battle_card_facing_a_destroyable_card() -> void:
	# Our zone 4 (idx 3) faces the opponent's zone 2 (idx 1), 4.4.5.4.
	var valid: Array[int] = [3, 5]
	var cards := {1: Cards.battle(6, 2000, "FACED")}
	assert_int(_pick(_chainsaw_bot(cards, false), valid)).is_equal(5)
	assert_int(_pick(_chainsaw_bot(cards), valid)).is_equal(3)


func test_chainsaw_ignores_a_card_above_rank_6() -> void:
	var valid: Array[int] = [3, 5]
	assert_int(_pick(_chainsaw_bot({1: Cards.battle(7, 2000, "BIG")}), valid)).is_equal(5)


func test_chainsaw_prefers_the_zone_destroying_most() -> void:
	# Our zone 1 (idx 0) faces their zones 5 and 6 (idx 4, 5): one card;
	# our zone 2 (idx 1) faces their zones 4 and 7 (idx 3, 6): two cards.
	# The priority table shuffles zones 1-3 at monster zone 5, so repeat.
	for i in range(8):
		var bot := _make_bot({"monster_zone": 5, "strategy_zones": [Real.instance(CHAINSAW)]},
			{"monster_zone": 6, "zone_cards": {
				4: Cards.battle(2, 2000, "ONE"),
				3: Cards.battle(2, 2000, "TWO_A"), 6: Cards.battle(2, 2000, "TWO_B")}})
		var valid: Array[int] = [0, 1]
		assert_int(_pick(bot, valid)).is_equal(1)


func test_chainsaw_zone_not_reserved_by_a_zone_preferring_card() -> void:
	# A zone-preferring card in hand (the column probe) must not reserve the
	# Chainsaw zone away from the higher-scoring plain card actually played.
	# Their zone 4 (idx 3) faces only our zone 2 (idx 1).
	var bot := _make_bot({"monster_zone": 3, "strategy_zones": [Real.instance(CHAINSAW)]},
		{"monster_zone": 2, "zone_cards": {3: Cards.battle(6, 2000, "FACED")}})
	var me: PlayerState = bot.game_state.players[1]
	var opp: PlayerState = bot.game_state.players[0]
	var probe := Cards.battle(1, 1000, "PREF")
	probe["effect_script"] = COLUMN_PROBE
	me.hand.append(probe)
	me.hand.append(Cards.battle(1, 30000, "STRONG"))
	var play := bot._decide_best_card_play([CardEnums.ActionType.PLAY_BATTLE], me, opp, false, false)
	assert_int(play[1]["hand_index"]).is_equal(1)
	assert_int(play[1]["zone_index"]).is_equal(1)
