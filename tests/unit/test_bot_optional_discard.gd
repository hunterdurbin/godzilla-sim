extends GdUnitTestSuite

## The bot's answer to an optional hand-card prompt of its own resolving
## ability (CardEffect.bot_wants_hand_card;
## hunterdurbin/godzilla-sim-issue-tracker#391): the four cards that discard
## from hand to reduce the opponent's Rage keep the card while the reduction
## would take nothing. Each case resolves the real <Enter>, answered by the
## live bot and by a KAIJU rollout.

const Cards := preload("res://tests/fixtures/cards.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Boards := preload("res://tests/fixtures/bot_rage_boards.gd")

const JET_JAGUAR_034 := "EBP03-034" # discard a strategy: opponent Rage -1
## Card id → the Rage its discard takes.
const DISCARD_REDUCERS := {
	"EBP01-042": 1, # Godzilla(2000): 5+ monsters in discard, any card
	"EBP02-042": 2, # Gigan(1972): a King Ghidorah / Megalon card
	JET_JAGUAR_034: 1, # Jet Jaguar(1973): a strategy card
	"ESD04-004": 1, # Destoroyah Perfect Form: a strategy card
}


func _me(bot: BotPlayer) -> PlayerState:
	return bot.game_state.players[1]


func _opp(bot: BotPlayer) -> PlayerState:
	return bot.game_state.players[0]


func _open_opp(rage: int) -> Dictionary:
	return {"current_monster": Cards.monster(1), "monster_zone": 3, "rage": rage}


## The opponents whose Rage the bot's reduction cannot lower: none left, held
## at a floor, reduction prevented.
func _held_opponents() -> Array[Dictionary]:
	return [_open_opp(0), Boards.floor_opp(3), Boards.guard_opp()]


## The bot with `card_id` in play and one card in hand that pays any of the
## four costs.
func _bot_with(card_id: String, opponent_opts: Dictionary) -> BotPlayer:
	var card := Real.instance(card_id)
	var cost := Cards.strategy(1, "COST")
	cost["traits"] = [CardEnums.CardTrait.MEGALON]
	var opts := {"monster_zone": 2, "hand": [cost]}
	if CardUtils.is_monster(card):
		opts["current_monster"] = card
	else:
		opts["zone_cards"] = {4: card}
	var bot := Boards.make_bot(opts, opponent_opts)
	for i in range(5):
		_me(bot).discard_pile.append(Cards.monster(1, 5000, [], "DISCARD-MON-%d" % i))
	return bot


func _card_in_play(bot: BotPlayer) -> Dictionary:
	var battle := _me(bot).get_zone_top_card(4)
	return _me(bot).current_monster if battle.is_empty() else battle


## Rebuilds the bot's engine over `input`: the effect modules keep the input
## they are set up with.
func _ask_through(bot: BotPlayer, input: PlayerInput) -> void:
	var session := States.make_session(bot.game_state, input)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]


## Prompts answered by the live bot's signal handler.
func _answer_live(bot: BotPlayer) -> void:
	var input := SignalPlayerInput.new()
	bot.player_input = input
	_ask_through(bot, input)
	input.hand_card_selection_requested.connect(bot._on_hand_card_selection_requested)


## Prompts answered as in a KAIJU rollout.
func _answer_in_rollout(bot: BotPlayer) -> KaijuRolloutInput:
	var input := KaijuRolloutInput.new()
	input.policy = bot
	input.planner_player_id = 1
	_ask_through(bot, input)
	return input


func _answer(bot: BotPlayer, live: bool) -> void:
	if live:
		_answer_live(bot)
	else:
		_answer_in_rollout(bot)


func _resolve_enter(bot: BotPlayer) -> void:
	bot.effect_handler.dispatcher.trigger_enter(1, _card_in_play(bot))
	await bot.effect_handler.check_timing.resolve()


func _label(card_id: String, opponent_opts: Dictionary, live: bool) -> String:
	return "%s, opponent Rage %d in zone %d, %s" % [card_id, opponent_opts["rage"],
		opponent_opts["monster_zone"], "live" if live else "rollout"]


func test_keeps_the_card_while_the_reduction_would_take_nothing() -> void:
	for card_id: String in DISCARD_REDUCERS:
		for live: bool in [true, false]:
			for held: Dictionary in _held_opponents():
				var bot := _bot_with(card_id, held)
				_answer(bot, live)
				await _resolve_enter(bot)
				assert_int(_me(bot).hand.size()).override_failure_message(_label(card_id, held, live)).is_equal(1)
				assert_int(_opp(bot).rage).is_equal(held["rage"])


func test_discards_while_the_reduction_takes_rage() -> void:
	for card_id: String in DISCARD_REDUCERS:
		for live: bool in [true, false]:
			# Floor 3 at Rage 4: one point gets through.
			for open: Dictionary in [_open_opp(4), _open_opp(1), Boards.floor_opp(4)]:
				var bot := _bot_with(card_id, open)
				_answer(bot, live)
				await _resolve_enter(bot)
				var least := 3 if open["current_monster"]["id"] == _floor_id() else 0
				var label := _label(card_id, open, live)
				assert_int(_me(bot).hand.size()).override_failure_message(label).is_equal(0)
				assert_int(_opp(bot).rage).override_failure_message(label).is_equal(
						maxi(least, open["rage"] - DISCARD_REDUCERS[card_id]))


func _floor_id() -> String:
	return Real.instance(Boards.GODZILLA_005)["id"]


func test_discards_on_the_opponents_turn_when_their_guard_is_off() -> void:
	# A countered monster's replacement enters on the opponent's turn (Q151),
	# where the <Opponent's Turn> floor and prevention do not apply.
	for card_id: String in DISCARD_REDUCERS:
		for guarded: Dictionary in [Boards.floor_opp(3), Boards.guard_opp()]:
			var bot := _bot_with(card_id, guarded)
			bot.game_state.current_player_id = 0
			_answer_live(bot)
			await _resolve_enter(bot)
			assert_int(_me(bot).hand.size()).override_failure_message(_label(card_id, guarded, true)).is_equal(0)
			assert_int(_opp(bot).rage).is_equal(guarded["rage"] - DISCARD_REDUCERS[card_id])


func test_the_player_is_still_asked() -> void:
	# The hook is the bot's only: another input gets the same skippable prompt.
	for card_id: String in DISCARD_REDUCERS:
		var bot := _bot_with(card_id, _open_opp(0))
		var input := ScriptedPlayerInput.new()
		input.answers = {"select_hand_card": [0]}
		_ask_through(bot, input)
		await _resolve_enter(bot)
		var asked := input.calls_of("select_hand_card")
		assert_int(asked.size()).override_failure_message(card_id).is_equal(1)
		assert_bool(asked[0]["allow_skip"] if asked.size() == 1 else false).is_true()
		assert_int(_me(bot).hand.size()).is_equal(0)


func test_a_rollout_records_the_decline_and_the_live_bot_replays_it() -> void:
	var bot := _bot_with(JET_JAGUAR_034, _open_opp(0))
	var input := _answer_in_rollout(bot)
	await _resolve_enter(bot)
	assert_array(input.decision_log).is_equal([{"m": "hand_card", "v": -1}])
	# The queue stays in step: the next scripted answer is still there.
	bot._prime_scripted_decisions([{"m": "hand_card", "v": -1}, {"m": "zone", "v": 4}])
	_answer_live(bot)
	await _resolve_enter(bot)
	assert_int(_me(bot).hand.size()).is_equal(1)
	assert_that(bot._pop_scripted("zone")).is_equal(4)


## BotPlayer.declines_hand_card while `card_id`'s ability resolves for
## `player_id`, the opponent at 0 Rage.
func _declines(card_id: String, player_id: int, prompt: String, allow_skip: bool) -> bool:
	var bot := _bot_with(JET_JAGUAR_034, _open_opp(0))
	var out := {"declines": false}
	await bot.effect_handler.check_timing.run_effect(player_id, Real.instance(card_id),
		func() -> void: out["declines"] = bot.declines_hand_card(prompt, allow_skip))
	return out["declines"]


func test_declines_only_the_cards_own_optional_prompt() -> void:
	var own := tr("STR_EFF_EBP03_034_PROMPT")
	assert_bool(await _declines(JET_JAGUAR_034, 1, own, true)).is_true()
	assert_bool(await _declines(JET_JAGUAR_034, 1, own, false)).is_false()
	assert_bool(await _declines(JET_JAGUAR_034, 1, "another prompt", true)).is_false()
	# The opponent's ability asking the bot is not the bot's card to judge.
	assert_bool(await _declines(JET_JAGUAR_034, 0, own, true)).is_false()
	# A card with no opinion.
	assert_bool(await _declines("EBP03-033", 1, own, true)).is_false()


func test_declines_nothing_while_no_ability_resolves() -> void:
	var bot := _bot_with(JET_JAGUAR_034, _open_opp(0))
	assert_bool(bot.declines_hand_card(tr("STR_EFF_EBP03_034_PROMPT"), true)).is_false()
