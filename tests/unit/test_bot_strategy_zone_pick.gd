extends GdUnitTestSuite

## The bot indicates the strategy zone of a strategy card it plays (rule
## 10.5.2.1.3, hunterdurbin/godzilla-sim-issue-tracker#189): the first free
## one, so the host can validate the pick like a player's.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")


## Bot is player 1 (BotPlayer default); player 0 is the opponent.
func _make_bot(bot_opts: Dictionary) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = BotConfig.hard()
	bot.game_state = States.make_state({"current_player_id": 1, "p1": bot_opts})
	var session := States.make_session(bot.game_state)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	return bot


func test_bot_strategy_play_names_the_first_free_strategy_zone() -> void:
	var bot := _make_bot({"hand": [Cards.strategy(1, "PLAY-ME")], "monster_zone": 3,
			"strategy_zones": [Cards.strategy(1, "HELD")]})
	var me: PlayerState = bot.game_state.players[1]
	var opp: PlayerState = bot.game_state.players[0]
	var result := bot._decide_best_card_play([CardEnums.ActionType.PLAY_STRATEGY], me, opp, false, false)
	assert_array(result).is_equal([CardEnums.ActionType.PLAY_STRATEGY,
			{"hand_index": 0, "strategy_index": 1}])
	assert_bool(bot.rules_engine.validate_action(bot.game_state, result[0], result[1])).is_true()
