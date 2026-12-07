extends GdUnitTestSuite

## Column-dependent zone picks use the facing column (rule 4.4.5.4;
## CardEffect.get_opponent_column_zones), not the opponent's same-index zone
## (hunterdurbin/godzilla-sim-issue-tracker#64).

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const COLUMN_PROBE := "res://tests/fixtures/effects/column_battle_probe.gd"
const MONSTER_SELF_PROBE := "res://tests/fixtures/effects/column_monster_self_probe.gd"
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


func test_monster_self_prefers_own_monster_column() -> void:
	# Own column of our zone 4 (idx 3) is our zone 7 (idx 6), 4.4.5.4 /
	# CardEffect.get_column_zones — not the opponent-side indices [1].
	var bot := _make_bot({"monster_zone": 4},
		{"monster_zone": 2})
	var valid: Array[int] = [1, 6, 7]
	var me: PlayerState = bot.game_state.players[1]
	var opp: PlayerState = bot.game_state.players[0]
	assert_int(bot._pick_battle_zone(valid, me, opp, _probe_card(MONSTER_SELF_PROBE))).is_equal(6)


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
