extends GdUnitTestSuite

## EBP02-070's "<Opponent's Turn> Your opponent cannot play strategy cards"
## stops an effect's strategy play too, not only the Activate action
## (hunterdurbin/godzilla-sim-issue-tracker#133). Q354: "…its 【Enter】
## ability will also resolve before your pending effect. As a result, the
## portion of its ability that places and activates a strategy card cannot
## be carried out." Q277: "In general, 'cannot' takes priority." The card
## that would have been played remains in its original area (as 12.11.3).

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const LOCK := "EBP02-070"           # <Opponent's Turn> opponent cannot play strategy cards
const PERFECT_FORM := "EBP01-060"   # <Enter> (evolution) play a GvD from the discard pile
const GVD := "EBP01-065"            # strategy named "Godzilla vs. Destoroyah"
const AGGREGATE := "EBP05-011"      # <Enter> play a GvD from the discard pile
const GODZILLA_1993 := "EBP03-012"  # <Enter> play a blue rank 6- strategy from the hand
const GODZILLA_2004 := "EBP04-005"  # <Enter> search the deck for a rank 1 strategy, play it


## "p<owner> <card id> <kind>" per GameEvents.passive_applied emission.
func _watch(events: GameEvents) -> Array[String]:
	var seen: Array[String] = []
	events.passive_applied.connect(func(pid: int, card_id: String, kind: String) -> void:
		seen.append("p%d %s %s" % [pid, card_id, kind]))
	return seen


func _ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for c: Dictionary in cards:
		out.append(str(c.get("id", "")))
	return out


## Player 0 is the turn player; player 1 holds the lock (it is player 1's
## opponent's turn, so the lock is active).
func _locked_state(p0: Dictionary) -> GameState:
	return States.make_state({"current_player_id": 0, "p0": p0,
		"p1": {"strategy_zones": [Real.instance(LOCK)]}})


# --- The primitive ------------------------------------------------------------


func test_a_locked_play_from_the_discard_pile_leaves_the_card_there() -> void:
	var strat := Cards.strategy(1, "FROM-DISCARD")
	var state := _locked_state({})
	state.players[0].discard_pile.append(strat)
	var s := States.make_session(state)
	var seen := _watch(s["events"])

	assert_int(s["effect_handler"].play_strategy_from_effect(0, strat)).is_equal(-1)

	assert_array(_ids(state.players[0].discard_pile)).is_equal(["FROM-DISCARD"])
	assert_bool(state.players[0].strategy_zones[0].is_empty()).is_true()
	assert_array(seen).is_equal(["p1 %s strategy_lock" % LOCK] as Array[String])


func test_a_locked_play_from_the_hand_leaves_the_card_there() -> void:
	var strat := Cards.strategy(1, "FROM-HAND")
	var state := _locked_state({"hand": [strat]})
	var handler: EffectHandler = States.make_session(state)["effect_handler"]

	assert_int(handler.play_strategy_from_effect(0, strat)).is_equal(-1)

	assert_array(_ids(state.players[0].hand)).is_equal(["FROM-HAND"])
	assert_bool(state.players[0].strategy_zones[0].is_empty()).is_true()


func test_a_locked_play_of_a_searched_deck_card_returns_it_to_the_deck() -> void:
	# search_deck took the card out (and shuffled); it remains in the deck.
	var strat := Cards.strategy(1, "FROM-DECK")
	var state := _locked_state({"main_deck": [Cards.battle(1, 1000, "D1"), Cards.battle(1, 1000, "D2")]})
	var handler: EffectHandler = States.make_session(state)["effect_handler"]

	assert_int(handler.play_strategy_from_effect(0, strat)).is_equal(-1)

	assert_array(_ids(state.players[0].main_deck)).contains_exactly_in_any_order(["D1", "D2", "FROM-DECK"])
	assert_bool(state.players[0].strategy_zones[0].is_empty()).is_true()


func test_a_locked_play_with_no_empty_strategy_zone_notes_nothing() -> void:
	# No room: nothing could be played, so the lock kept nothing out (as the
	# main-phase pass line, RulesEngine.strategy_lock_blocker).
	var strat := Cards.strategy(1, "NO-ROOM")
	var state := _locked_state({"strategy_zones": [Cards.strategy(1, "A"), Cards.strategy(1, "B")]})
	state.players[0].discard_pile.append(strat)
	var s := States.make_session(state)
	var seen := _watch(s["events"])

	assert_int(s["effect_handler"].play_strategy_from_effect(0, strat)).is_equal(-1)

	assert_array(_ids(state.players[0].discard_pile)).is_equal(["NO-ROOM"])
	assert_array(seen).is_empty()


func test_the_lock_is_inactive_on_its_owners_own_turn() -> void:
	# Player 1 (the lock's owner) is the turn player: player 0's effect plays.
	var strat := Cards.strategy(1, "FREE")
	var state := States.make_state({"current_player_id": 1,
		"p1": {"strategy_zones": [Real.instance(LOCK)]}})
	state.players[0].discard_pile.append(strat)
	var s := States.make_session(state)
	var seen := _watch(s["events"])

	assert_int(s["effect_handler"].play_strategy_from_effect(0, strat)).is_equal(0)

	assert_str(str(state.players[0].strategy_zones[0].get("id"))).is_equal("FREE")
	assert_array(seen).is_empty()


func test_placing_under_a_strategy_card_is_not_a_strategy_play() -> void:
	# GLOSSARY / ADR 0003: going under a strategy card is neither a play nor
	# a Move, so the lock does not stop it.
	var host := Cards.strategy(1, "HOST")
	var state := _locked_state({"strategy_zones": [host],
		"zone_cards": {2: Cards.battle(1, 1000, "UNDER")}})
	var s := States.make_session(state)
	var seen := _watch(s["events"])
	var handler: EffectHandler = s["effect_handler"]

	assert_int(handler.place_battle_cards_under_strategy(0, [2] as Array[int], host)).is_equal(1)

	assert_bool(state.players[0].zone_has_cards(2)).is_false()
	assert_array(seen).is_empty()


# --- Card scripts (the engine enforces; the scripts only express intent) ------


func test_q354_perfect_forms_enter_cannot_play_the_chosen_strategy() -> void:
	var destoroyah := Real.instance(PERFECT_FORM)
	var gvd := Real.instance(GVD)
	var state := _locked_state({"zone_cards": {4: destoroyah}})
	state.players[0].discard_pile.append(gvd)
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{"id": gvd.get("id")}]}
	var s := States.make_session(state, input)
	var handler: EffectHandler = s["effect_handler"]
	var seen := _watch(s["events"])

	handler.dispatcher.trigger_enter(0, destoroyah, true, true)
	await handler.check_timing.resolve()

	assert_bool(state.players[0].strategy_zones[0].is_empty()).is_true()
	assert_array(_ids(state.players[0].discard_pile)).contains([str(gvd.get("id"))])
	assert_array(seen).is_equal(["p1 %s strategy_lock" % LOCK] as Array[String])


func test_aggregate_forms_enter_leaves_the_chosen_strategy_in_the_discard_pile() -> void:
	var aggregate := Real.instance(AGGREGATE)
	var gvd := Real.instance(GVD)
	var state := _locked_state({"zone_cards": {2: aggregate}})
	state.players[0].discard_pile.append(gvd)
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{"id": gvd.get("id")}]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	handler.dispatcher.trigger_enter(0, aggregate)
	await handler.check_timing.resolve()

	assert_bool(state.players[0].strategy_zones[0].is_empty()).is_true()
	assert_array(_ids(state.players[0].discard_pile)).contains([str(gvd.get("id"))])


func test_godzilla_1993s_enter_leaves_the_chosen_strategy_in_the_hand() -> void:
	var godzilla := Real.instance(GODZILLA_1993)
	var blue := Cards.strategy(3, "BLUE")
	blue["colors"] = [CardEnums.CardColor.BLUE]
	var state := _locked_state({"zone_cards": {2: godzilla}, "hand": [blue]})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_hand_card": [0]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	handler.dispatcher.trigger_enter(0, godzilla)
	await handler.check_timing.resolve()

	assert_bool(state.players[0].strategy_zones[0].is_empty()).is_true()
	assert_array(_ids(state.players[0].hand)).is_equal(["BLUE"])


func test_godzilla_2004s_enter_leaves_the_searched_strategy_in_the_deck() -> void:
	var godzilla := Real.instance(GODZILLA_2004)
	var state := _locked_state({"zone_cards": {2: godzilla},
		"main_deck": [Cards.strategy(1, "R1"), Cards.battle(1, 1000, "D1")]})
	var input := ScriptedPlayerInput.new()
	input.answers = {"search_cards": [{"id": "R1"}]}
	var handler: EffectHandler = States.make_session(state, input)["effect_handler"]

	handler.dispatcher.trigger_enter(0, godzilla)
	await handler.check_timing.resolve()

	assert_bool(state.players[0].strategy_zones[0].is_empty()).is_true()
	assert_array(_ids(state.players[0].main_deck)).contains_exactly_in_any_order(["R1", "D1"])


# --- Bot hints ----------------------------------------------------------------


## Bot is player 1 (BotPlayer default) and the turn player; player 0 holds
## the lock when `locked`.
func _make_bot(bot_opts: Dictionary, locked: bool) -> BotPlayer:
	var bot := BotPlayer.new()
	bot.config = BotConfig.hard()
	var opp: Dictionary = {"strategy_zones": [Real.instance(LOCK)]} if locked else {}
	bot.game_state = States.make_state({"current_player_id": 1, "p0": opp, "p1": bot_opts})
	var session := States.make_session(bot.game_state)
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	return bot


func test_bot_hints_see_the_lock_on_effect_strategy_plays() -> void:
	var blue := Cards.strategy(3, "BLUE")
	blue["colors"] = [CardEnums.CardColor.BLUE]
	for id: String in [PERFECT_FORM, AGGREGATE, GODZILLA_1993, GODZILLA_2004]:
		var opts := {"hand": [Real.instance(id), blue]}
		var free := _make_bot(opts.duplicate(true), false)
		var locked := _make_bot(opts.duplicate(true), true)
		for bot: BotPlayer in [free, locked]:
			bot.game_state.players[1].discard_pile.append(Real.instance(GVD))
		var effect := free.effect_handler.get_effect(free.game_state.players[1].hand[0])
		var me_free := free.game_state.players[1]
		var me_locked := locked.game_state.players[1]
		assert_bool(effect.bot_can_fulfill_on_enter(me_free, free.game_state.players[0],
				free.effect_handler)).override_failure_message(id + " free").is_true()
		assert_bool(effect.bot_can_fulfill_on_enter(me_locked, locked.game_state.players[0],
				locked.effect_handler)).override_failure_message(id + " locked").is_false()


func test_bot_scoring_penalises_a_locked_effect_strategy_play() -> void:
	var bot := _make_bot({"hand": [Real.instance(GODZILLA_2004)]}, true)
	var card: Dictionary = bot.game_state.players[1].hand[0]
	var me := bot.game_state.players[1]
	var opp := bot.game_state.players[0]
	var checked: int = bot._score_card(card, me, opp, false, false)
	bot.config.use_activation_check = false
	var unchecked: int = bot._score_card(card, me, opp, false, false)
	assert_int(checked).is_less(unchecked)
