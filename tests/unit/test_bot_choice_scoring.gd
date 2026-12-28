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


## The bot (p1) with an Evolution card in zone 2 and a card it evolves into in
## its deck; `blocked`: its monster stands in that zone.
func _evolving_bot(blocked: bool) -> BotPlayer:
	var base := Cards.battle(2, 2000, "BASE")
	base["evolution_rank"] = 5
	base["evolution_trait"] = CardEnums.CardTrait.MOTHRA
	var bot := BotPlayer.new()
	bot.game_state = States.make_state({"allow_illegal": true, "p1": {"zone_cards": {1: base},
			"monster_zone": 2 if blocked else 4,
			"main_deck": [Cards.battle(1, 1000, "OTHER"), Cards.battle(3, 3000, "TARGET", [CardEnums.CardTrait.MOTHRA])]}})
	bot.effect_handler = States.make_session(bot.game_state)["effect_handler"]
	return bot


func test_options_without_facts_take_the_first() -> void:
	assert_int(_make_bot()._score_choice_options(["Yes", "No"])).is_equal(0)


func test_the_option_text_decides_nothing() -> void:
	# The Rage option alone has a value, whatever the texts promise.
	var bot := _make_bot({"rage": 4, "zone_cards": {2: Cards.battle(4)}})
	bot.effect_handler.choice_option_facts = [{}, {"reduces_opponent_rage": 1}]
	assert_int(bot._score_choice_options(["Destroy all battle cards", "Skip"])).is_equal(1)
	bot.effect_handler.choice_option_facts = []
	assert_int(bot._score_choice_options(["Skip", "Destroy all battle cards"])).is_equal(0)


## Asked whether to search its deck for an Evolve, whatever its pick mode the
## bot searches, except into a zone the card found can't be played into
## (hunterdurbin/godzilla-sim-issue-tracker#328). It draws no random number.
func test_bot_declines_only_a_blocked_evolve(blocked: bool, pick_mode: int,
		test_parameters := [[true, 0], [true, 1], [true, 2], [false, 0], [false, 1], [false, 2]]) -> void:
	var bot := _evolving_bot(blocked)
	bot.config.choice_pick_mode = pick_mode
	var input := SignalPlayerInput.new()
	bot.player_input = input
	bot.effect_handler.input = input
	bot.effect_handler.mover.input = input
	var answers: Array[int] = []
	var searches: Array[String] = []
	input.choice_requested.connect(bot._on_choice_requested)
	input.deck_search_requested.connect(func(_pid: int, _matching: Array[Dictionary], _all: Array[Dictionary],
			prompt: String, _skip: bool) -> void:
		searches.append(prompt)
		input.resolve_deck_search(1, {}))
	input.decision_settled.connect(func(kind: String, _seat: int) -> void:
		if kind == "choice":
			answers.append(randi()))
	seed(418)
	var undrawn := randi()
	seed(418)

	await bot.effect_handler.perform_evolution(1, 1)

	assert_array(answers).is_equal([undrawn])
	assert_array(searches).is_equal([] if blocked else ["STR_EFF_SEARCH_EVOLVE_FMT[5]"])
	input.teardown()


## A KAIJU rollout answers the question as the live bot does and records it;
## the live bot replays both answers.
func test_kaiju_answers_the_search_question_and_the_bot_replays_it(blocked: bool,
		test_parameters := [[true], [false]]) -> void:
	var bot := _evolving_bot(blocked)
	var rollout := KaijuRolloutInput.new()
	rollout.policy = bot
	rollout.planner_player_id = 1
	bot.effect_handler.input = rollout
	bot.effect_handler.mover.input = rollout
	await bot.effect_handler.perform_evolution(1, 1)
	var recorded: Array = [{"m": "choice", "v": 1}] if blocked \
			else [{"m": "choice", "v": 0}, {"m": "deck_search", "v": "TARGET"}]
	assert_array(rollout.decision_log).is_equal(recorded)

	var live := _evolving_bot(blocked)
	var input := SignalPlayerInput.new()
	live.player_input = input
	live.effect_handler.input = input
	live.effect_handler.mover.input = input
	input.choice_requested.connect(live._on_choice_requested)
	input.deck_search_requested.connect(live._on_deck_search_requested)
	live._prime_scripted_decisions(rollout.decision_log)
	assert_bool(await live.effect_handler.perform_evolution(1, 1)).is_equal(not blocked)
	assert_array(live._scripted_decisions).is_empty()
	input.teardown()
	rollout.teardown()
