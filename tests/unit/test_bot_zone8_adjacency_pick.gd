extends GdUnitTestSuite

## The bot's opponent-zone pick for a destroy-zone-and-adjacent effect
## (hunterdurbin/godzilla-sim-issue-tracker#193): when the effect reaches
## every battle card (EBP01-064, CardEnums.Whose.ANY), centring on the
## opponent's zone 8 also destroys the bot's own zone 8 (4.4.5.2), which the
## pick counts as a loss. An opponent-only destroy does not.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const MEGAGUIRUS := "EBP01-064" # mode 2: zone + adjacent, every battle card
const RAMPAGE := "ESD02-015" # zone + adjacent, opponent's battle cards


## Bot is player 1; player 0 is the opponent. Their zone 8 holds 3000 CP,
## their zone 6 2000; the bot's own zone 8 holds 3000 CP.
func _make_bot() -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = BotConfig.hard()
	bot.game_state = States.make_state({"current_player_id": 1,
		"p0": {"monster_zone": 2, "zone_cards": {
			7: Cards.battle(2, 3000, "OPP-8"), 5: Cards.battle(2, 2000, "OPP-6")}},
		"p1": {"monster_zone": 3, "zone_cards": {7: Cards.battle(5, 3000, "OWN-8")}},
	})
	var session := States.make_session(bot.game_state)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	return bot


func _pick(bot: BotPlayer, card_id: String, prompt: String) -> int:
	var out := {"pick": -1}
	await bot.effect_handler.check_timing.run_effect(1, Real.instance(card_id),
		func() -> void: out["pick"] = bot.pick_zone_target(0, [0, 1, 2, 3, 4, 5, 6, 7] as Array[int], tr(prompt)))
	return out["pick"]


func test_any_cards_destroy_counts_the_bots_own_zone_8_as_lost() -> void:
	assert_int(await _pick(_make_bot(), MEGAGUIRUS, "STR_EFF_EBP01_064_PROMPT")).is_equal(5)


func test_opponent_only_destroy_ignores_the_bots_own_zone_8() -> void:
	assert_int(await _pick(_make_bot(), RAMPAGE, "STR_EFF_ESD02_015_PROMPT")).is_equal(7)
