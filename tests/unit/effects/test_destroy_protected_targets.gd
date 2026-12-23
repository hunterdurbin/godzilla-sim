extends GdUnitTestSuite

## A destroy effect's target prompt offers cards that "cannot be destroyed"
## (hunterdurbin/godzilla-sim-issue-tracker#322). Q804 (EBP05-040): "Q: Can
## you choose a card that “cannot be destroyed” as a target for a destroy
## effect? A: Yes, you may choose." (likewise Q228, Q377, Q473, Q606; JA
## 「あえて選択することはできますか」). The protected pick destroys nothing: the
## destroy itself is stopped, and only then is the protecting card noted
## (GameEvents.PASSIVE_DESTROY_PROTECTION). The bot keeps its picks to cards
## the destroy can destroy.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

## EBP01-075: with 3+ Rage and in zones 1-5, it cannot be <Destroy> by the
## opponent's effects.
const KING := "EBP01-075"
const PROTECTED_ZONE := 0
const PLAIN_ZONE := 2


## Player 1 (3 Rage, monster in zone 6) holds EBP01-075 in zone 1 and a plain rank-3 card in
## zone 3; player 0 destroys.
func _state() -> GameState:
	return States.make_state({"current_player_id": 0, "p0": {"monster_zone": 1},
		"p1": {"monster_zone": 6, "rage": 3, "zone_cards": {
			PROTECTED_ZONE: Real.instance(KING), PLAIN_ZONE: Cards.battle(3, 1000, "PLAIN")}}})


func _watch(events: GameEvents) -> Array[String]:
	var seen: Array[String] = []
	events.passive_applied.connect(func(pid: int, card_id: String, kind: String) -> void:
		seen.append("p%d %s %s" % [pid, card_id, kind]))
	return seen


func _as_effect_of_p0(handler: EffectHandler, body: Callable) -> void:
	await handler.check_timing.run_effect(0, Cards.battle(1, 1000, "SRC"), body)
	await handler.check_timing.resolve()


func _any(_card: Dictionary) -> bool:
	return true


func test_destroy_zone_target_offers_the_protected_card() -> void:
	var state := _state()
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var input: ScriptedPlayerInput = session["input"]
	input.answers = {"select_zone": [PROTECTED_ZONE]}
	var seen := _watch(session["events"])

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_target(0, state.players[1], _any, "destroy 1"))

	assert_array(input.calls_of("select_zone")[0]["valid"]).contains_exactly([PROTECTED_ZONE, PLAIN_ZONE])
	# The protected pick destroys nothing, and is noted once — by the destroy.
	assert_bool(state.players[1].zone_has_cards(PROTECTED_ZONE)).is_true()
	assert_bool(state.players[1].zone_has_cards(PLAIN_ZONE)).is_true()
	assert_array(seen).contains_exactly(["p1 %s destroy_protection" % KING])


func test_offering_a_protected_card_notes_nothing() -> void:
	var state := _state()
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var input: ScriptedPlayerInput = session["input"]
	input.answers = {"select_zone": [PLAIN_ZONE]}
	var seen := _watch(session["events"])

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_target(0, state.players[1], _any, "destroy 1"))

	assert_bool(state.players[1].zone_has_cards(PLAIN_ZONE)).is_false()
	assert_array(seen).is_empty()


func test_exact_destroy_zone_targets_lets_the_player_spare_a_destroyable_card() -> void:
	# "Destroy 2" over 2 plain cards and a protected one: choosing the
	# protected card spares a plain one.
	var state := _state()
	state.players[1].push_zone_card(4, Cards.battle(3, 1000, "PLAIN-B"))
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var input: ScriptedPlayerInput = session["input"]
	input.answers = {"select_zones": [[PROTECTED_ZONE, PLAIN_ZONE]]}

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_targets(0, state.players[1], _any, 2, "destroy 2"))

	var asked: Dictionary = input.calls_of("select_zones")[0]
	assert_array(asked["valid"]).contains_exactly([PROTECTED_ZONE, PLAIN_ZONE, 4])
	assert_int(asked["count"]).is_equal(2)
	assert_bool(state.players[1].zone_has_cards(PROTECTED_ZONE)).is_true()
	assert_bool(state.players[1].zone_has_cards(PLAIN_ZONE)).is_false()
	assert_bool(state.players[1].zone_has_cards(4)).is_true()


func test_exact_count_clamps_to_the_offered_cards_protected_included() -> void:
	# "Destroy 2" over 1 plain + 1 protected card: both must be chosen.
	var state := _state()
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var input: ScriptedPlayerInput = session["input"]

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_targets(0, state.players[1], _any, 2, "destroy 2"))

	var asked: Dictionary = input.calls_of("select_zones")[0]
	assert_int(asked["count"]).is_equal(2)
	assert_bool(state.players[1].zone_has_cards(PROTECTED_ZONE)).is_true()
	assert_bool(state.players[1].zone_has_cards(PLAIN_ZONE)).is_false()


func test_a_lone_protected_card_is_still_offered() -> void:
	var state := _state()
	state.players[1].clear_zone(PLAIN_ZONE)
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var input: ScriptedPlayerInput = session["input"]
	var seen := _watch(session["events"])

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_targets(0, state.players[1], _any, 1, "destroy 1"))

	assert_array(input.calls_of("select_zone")[0]["valid"]).contains_exactly([PROTECTED_ZONE])
	assert_bool(state.players[1].zone_has_cards(PROTECTED_ZONE)).is_true()
	assert_array(seen).contains_exactly(["p1 %s destroy_protection" % KING])


func test_destroy_chosen_zone_offers_the_protected_card() -> void:
	var state := _state()
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var input: ScriptedPlayerInput = session["input"]
	input.answers = {"select_zone": [PROTECTED_ZONE]}

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_chosen_zone(0, state.players[1], [PROTECTED_ZONE, PLAIN_ZONE] as Array[int], "destroy 1"))

	assert_array(input.calls_of("select_zone")[0]["valid"]).contains_exactly([PROTECTED_ZONE, PLAIN_ZONE])
	assert_bool(state.players[1].zone_has_cards(PROTECTED_ZONE)).is_true()


func test_rank_budget_offers_the_protected_card_at_its_rank() -> void:
	# "Any number whose total ranks add up to 11 or less": the protected
	# card (rank 8) is offered and, chosen, takes its rank from the budget.
	var state := _state()
	var session := States.make_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var input: ScriptedPlayerInput = session["input"]
	input.answers = {"select_zones": [[PROTECTED_ZONE, PLAIN_ZONE]]}

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zones_within_rank_budget(0, state.players[1], 11))

	var asked: Dictionary = input.calls_of("select_zones")[0]
	assert_array(asked["valid"]).contains_exactly([PROTECTED_ZONE, PLAIN_ZONE])
	assert_int(int((asked["constraints"]["weights"] as Dictionary)[PROTECTED_ZONE])).is_equal(8)
	assert_bool(state.players[1].zone_has_cards(PROTECTED_ZONE)).is_true()
	assert_bool(state.players[1].zone_has_cards(PLAIN_ZONE)).is_false()


# --- The bot ---


## The bot (player 0) answers its own prompts through the rollout input,
## which asks BotPlayer's live pickers.
func _bot_session(state: GameState) -> Dictionary:
	var input := KaijuRolloutInput.new()
	var session := States.make_session(state, input)
	var bot := BotPlayer.new()
	bot.bot_player_id = 0
	bot.config = BotConfig.hard()
	bot.game_state = state
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	input.policy = bot
	input.planner_player_id = 0
	return session


func test_bot_destroys_the_destroyable_card_not_the_bigger_protected_one() -> void:
	var state := _state()
	var session := _bot_session(state)
	var handler: EffectHandler = session["effect_handler"]

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_target(0, state.players[1], _any, "destroy 1"))

	assert_bool(state.players[1].zone_has_cards(PROTECTED_ZONE)).is_true()
	assert_bool(state.players[1].zone_has_cards(PLAIN_ZONE)).is_false()


func test_bot_up_to_destroy_skips_the_protected_card() -> void:
	var state := _state()
	state.players[1].push_zone_card(4, Cards.battle(3, 1000, "PLAIN-B"))
	var session := _bot_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_targets(0, state.players[1], _any, 3, "destroy up to 3", true))

	assert_bool(state.players[1].zone_has_cards(PROTECTED_ZONE)).is_true()
	assert_bool(state.players[1].zone_has_cards(PLAIN_ZONE)).is_false()
	assert_bool(state.players[1].zone_has_cards(4)).is_false()
	assert_array(seen).is_empty()


func test_bot_forced_onto_a_protected_card_still_picks() -> void:
	# Exact "Destroy 2" over 1 plain + 1 protected card: both are picked.
	var state := _state()
	var session := _bot_session(state)
	var handler: EffectHandler = session["effect_handler"]

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_targets(0, state.players[1], _any, 2, "destroy 2"))

	assert_bool(state.players[1].zone_has_cards(PLAIN_ZONE)).is_false()


func test_bot_rank_budget_skips_the_protected_card() -> void:
	var state := _state()
	var session := _bot_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zones_within_rank_budget(0, state.players[1], 11))

	assert_bool(state.players[1].zone_has_cards(PLAIN_ZONE)).is_false()
	assert_array(seen).is_empty()


func test_bot_skips_a_skippable_prompt_offering_only_protected_cards() -> void:
	# "Destroy up to 1" over a lone protected card: the bot declines.
	var state := _state()
	state.players[1].clear_zone(PLAIN_ZONE)
	var session := _bot_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var seen := _watch(session["events"])

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_targets(0, state.players[1], _any, 1, "destroy up to 1", true))

	assert_bool(state.players[1].zone_has_cards(PROTECTED_ZONE)).is_true()
	assert_array(seen).is_empty()


func test_bot_non_destroy_zone_prompt_after_a_destroy_is_unfiltered() -> void:
	# After the destroy's prompt closes, a plain zone prompt (not a destroy)
	# scores the protected card like any other: it has the most CP.
	var state := _state()
	state.players[1].push_zone_card(4, Cards.battle(3, 1000, "PLAIN-B"))
	var session := _bot_session(state)
	var handler: EffectHandler = session["effect_handler"]
	var out := {"zone": -1}

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_target(0, state.players[1], _any, "destroy 1")
		out["zone"] = await handler.select_zone_target(0, 1, [PROTECTED_ZONE, 4] as Array[int], "choose 1"))

	assert_bool(state.players[1].zone_has_cards(PLAIN_ZONE)).is_false()
	assert_int(out["zone"]).is_equal(PROTECTED_ZONE)


## The rollout input, answering the board prompt too (BotPlayer.pick_opponent).
class BoardPickingInput:
	extends KaijuRolloutInput

	func choose_opponent(player_id: int, candidates: Array[int], prompt: String, kind: PlayerInput.OpponentChoice) -> int:
		if player_id != planner_player_id or policy == null:
			return super(player_id, candidates, prompt, kind)
		return policy.pick_opponent(candidates, kind)


func test_bot_all_together_pick_goes_to_the_board_with_a_destroyable_card() -> void:
	# p1 holds only the bigger protected card, p2 a plain one: the PICK_ANY
	# destroy goes to p2's board.
	var state := States.make_table(3, {"p0": {"monster_zone": 1},
		"p1": {"monster_zone": 6, "rage": 3, "zone_cards": {PROTECTED_ZONE: Real.instance(KING)}},
		"p2": {"monster_zone": 6, "zone_cards": {PLAIN_ZONE: Cards.battle(3, 1000, "PLAIN")}}})
	var input := BoardPickingInput.new()
	var session := States.make_session(state, input)
	var bot := BotPlayer.new()
	bot.bot_player_id = 0
	bot.config = BotConfig.hard()
	bot.game_state = state
	bot.rules_engine = session["rules"]
	bot.effect_handler = session["effect_handler"]
	bot.action_handler = session["action_handler"]
	input.policy = bot
	input.planner_player_id = 0
	var handler: EffectHandler = session["effect_handler"]

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_target_among(0, state.get_opponents(0),
				func(_card: Dictionary, _owner_id: int) -> bool: return true, "destroy 1"))

	assert_bool(state.players[1].zone_has_cards(PROTECTED_ZONE)).is_true()
	assert_bool(state.players[2].zone_has_cards(PLAIN_ZONE)).is_false()


# --- The target-prompt flag ---


## Records DestructionEngine.is_destroy_target_prompt_open at each prompt.
class FlagProbe:
	extends ScriptedPlayerInput
	var handler: EffectHandler = null
	var seen: Array[String] = []

	func select_zone(player_id: int, target_player_id: int, valid_zones: Array[int], prompt: String, allow_skip: bool, max_rank: int = -1) -> int:
		seen.append("zone:%s" % handler.destruction.is_destroy_target_prompt_open())
		return super(player_id, target_player_id, valid_zones, prompt, allow_skip, max_rank)

	func select_zones(player_id: int, target_player_id: int, valid_zones: Array[int], count: int, up_to: bool, prompt: String, constraints: Dictionary = {}) -> Array[int]:
		seen.append("zones:%s" % handler.destruction.is_destroy_target_prompt_open())
		return super(player_id, target_player_id, valid_zones, count, up_to, prompt, constraints)

	func choose_opponent(player_id: int, candidates: Array[int], prompt: String, kind: PlayerInput.OpponentChoice) -> int:
		seen.append("board:%s" % handler.destruction.is_destroy_target_prompt_open())
		return super(player_id, candidates, prompt, kind)


func test_the_flag_is_open_only_during_each_target_prompt() -> void:
	var state := States.make_table(3, {"p0": {"monster_zone": 1},
		"p1": {"monster_zone": 8, "zone_cards": {0: Cards.battle(3, 1000, "A"), 1: Cards.battle(3, 1000, "B"),
			2: Cards.battle(3, 1000, "C"), 3: Cards.battle(3, 1000, "D"), 4: Cards.battle(3, 1000, "E"),
			5: Cards.battle(3, 1000, "H")}},
		"p2": {"monster_zone": 6, "zone_cards": {0: Cards.battle(3, 1000, "F"), 1: Cards.battle(3, 1000, "G")}}})
	var probe := FlagProbe.new()
	var session := States.make_session(state, probe)
	var handler: EffectHandler = session["effect_handler"]
	probe.handler = handler
	var opp: PlayerState = state.players[1]
	var closed: Array[bool] = []
	var both := func(_card: Dictionary, _owner_id: int) -> bool: return true

	await _as_effect_of_p0(handler, func() -> void:
		await handler.destroy_zone_target_among(0, state.get_opponents(0), both, "among")
		closed.append(handler.destruction.is_destroy_target_prompt_open())
		await handler.destroy_zone_target(0, opp, _any, "one")
		closed.append(handler.destruction.is_destroy_target_prompt_open())
		await handler.destroy_zone_targets(0, opp, _any, 2, "two")
		closed.append(handler.destruction.is_destroy_target_prompt_open())
		await handler.destroy_chosen_zone(0, opp, [4] as Array[int], "chosen")
		closed.append(handler.destruction.is_destroy_target_prompt_open())
		await handler.destroy_zones_within_rank_budget(0, opp, 6)
		closed.append(handler.destruction.is_destroy_target_prompt_open())
		await handler.select_zone_target(0, 2, [0, 1] as Array[int], "not a destroy"))

	assert_array(probe.seen).contains_exactly(["board:true", "zone:true", "zone:true", "zones:true",
		"zone:true", "zones:true", "zone:false"])
	assert_array(closed).contains_exactly([false, false, false, false, false])
