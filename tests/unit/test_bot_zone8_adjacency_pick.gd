extends GdUnitTestSuite

## The bot's opponent-zone pick for a destroy-zone-and-adjacent effect
## (hunterdurbin/godzilla-sim-issue-tracker#193): when the effect reaches
## every battle card (CardEnums.Whose.ANY; no card today), centring on the
## opponent's zone 8 also destroys the bot's own zone 8 (4.4.5.2), which the
## pick counts as a loss. An opponent-only destroy (EBP01-064, ESD02-015)
## does not.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const MEGAGUIRUS := "EBP01-064" # mode 2: zone + adjacent, opponent's battle cards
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


func _pick(bot: BotPlayer, card: Dictionary, prompt: String) -> int:
	var out := {"pick": -1}
	await bot.effect_handler.check_timing.run_effect(1, card,
		func() -> void: out["pick"] = bot.pick_zone_target(0, [0, 1, 2, 3, 4, 5, 6, 7] as Array[int], prompt))
	return out["pick"]


## A destroy-zone-and-adjacent card that reaches every battle card.
class AnyCardsDestroyer:
	extends CardEffect

	func get_bot_destroy_whose(_prompt: String) -> CardEnums.Whose:
		return CardEnums.Whose.ANY


func test_any_cards_destroy_counts_the_bots_own_zone_8_as_lost() -> void:
	var bot := _make_bot()
	var card := Cards.battle(5, 3000, "ANY-DESTROYER")
	card["effect_script"] = "test://bot_zone8_any_cards_destroyer"
	bot.effect_handler.registry.register_for_test("test://bot_zone8_any_cards_destroyer",
			AnyCardsDestroyer.new(), ["get_bot_destroy_whose"])
	assert_int(await _pick(bot, card, "ANY_PROMPT")).is_equal(5)


func test_opponent_only_destroy_ignores_the_bots_own_zone_8() -> void:
	assert_int(await _pick(_make_bot(), Real.instance(RAMPAGE), "STR_EFF_ESD02_015_PROMPT")).is_equal(7)
	assert_int(await _pick(_make_bot(), Real.instance(MEGAGUIRUS), "STR_EFF_EBP01_064_PROMPT")).is_equal(7)


## Raises the opponent's battle cards' field rank by `delta`.
class FieldRankShifter:
	extends CardEffect
	var delta: int = 0

	func get_opponent_field_rank_modifier(_ctx: EffectContext) -> int:
		return delta


## A bot board for the generic opponent-zone pick: player 0's zones 8 and
## 6 hold `opp_8_cp` and `opp_6_cp` (rank 2); the bot's own zone 8 holds a
## rank-2, 3000 CP card. Player 0's monster may shift the bot's field ranks.
func _make_picker_bot(opp_8_cp: int, opp_6_cp: int, own_rank_shift: int = 0) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = BotConfig.hard()
	var monster := Cards.monster(1, 5000, [], "OPP-MON")
	monster["effect_script"] = "test://bot_zone8_field_rank_shifter"
	bot.game_state = States.make_state({"current_player_id": 1,
		"p0": {"monster_zone": 2, "current_monster": monster, "zone_cards": {
			7: Cards.battle(2, opp_8_cp, "OPP-8"), 5: Cards.battle(2, opp_6_cp, "OPP-6")}},
		"p1": {"monster_zone": 3, "zone_cards": {7: Cards.battle(2, 3000, "OWN-8")}},
	})
	var session := States.make_session(bot.game_state)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	var shifter := FieldRankShifter.new()
	shifter.delta = own_rank_shift
	bot.effect_handler.registry.register_for_test("test://bot_zone8_field_rank_shifter", shifter,
			["get_opponent_field_rank_modifier"])
	return bot


func _generic_pick(bot: BotPlayer, max_rank: int, whose: CardEnums.Whose) -> int:
	var players := bot.game_state.players
	return bot._pick_opponent_zone_target([0, 1, 2, 3, 4, 5, 6, 7] as Array[int],
			players[1], players[0], max_rank, whose)


func test_yours_only_destroy_scores_no_opponent_card() -> void:
	# Only the bot's own zone 8 is reached (from their zone 8): their 5000
	# there is not destroyed, so their zone 6 (nothing lost) wins.
	assert_int(_generic_pick(_make_picker_bot(5000, 1000), -1, CardEnums.Whose.YOURS)).is_equal(5)


func test_rank_cap_reads_the_bots_own_field_rank() -> void:
	# Printed rank 2 is under the cap 4, but field rank 7 is over it: the
	# bot's zone 8 card survives, so their 3000 zone 8 wins over their 2000.
	assert_int(_generic_pick(_make_picker_bot(3000, 2000, 5), 4, CardEnums.Whose.ANY)).is_equal(7)
	# Unshifted, it is lost: their zone 8 nets 0.
	assert_int(_generic_pick(_make_picker_bot(3000, 2000), 4, CardEnums.Whose.ANY)).is_equal(5)
