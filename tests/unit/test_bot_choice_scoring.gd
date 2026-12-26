extends GdUnitTestSuite

## BotPlayer._score_choice_options — the keyword scorer behind
## choice_pick_mode 2 (default/HARD). Regression coverage for optional
## "you may" effects with a self-cost (EBP04-064 Jet Jaguar): the bot
## must be able to pick Skip when the payoff isn't there.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")

const JET_JAGUAR_OPTIONS: Array[String] = [
	"Destroy this card to reduce opponent's Rage by 3",
	"Skip",
]


func _make_bot(opponent_opts: Dictionary = {}) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.game_state = States.make_state({"p0": opponent_opts})
	return bot  # bot_player_id defaults to 1, so p0 is the opponent


func test_self_destroy_skipped_when_opponent_has_no_rage() -> void:
	var bot := _make_bot({"rage": 0})
	assert_int(bot._score_choice_options(JET_JAGUAR_OPTIONS)).is_equal(1)


func test_self_destroy_skipped_when_payoff_too_small() -> void:
	var bot := _make_bot({"rage": 1})
	assert_int(bot._score_choice_options(JET_JAGUAR_OPTIONS)).is_equal(1)


func test_self_destroy_taken_when_opponent_rage_is_high() -> void:
	var bot := _make_bot({"rage": 5})
	assert_int(bot._score_choice_options(JET_JAGUAR_OPTIONS)).is_equal(0)


func test_opponent_destruction_still_beats_skip() -> void:
	var bot := _make_bot({"zone_cards": {2: Cards.battle(4)}})
	var options: Array[String] = [
		"Destroy 1 opponent card of rank 4 or lower",
		"Skip",
	]
	assert_int(bot._score_choice_options(options)).is_equal(0)


func test_up_to_count_prompt_takes_the_maximum(max_count: int, test_parameters := [[4], [5]]) -> void:
	# EffectHandler.choose_up_to_count lists "Destroy N" … "Destroy 0"
	# (EBP04-035's English labels, literal so the test is locale-independent):
	# destroying more of the opponent's cards scores higher, also past 3.
	var bot := _make_bot({"zone_cards": {2: Cards.battle(2), 3: Cards.battle(4)}})
	var options: Array[String] = []
	for n in range(max_count, -1, -1):
		options.append("Destroy %d" % n)
	assert_int(bot._score_choice_options(options)) \
		.override_failure_message("picked from %s" % [options]) \
		.is_equal(0)


func test_destroying_all_own_cards_gets_no_count_bonus() -> void:
	var bot := _make_bot({"zone_cards": {2: Cards.battle(4)}})
	var options: Array[String] = [
		"Destroy all battle cards in your zones",
		"Destroy 2 of opponent's rank 4 or lower battle cards",
	]
	assert_int(bot._score_choice_options(options)).is_equal(1)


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
