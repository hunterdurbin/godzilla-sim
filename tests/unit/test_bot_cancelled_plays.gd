extends GdUnitTestSuite

## A bot remembers each (card, action, zone) the engine cancelled this main
## phase and does not offer it again
## (hunterdurbin/godzilla-sim-issue-tracker#334). The engine offers no play it
## will cancel today (hunterdurbin/godzilla-sim-issue-tracker#333), so the
## cards here are stubs that break that contract: offered through a rank
## reduction or an alternate cost, then never paying it.

const States := preload("res://tests/fixtures/states.gd")
const Cards := preload("res://tests/fixtures/cards.gd")

const Real := preload("res://tests/fixtures/real_cards.gd")

const VANILLA_BATTLE := "ESD01-008"
const PATH_UNPAYABLE := "test://cancelled_plays_unpayable"
## Far above the number of distinct plays: a loop runs all of them.
const PROMPTS := 24


## "Rank -2 by a cost" / "playable by a cost" — and the cost is never paid.
class Unpayable:
	extends CardEffect

	func get_play_rank_modifier_for_card(_ctx: EffectContext, target_card: Dictionary) -> int:
		return -2 if CardUtils.base_id(target_card) == "STUB" else 0

	func can_play_as_monster(_ctx: EffectContext) -> bool:
		return true

	func apply_play_cost(_ctx: EffectContext, _zone_index: int) -> bool:
		return false


## Runs each submitted action once, without the phase machine, so the test
## drives the prompts itself and a re-offer loop stays bounded.
class SteppedTurnManager:
	extends TurnManager

	var submitted: Array = []  ## [action, params, card base id]
	var cancel_all := false  ## Cancel without executing.

	func submit_action(action: CardEnums.ActionType, params: Dictionary = {}) -> void:
		var at: int = params.get("hand_index", -1)
		var hand: Array[Dictionary] = game_state.players[game_state.current_player_id].hand
		submitted.append([action, params, CardUtils.base_id(hand[at]) if at >= 0 else ""])
		if cancel_all and action != CardEnums.ActionType.PASS:
			events.play_cancelled.emit(game_state.current_player_id)
		elif action != CardEnums.ActionType.PASS:
			await action_handler.execute(action, params, game_state)


func _stub(card: Dictionary) -> Dictionary:
	card["effect_script"] = PATH_UNPAYABLE
	return card


func _make_bot(bot_opts: Dictionary) -> BotPlayer:
	var state := States.make_state({"p0": bot_opts, "p1": {"monster_zone": 2}})
	var session := States.make_session(state)
	var effect_handler := session["effect_handler"] as EffectHandler
	effect_handler.registry.register_for_test(PATH_UNPAYABLE, Unpayable.new(),
			["apply_play_cost", "can_play_as_monster"])
	var turn_manager := SteppedTurnManager.new()
	turn_manager.game_state = state
	turn_manager.events = session["events"]
	turn_manager.action_handler = session["action_handler"]
	var bot := BotPlayer.new()
	bot.config = BotConfig.hard()
	bot.bot_player_id = 0
	bot.game_state = state
	bot.rules_engine = session["rules"]
	bot.turn_manager = turn_manager
	bot.action_handler = session["action_handler"]
	bot.effect_handler = effect_handler
	return bot


func _prompt(bot: BotPlayer, times: int = PROMPTS) -> Array:
	## Prompt the bot until it passes; its submissions.
	var turn_manager := bot.turn_manager as SteppedTurnManager
	turn_manager.submitted.clear()
	for i in range(times):
		await bot._on_awaiting_action(bot.rules_engine.get_valid_actions(bot.game_state))
		if turn_manager.submitted.back()[0] == CardEnums.ActionType.PASS:
			break
	return turn_manager.submitted


func _plays(submitted: Array, action: CardEnums.ActionType) -> Array[String]:
	## "card id/zone" of every submitted `action`.
	var out: Array[String] = []
	for entry in submitted:
		if entry[0] == action:
			out.append("%s/%d" % [entry[2], entry[1].get("zone_index", -1)])
	return out


func _assert_no_repeat(plays: Array[String]) -> void:
	var seen: Dictionary = {}
	for play in plays:
		assert_bool(seen.has(play)).override_failure_message(
				"re-offered a cancelled play %s: %s" % [play, plays]).is_false()
		seen[play] = true


func test_a_cancelled_battle_play_is_not_offered_again_copies_included() -> void:
	var bot := _make_bot({"monster_zone": 1, "hand": [
			_stub(Cards.battle(3, 9000, "STUB_0_0")), _stub(Cards.battle(3, 9000, "STUB_0_1"))]})
	var submitted: Array = await _prompt(bot)
	var plays := _plays(submitted, CardEnums.ActionType.PLAY_BATTLE)
	assert_array(plays).is_not_empty()
	_assert_no_repeat(plays)
	assert_int(submitted.back()[0]).is_equal(CardEnums.ActionType.PASS)


func test_a_cancelled_monster_play_is_not_offered_again() -> void:
	var bot := _make_bot({"monster_zone": 1,
			"hand": [_stub(Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "ALT"))]})
	var submitted: Array = await _prompt(bot)
	assert_array(_plays(submitted, CardEnums.ActionType.PLAY_MONSTER)) \
			.contains_exactly(["ALT/-1"])
	assert_int(submitted.back()[0]).is_equal(CardEnums.ActionType.PASS)


func test_a_cancelled_invasion_moves_on_to_the_other_cards() -> void:
	var bot := _make_bot({"monster_zone": 1, "hand": [
			Cards.battle(8, 1000, "A", [], 2), Cards.battle(8, 1000, "B", [], 2)]})
	bot.playstyle = BotPlayer.Playstyle.INVASION
	(bot.turn_manager as SteppedTurnManager).cancel_all = true
	var submitted: Array = await _prompt(bot)
	assert_array(_plays(submitted, CardEnums.ActionType.INVADE)) \
			.contains_exactly_in_any_order(["A/-1", "B/-1"])
	assert_int(submitted.back()[0]).is_equal(CardEnums.ActionType.PASS)


func test_the_next_turn_forgets_cancelled_plays() -> void:
	var bot := _make_bot({"monster_zone": 1,
			"hand": [_stub(Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "ALT"))]})
	await _prompt(bot, 1)  # the cancelled play; the card is still in hand
	bot.game_state.turn_number += 2
	var submitted: Array = await _prompt(bot, 1)
	assert_array(_plays(submitted, CardEnums.ActionType.PLAY_MONSTER)) \
			.contains_exactly(["ALT/-1"])


func test_kaiju_candidates_leave_out_cancelled_plays() -> void:
	# A real card: rollouts rebuild the table from a snapshot.
	var bot := _make_bot({"monster_zone": 3, "hand": [Real.instance(VANILLA_BATTLE)]})
	(bot.turn_manager as SteppedTurnManager).cancel_all = true
	var cancelled: Array = (await _prompt(bot, 1))[0]
	assert_int(cancelled[0]).is_equal(CardEnums.ActionType.PLAY_BATTLE)
	bot.config = BotConfig.kaiju()
	var planner := KaijuPlanner.new(bot)
	var rollout := KaijuRollout.new(KaijuRollout.snapshot(bot.game_state), 0, bot.config)
	var zones: Array[int] = []
	for cand in planner._enumerate_candidates(rollout, 0, bot.config):
		if cand["action"] == CardEnums.ActionType.PLAY_BATTLE:
			zones.append(cand["params"]["zone_index"])
	assert_array(zones).is_not_empty()  # the other zones stay open
	assert_array(zones).not_contains([cancelled[1]["zone_index"]])
	rollout.release()


func test_a_cancelled_play_chosen_anyway_is_warned_and_passed() -> void:
	var bot := _make_bot({"monster_zone": 1,
			"hand": [_stub(Cards.monster(3, 9000, [CardEnums.CardTrait.GODZILLA], "ALT"))]})
	await _prompt(bot, 1)
	var choice: Array = [CardEnums.ActionType.PLAY_MONSTER, {"hand_index": 0}]
	@warning_ignore("redundant_await")
	await assert_error(func() -> void:
		assert_int(bot._refuse_cancelled(choice)[0]).is_equal(CardEnums.ActionType.PASS)
	).is_push_warning("[Bot] p1: chose a cancelled play again (PLAY_MONSTER ALT); passing instead")


func test_the_same_card_cancelled_in_another_zone_is_warned() -> void:
	var bot := _make_bot({"monster_zone": 1, "hand": [_stub(Cards.battle(3, 9000, "STUB"))]})
	await _prompt(bot, 1)
	@warning_ignore("redundant_await")
	await assert_error(func() -> void:
		await _prompt(bot, 1)
	).is_push_warning("[Bot] p1: PLAY_BATTLE STUB cancelled again this main phase")
