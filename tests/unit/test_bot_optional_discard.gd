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
const GODZILLA_042 := "EBP01-042" # discard any card: opponent Rage -1
const MONSTER_X := "EBP03-067" # <Your Turn> discarded from hand with 2+ colors: play it
const RODAN_046 := "EBP04-046" # discarded by the opponent's effect: play it
const BIOLLANTE_066 := "EBP01-066" # discarded by the opponent's effect: Rage +2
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
	var monster := _me(bot).current_monster
	return monster if CardUtils.base_id(monster) in DISCARD_REDUCERS else _me(bot).get_zone_top_card(4)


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
	input.zone_target_requested.connect(bot._on_zone_target_requested)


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


## No card in hand pays (hunterdurbin/godzilla-sim-issue-tracker#441): the
## prompt opens, the bot skips it, and a rollout records no decision for it, so
## the live bot's queue stays in step.
func test_skips_a_prompt_none_of_its_cards_fits() -> void:
	for live: bool in [true, false]:
		var bot := _bot_with(JET_JAGUAR_034, _open_opp(4))
		_me(bot).hand.assign([Cards.battle(1, 1000, "N")])
		var asked := [0]
		if live:
			_answer_live(bot)
			bot.player_input.hand_card_selection_requested.connect(
					func(_pid: int, _valid: Array[int], _prompt: String, _skip: bool) -> void: asked[0] += 1)
			bot._prime_scripted_decisions([{"m": "hand_card", "v": 0}])
		var input: KaijuRolloutInput = null if live else _answer_in_rollout(bot)
		await _resolve_enter(bot)
		assert_array(_hand_ids(bot)).is_equal(["N"])
		assert_int(_opp(bot).rage).is_equal(4)
		if live:
			assert_int(asked[0]).is_equal(1)
			assert_that(bot._pop_scripted("hand_card")).is_equal(0)
		else:
			assert_array(input.decision_log).is_empty()


## BotPlayer.declines_hand_card while `card_id`'s ability resolves for
## `player_id`, the opponent at 0 Rage.
func _declines(card_id: String, player_id: int, prompt: String, allow_skip: bool) -> bool:
	var bot := _bot_with(JET_JAGUAR_034, _open_opp(0))
	var out := {"declines": false}
	await bot.effect_handler.check_timing.run_effect(player_id, Real.instance(card_id),
		func() -> void: out["declines"] = bot.declines_hand_card(prompt, allow_skip))
	return out["declines"]


func test_declines_only_the_cards_own_optional_prompt() -> void:
	var own := "STR_EFF_EBP03_034_PROMPT"
	assert_bool(await _declines(JET_JAGUAR_034, 1, own, true)).is_true()
	assert_bool(await _declines(JET_JAGUAR_034, 1, own, false)).is_false()
	assert_bool(await _declines(JET_JAGUAR_034, 1, "another prompt", true)).is_false()
	# The opponent's ability asking the bot is not the bot's card to judge.
	assert_bool(await _declines(JET_JAGUAR_034, 0, own, true)).is_false()
	# A card with no opinion.
	assert_bool(await _declines("EBP03-033", 1, own, true)).is_false()


func test_declines_nothing_while_no_ability_resolves() -> void:
	var bot := _bot_with(JET_JAGUAR_034, _open_opp(0))
	assert_bool(bot.declines_hand_card("STR_EFF_EBP03_034_PROMPT", true)).is_false()


# --- A discard that pays off by itself ----------------------------------------


func _colored_battle(id: String, color: CardEnums.CardColor) -> Dictionary:
	var card := Cards.battle(2, 2000, id)
	card["colors"] = [color]
	return card


## `card_id` in play for a bot whose reduction takes nothing (opponent at 0
## Rage), battle cards of `colors` colors in its zones and `hand` in hand.
func _bot_holding(card_id: String, hand: Array[Dictionary], colors: int) -> BotPlayer:
	var bot := _bot_with(card_id, _open_opp(0))
	_me(bot).hand.assign(hand)
	_me(bot).push_zone_card(6, _colored_battle("BLUE", CardEnums.CardColor.BLUE))
	_me(bot).push_zone_card(7, _colored_battle("RED" if colors > 1 else "BLUE-2",
			CardEnums.CardColor.RED if colors > 1 else CardEnums.CardColor.BLUE))
	return bot


func _hand_ids(bot: BotPlayer) -> Array:
	return _me(bot).hand.map(func(card: Dictionary) -> String: return CardUtils.base_id(card))


func _in_zones(bot: BotPlayer, card_id: String) -> bool:
	return _me(bot).get_battle_cards_matching(
			func(card: Dictionary) -> bool: return CardUtils.base_id(card) == card_id).size() > 0


## The hand left once the <Enter> of `card_id` resolved, by the live bot and
## in a rollout alike.
func _assert_hand_after(card_id: String, hand: Array[Dictionary], colors: int, left: Array, own_turn: bool = true) -> void:
	for live: bool in [true, false]:
		var bot := _bot_holding(card_id, hand.duplicate(true), colors)
		if not own_turn:
			bot.game_state.current_player_id = 0
		_answer(bot, live)
		await _resolve_enter(bot)
		assert_array(_hand_ids(bot)).override_failure_message("%s, %s: hand %s, not %s"
				% [card_id, "live" if live else "rollout", _hand_ids(bot), left]).is_equal(left)
		assert_bool(_in_zones(bot, MONSTER_X)).is_equal(
				hand.any(func(c: Dictionary) -> bool: return CardUtils.base_id(c) == MONSTER_X) and MONSTER_X not in left)


func test_discards_a_card_whose_own_discard_ability_triggers() -> void:
	# EBP03-067: "<Your Turn> When this card is discarded from your hand, if
	# there are 2 or more colors among battle cards in your zones, play this
	# card".
	await _assert_hand_after(GODZILLA_042, [Real.instance(MONSTER_X)], 2, [])


func test_keeps_that_card_while_its_condition_does_not_hold() -> void:
	await _assert_hand_after(GODZILLA_042, [Real.instance(MONSTER_X)], 1, [MONSTER_X])
	# <Your Turn>: not on the opponent's.
	await _assert_hand_after(GODZILLA_042, [Real.instance(MONSTER_X)], 2, [MONSTER_X], false)


func test_discards_the_triggering_card_over_a_higher_valued_one() -> void:
	var big := Cards.battle(8, 30000, "BIG")
	await _assert_hand_after(GODZILLA_042, [big, Real.instance(MONSTER_X)], 2, ["BIG"])


func test_keeps_a_card_that_triggers_only_on_the_opponents_effect() -> void:
	await _assert_hand_after(GODZILLA_042, [Real.instance(RODAN_046)], 2, [RODAN_046])


func test_keeps_a_strategy_card_that_gains_rage_only_on_the_opponents_effect() -> void:
	for card_id: String in DISCARD_REDUCERS:
		if card_id == "EBP02-042": # takes King Ghidorah / Megalon cards only
			continue
		await _assert_hand_after(card_id, [Real.instance(BIOLLANTE_066)], 2, [BIOLLANTE_066])


## Every zone of the bot's but its monster's and `open` (0-7) holds a battle card.
func _fill_zones(bot: BotPlayer, open: Array[int] = []) -> void:
	for z in range(8):
		if z not in open and z != _me(bot).monster_zone - 1 and _me(bot).is_zone_empty(z):
			_me(bot).push_zone_card(z, Cards.battle(1, 1000, "FILL-%d" % z))


func _zone_ids(bot: BotPlayer) -> Array:
	return range(8).map(func(z: int) -> String: return CardUtils.base_id(_me(bot).get_zone_top_card(z)))


func test_keeps_a_card_that_would_overload_one_of_its_own() -> void:
	# Every legal zone is occupied: the mandatory play costs a card in play.
	for live: bool in [true, false]:
		var bot := _bot_holding(GODZILLA_042, [Real.instance(MONSTER_X)], 2)
		_fill_zones(bot)
		var zones_before := _zone_ids(bot)
		_answer(bot, live)
		await _resolve_enter(bot)
		assert_array(_hand_ids(bot)).is_equal([MONSTER_X])
		assert_array(_zone_ids(bot)).is_equal(zones_before)


## Opponent monster: the bot cannot play battle cards in `zones` (EBP02-055
## style).
class BlocksZones extends CardEffect:
	var zones: Array[int] = []

	func get_blocked_opponent_zones(_ctx: EffectContext) -> Array[int]:
		return zones


func _block(bot: BotPlayer, zones: Array[int]) -> void:
	var blocker := Cards.monster(1)
	blocker["effect_script"] = "test://blocks_zones"
	var effect := BlocksZones.new()
	effect.zones = zones
	bot.effect_handler.registry.register_for_test("test://blocks_zones", effect, ["get_blocked_opponent_zones"])
	_opp(bot).current_monster = blocker


func test_keeps_a_card_that_no_zone_can_take() -> void:
	# Q269 (EBP02-055): a card that cannot be played stays in the discard pile.
	for live: bool in [true, false]:
		var bot := _bot_holding(GODZILLA_042, [Real.instance(MONSTER_X)], 2)
		_answer(bot, live)
		_block(bot, [0, 1, 2, 3, 4, 5, 6, 7])
		await _resolve_enter(bot)
		assert_array(_hand_ids(bot)).is_equal([MONSTER_X])


func test_an_empty_zone_the_card_may_not_enter_does_not_count() -> void:
	for live: bool in [true, false]:
		var bot := _bot_holding(GODZILLA_042, [Real.instance(MONSTER_X)], 2)
		_fill_zones(bot, [2])
		_answer(bot, live)
		_block(bot, [2])
		await _resolve_enter(bot)
		assert_array(_hand_ids(bot)).is_equal([MONSTER_X])


func test_the_card_goes_to_the_one_empty_zone() -> void:
	for live: bool in [true, false]:
		for open in range(8):
			if open in [1, 6, 7]: # the bot's monster zone; the two colors
				continue
			var bot := _bot_holding(GODZILLA_042, [Real.instance(MONSTER_X)], 2)
			_fill_zones(bot, [open])
			var want := _zone_ids(bot)
			want[open] = MONSTER_X
			_answer(bot, live)
			await _resolve_enter(bot)
			assert_array(_zone_ids(bot)).override_failure_message("zone %d empty, %s: %s"
					% [open + 1, "live" if live else "rollout", _zone_ids(bot)]).is_equal(want)


func test_offers_only_the_cards_the_prompt_accepts() -> void:
	# A strategy card pays for these; Monster X is a battle card.
	for card_id: String in [JET_JAGUAR_034, "ESD04-004"]:
		await _assert_hand_after(card_id, [Real.instance(MONSTER_X), Cards.strategy(1, "STR")], 2, [MONSTER_X, "STR"])


func test_the_usual_pick_stands_while_the_reduction_takes_rage() -> void:
	var big := Cards.battle(8, 30000, "BIG")
	for live: bool in [true, false]:
		var bot := _bot_holding(GODZILLA_042, [big.duplicate(true), Real.instance(MONSTER_X)], 2)
		_opp(bot).rage = 2
		_answer(bot, live)
		await _resolve_enter(bot)
		assert_array(_hand_ids(bot)).is_equal([MONSTER_X])


## A combo whose plan reserves the first card in hand.
class ReservingCombo extends BotCombo:
	func check(_player: PlayerState, _opponent: PlayerState, _bot: BotPlayer) -> Dictionary:
		return {"combo_name": combo_name, "state": "full", "reserved_indices": [0]}


func test_keeps_a_triggering_card_the_combo_plan_needs() -> void:
	for live: bool in [true, false]:
		var bot := _bot_holding(GODZILLA_042, [Real.instance(MONSTER_X), Cards.battle(1, 1000, "SPARE")], 2)
		var combo := ReservingCombo.new()
		combo.enabled = true
		bot._combos.append(combo)
		_answer(bot, live)
		await _resolve_enter(bot)
		assert_array(_hand_ids(bot)).is_equal([MONSTER_X, "SPARE"])


func test_keeps_a_triggering_card_that_is_the_last_two_step_one() -> void:
	for live: bool in [true, false]:
		var two_step := Real.instance(MONSTER_X)
		two_step["invasion_icon"] = 2
		var bot := _bot_holding(GODZILLA_042, [two_step], 2)
		# The bot guards that card only while it runs combos; this one is off.
		bot._combos.append(ReservingCombo.new())
		_answer(bot, live)
		await _resolve_enter(bot)
		assert_array(_hand_ids(bot)).is_equal([MONSTER_X])


func test_a_rollout_records_the_triggering_card() -> void:
	var bot := _bot_holding(GODZILLA_042, [Cards.battle(1, 1000, "SPARE"), Real.instance(MONSTER_X)], 2)
	var input := _answer_in_rollout(bot)
	await _resolve_enter(bot)
	assert_array(input.decision_log.slice(0, 1)).is_equal([{"m": "hand_card", "v": 1}])


func test_asking_what_a_discard_triggers_changes_nothing() -> void:
	var bot := _bot_holding(GODZILLA_042, [Real.instance(MONSTER_X)], 2)
	var hash_before := StateCodec.compute_state_hash(bot.game_state)
	assert_bool(bot.effect_handler.queries.triggers_on_discard_from_hand(1, _me(bot).hand[0], 1)).is_true()
	assert_int(StateCodec.compute_state_hash(bot.game_state)).is_equal(hash_before)
	assert_bool(bot.effect_handler.check_timing.has_pending()).is_false()
