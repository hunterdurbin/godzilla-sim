extends GdUnitTestSuite

## BotPlayer._score_choice_options — the option scorer behind
## choice_pick_mode 2 (default/HARD), on what the options do
## (EffectHandler.choice_option_facts). Regression coverage for optional
## "you may" effects with a self-cost (EBP04-064 Jet Jaguar): the bot
## must be able to pick Skip when the payoff isn't there. Each card's own
## facts: test_bot_choice_language.gd.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")

const JET_JAGUAR_FACTS: Array[Dictionary] = [{"destroys_self": true, "reduces_opponent_rage": 3}, {}]


func _make_bot(opponent_opts: Dictionary = {}) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.game_state = States.make_state({"p0": opponent_opts})
	bot.effect_handler = States.make_session(bot.game_state)["effect_handler"]
	return bot  # bot_player_id defaults to 1, so p0 is the opponent


## The bot's pick among options doing `facts`; their texts say nothing.
func _pick(bot: BotPlayer, facts: Array[Dictionary]) -> int:
	var options: Array[String] = []
	for i in range(facts.size()):
		options.append("option %d" % i)
	bot.effect_handler.choice_option_facts = facts
	return bot._score_choice_options(options)


func test_self_destroy_skipped_when_opponent_has_no_rage() -> void:
	assert_int(_pick(_make_bot({"rage": 0}), JET_JAGUAR_FACTS)).is_equal(1)


func test_self_destroy_skipped_when_payoff_too_small() -> void:
	assert_int(_pick(_make_bot({"rage": 1}), JET_JAGUAR_FACTS)).is_equal(1)


func test_self_destroy_taken_when_opponent_rage_is_high() -> void:
	assert_int(_pick(_make_bot({"rage": 5}), JET_JAGUAR_FACTS)).is_equal(0)


func test_opponent_destruction_beats_an_option_of_no_value() -> void:
	var bot := _make_bot({"zone_cards": {2: Cards.battle(4)}})
	assert_int(_pick(bot, [{"destroys": 1, "max_rank": 4}, {}])).is_equal(0)
	assert_int(_pick(bot, [{}, {"destroys": 1, "max_rank": 4}])).is_equal(1)


func test_destroying_more_cards_scores_higher() -> void:
	var bot := _make_bot({"zone_cards": {2: Cards.battle(2)}})
	assert_int(_pick(bot, [{"destroys": 1}, {"destroys": 2}])).is_equal(1)
	assert_int(_pick(bot, [{"destroys": 3}, {"destroys_all": true}])).is_equal(1)


func test_up_to_count_prompt_takes_the_maximum(max_count: int, test_parameters := [[4], [5]]) -> void:
	# EffectHandler.choose_up_to_count: also past 3, wherever it is listed.
	var facts: Array[Dictionary] = []
	for n in range(max_count + 1):
		facts.append({"count": n})
	assert_int(_pick(_make_bot(), facts)).is_equal(max_count)
	facts.reverse()
	assert_int(_pick(_make_bot(), facts)).is_equal(0)


func test_options_without_facts_take_the_first() -> void:
	assert_int(_make_bot()._score_choice_options(["Yes", "No"])).is_equal(0)


func test_the_option_text_decides_nothing() -> void:
	# The Rage option alone has a value, whatever the texts promise.
	var bot := _make_bot({"rage": 4, "zone_cards": {2: Cards.battle(4)}})
	bot.effect_handler.choice_option_facts = [{}, {"reduces_opponent_rage": 1}]
	assert_int(bot._score_choice_options(["Destroy all battle cards", "Skip"])).is_equal(1)
	bot.effect_handler.choice_option_facts = []
	assert_int(bot._score_choice_options(["Skip", "Destroy all battle cards"])).is_equal(0)


## CardMover.perform_evolution's deck search for an Evolve whose zone can't
## be played into (hunterdurbin/godzilla-sim-issue-tracker#328,
## hunterdurbin/godzilla-sim-issue-tracker#341): the search gains nothing, so the bot answers "don't evolve". A
## playable Evolve it never declines: with nothing to pick it skips.
func test_bot_declines_only_a_blocked_evolve_search(decline: PlayerInput.SearchDecline,
		test_parameters := [
			[PlayerInput.SearchDecline.EVOLVE_BLOCKED],
			[PlayerInput.SearchDecline.EVOLVE],
		]) -> void:
	var bot := _make_bot()
	var input := SignalPlayerInput.new()
	bot.player_input = input
	input.deck_search_requested.connect(bot._on_deck_search_requested)

	var answer: Dictionary = await input.search_cards(1, [], [], "evolve", true, decline)

	assert_bool(PlayerInput.is_declined_search(answer)) \
		.is_equal(decline == PlayerInput.SearchDecline.EVOLVE_BLOCKED)
	input.teardown()


## A KAIJU rollout records "don't evolve" as its own value (a skip records
## ""), and the live bot replays it where the search offers a decline.
func test_kaiju_records_a_decline_and_the_bot_replays_it() -> void:
	var bot := _make_bot()
	var rollout := KaijuRolloutInput.new()
	rollout.policy = bot
	rollout.planner_player_id = 1
	var none: Array[Dictionary] = []
	var declined: Dictionary = rollout.search_cards(1, none, none, "evolve", true,
			PlayerInput.SearchDecline.EVOLVE_BLOCKED)
	var skipped: Dictionary = rollout.search_cards(1, none, none, "search", true,
			PlayerInput.SearchDecline.NONE)
	assert_bool(PlayerInput.is_declined_search(declined)).is_true()
	assert_dict(skipped).is_empty()
	assert_array(rollout.decision_log).is_equal([
		{"m": "deck_search", "v": BotPlayer.SCRIPTED_DECLINE},
		{"m": "deck_search", "v": ""},
	])

	var input := SignalPlayerInput.new()
	bot.player_input = input
	input.deck_search_requested.connect(bot._on_deck_search_requested)
	bot._prime_scripted_decisions([{"m": "deck_search", "v": BotPlayer.SCRIPTED_DECLINE}])
	var replayed: Dictionary = await input.search_cards(1, none, none, "evolve", true,
			PlayerInput.SearchDecline.EVOLVE)
	assert_bool(PlayerInput.is_declined_search(replayed)).is_true()
	# Where no decline is offered, a recorded one is not taken.
	bot._prime_scripted_decisions([{"m": "deck_search", "v": BotPlayer.SCRIPTED_DECLINE}])
	var plain: Dictionary = await input.search_cards(1, none, none, "search", true,
			PlayerInput.SearchDecline.NONE)
	assert_bool(PlayerInput.is_declined_search(plain)).is_false()
	input.teardown()
	rollout.teardown()
