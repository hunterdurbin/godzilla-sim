extends GdUnitTestSuite

## hunterdurbin/godzilla-sim-issue-tracker#49: a destroy, a discard from the
## hand and a monster move are caused by the effect controller
## (CheckTiming.effect_controller_id: the player whose card's code is
## running), never the player whose ability happens to be resolving. The
## "caused_by_opponent" gates and the destroy log line judge it:
##   - card code the engine runs outside CheckTiming.run_effect (a passive, a
##     replacement, an on_destroy resolved on the spot) opens its own scope,
##     so an opponent's effect still counts as the opponent;
##   - nested card code is judged by the innermost controller, the code
##     doing it;
##   - a rule (crush, overload, the Gain Rage discard) names no controller,
##     whatever scope is open.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")

const ON_DESTROY_PATH := "test://on_destroy_destroys_opponent_zone_2"


## "When this card is <Destroy>: <Destroy> the battle card in your
## opponent's zone 3."
class EffectRetaliate:
	extends CardEffect

	func on_destroy(ctx: EffectContext, _zone_idx: int) -> void:
		await ctx.effect_handler.destroy_zones(ctx.opponent, [2] as Array[int])


func _handler(state: GameState, input: ScriptedPlayerInput = null) -> EffectHandler:
	var session := States.make_session(state, input) if input else States.make_session(state)
	return session["effect_handler"]



func _tokens_of(tokens: Array[Dictionary], type: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t in tokens:
		if str(t.get("type", "")) == type:
			out.append(t)
	return out


# --- Destroy ---


## EBP01-075 (p0's zone 3, p0 at 3 Rage): "cannot be <Destroy> by your
## opponent's effects".
func _protected_075_state() -> GameState:
	return States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP01-075")}, "rage": 3}})


func test_an_opponents_destroy_outside_run_effect_is_stopped_by_ebp01_075() -> void:
	var state := _protected_075_state()
	var handler := _handler(state)

	await States.as_card_code_of(handler, 1, func() -> void:
		await handler.destroy_zones(state.players[0], [2] as Array[int]))

	assert_bool(state.players[0].zone_has_cards(2)).is_true()


func test_an_opponent_card_script_destroying_outside_run_effect_is_stopped_by_ebp01_075() -> void:
	# EBP01-033: "<Enter> <Destroy> all battle cards in your zones and your
	# opponent's zones" — its hook run by an engine site outside run_effect.
	var source := Real.instance("EBP01-033", 1)
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP01-075"),
			4: Cards.battle(2, 2000, "UNPROTECTED")}, "rage": 3}})
	var handler := _handler(state)

	await States.as_card_code_of(handler, 1, func() -> void:
		# Not redundant: EBP01-033's override awaits the destroys.
		@warning_ignore("redundant_await")
		await handler.get_effect(source).on_enter(EffectContext.create(state, 1, source, handler)))

	assert_bool(state.players[0].zone_has_cards(4)).is_false()
	assert_bool(state.players[0].zone_has_cards(2)).is_true()


func test_a_destroy_by_nested_card_code_is_judged_by_its_controller(controller_id: int, survives: bool,
		test_parameters := [
			[1, true],   # p1's code inside p0's resolving ability: the opponent's, protected
			[0, false],  # p0's code inside p1's resolving ability: its own, destroyed
		]) -> void:
	var state := _protected_075_state()
	var handler := _handler(state)

	await handler.check_timing.run_effect(1 - controller_id, {"id": "FX-RESOLVING"}, func() -> void:
		await States.as_card_code_of(handler, controller_id, func() -> void:
			await handler.destroy_zones(state.players[0], [2] as Array[int])))

	assert_bool(state.players[0].zone_has_cards(2)).override_failure_message(
			"controller=%d" % controller_id).is_equal(survives)


func test_an_on_destroy_resolved_on_the_spot_destroys_as_its_own_controller() -> void:
	# p1's ability destroys p0's card; that card's on_destroy (resolved on the
	# spot, inside p1's ability) destroys p1's EBP01-075 — p0's effect, the
	# opponent's for it: protected. (The site EBP05-034's on_destroy runs at.)
	var retaliator := Cards.battle(1, 1000, "RETALIATOR")
	retaliator["effect_script"] = ON_DESTROY_PATH
	var state := States.make_state({
		"p0": {"zone_cards": {3: retaliator}},
		"p1": {"zone_cards": {2: Real.instance("EBP01-075", 1)}, "rage": 3},
	})
	var handler := _handler(state)
	handler.registry.register_for_test(ON_DESTROY_PATH, EffectRetaliate.new(), ["on_destroy"])

	await handler.check_timing.run_effect(1, {"id": "P1-FX"}, func() -> void:
		await handler.destroy_zones(state.players[0], [3] as Array[int]))

	assert_bool(state.players[0].zone_has_cards(3)).is_false()
	assert_bool(state.players[1].zone_has_cards(2)).is_true()


func test_an_opponents_strategy_destroy_outside_run_effect_is_stopped_by_ebp04_048() -> void:
	# EBP04-048 Little Godzilla: "Your strategy cards in play cannot be
	# <Destroy> by your opponent's effects."
	var strategy := Cards.strategy(2, "MY-STRAT")
	var state := States.make_state({"p0": {"zone_cards": {2: Real.instance("EBP04-048")},
			"strategy_zones": [strategy]}})
	var handler := _handler(state)

	await States.as_card_code_of(handler, 1, func() -> void:
		await handler.destroy_strategy_zone(state.players[0], 0))

	assert_dict(state.players[0].strategy_zones[0]).is_equal(strategy)


func test_an_opponents_destroy_outside_run_effect_triggers_ebp05_034() -> void:
	# EBP05-034: "When this card is <Destroy> by your opponent's effect, …" —
	# its on_destroy resolves on the spot inside the destroy.
	var card := Real.instance("EBP05-034")
	var state := States.make_state({"p0": {"zone_cards": {2: card}}})
	var handler := _handler(state)
	var fired: Array[String] = []
	handler.events = GameEvents.new()
	handler.events.effect_resolving.connect(func(_p: int, c: Dictionary) -> void:
		fired.append(str(c.get("id", ""))))

	await States.as_card_code_of(handler, 1, func() -> void:
		await handler.destroy_zones(state.players[0], [2] as Array[int]))

	assert_array(fired).contains([str(card.get("id"))])


func test_a_crush_during_the_opponents_ability_is_a_rule_for_ebp03_052() -> void:
	# EBP03-052 M.O.G.U.E.R.A.: "When this card would be <Destroy> by an
	# opponent's effect, add all cards under this card to your hand." A crush
	# is a rule action (11.3.3): no rescue, even while the opponent's ability
	# resolves. Q471: "Q: If this card is destroyed when your monster is
	# countered or moved by an opponent’s effect, does its “destroyed by an
	# effect” ability trigger? A: No, it does not."
	var card := Real.instance("EBP03-052")
	var state := States.make_state({"allow_illegal": true,
			"p0": {"monster_zone": 3, "zone_cards": {2: Cards.battle(2, 2000, "UNDER")}}})
	state.players[0].push_zone_card(2, card)
	var handler := _handler(state)

	await handler.check_timing.run_effect(1, {"id": "OPP-FX"}, func() -> void:
		handler.check_timing.crush_now(0))

	assert_bool(state.players[0].zone_has_cards(2)).is_false()
	assert_int(state.players[0].hand.size()).is_equal(0)


func test_an_overload_during_the_opponents_ability_ignores_ebp01_075() -> void:
	# Overload is a rule action (11.5.1), not the opponent's effect. Q573: "Q: If
	# a battle card is played into a zone that already has a battle card, what
	# happens to the original one? A: It is destroyed and sent to the discard
	# pile."
	var state := _protected_075_state()
	var handler := _handler(state)

	await handler.check_timing.run_effect(1, {"id": "OPP-FX"}, func() -> void:
		handler.destruction.destroy(state.players[0], 2, DestructionEngine.Cause.OVERLOAD))

	assert_bool(state.players[0].zone_has_cards(2)).is_false()


func test_the_destroy_log_line_names_the_controller_outside_run_effect() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Cards.battle(2, 2000, "TARGET")}}})
	var handler := _handler(state)
	var tokens: Array[Dictionary] = []
	handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))

	await States.as_card_code_of(handler, 1, func() -> void:
		await handler.destroy_zones(state.players[0], [2] as Array[int]))

	var lines := _tokens_of(tokens, "effect_destroyed_card")
	assert_int(lines.size()).is_equal(1)
	if lines.size() != 1:
		return
	assert_int(int(lines[0]["source_player_id"])).is_equal(1)
	assert_str(str(lines[0]["source_id"])).is_equal("FX-1")
	assert_str(str(lines[0]["destroyed_id"])).is_equal("TARGET")


func test_the_destroy_log_line_names_the_controller_not_the_resolving_ability() -> void:
	# p1's ability resolves, but the destroy is p0's card code: the line names
	# p0 and p0's card.
	var state := States.make_state({"p1": {"zone_cards": {2: Cards.battle(2, 2000, "TARGET")}}})
	var handler := _handler(state)
	var tokens: Array[Dictionary] = []
	handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))

	await handler.check_timing.run_effect(1, {"id": "P1-FX"}, func() -> void:
		await States.as_card_code_of(handler, 0, func() -> void:
			await handler.destroy_zones(state.players[1], [2] as Array[int])))

	var lines := _tokens_of(tokens, "effect_destroyed_card")
	assert_int(lines.size()).is_equal(1)
	if lines.size() != 1:
		return
	assert_int(int(lines[0]["source_player_id"])).is_equal(0)
	assert_str(str(lines[0]["source_id"])).is_equal("FX-0")


# --- Discard from hand ---


func test_an_opponent_caused_discard_outside_run_effect_fires_ebp04_046() -> void:
	# EBP04-046 Rodan(2004): "When this card is discarded from your hand by
	# your opponent's effect, you may play this card."
	var card := Real.instance("EBP04-046")
	var state := States.make_state({"p0": {"hand": [card]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [4]}
	var handler := _handler(state, input)

	await States.as_card_code_of(handler, 1, func() -> void:
		await handler.discard_hand_to(0, 0))
	await handler.check_timing.resolve()

	assert_str(str(state.players[0].get_zone_top_card(4).get("id"))).is_equal(str(card.get("id")))


func test_a_discard_by_nested_card_code_is_judged_by_its_controller(controller_id: int, fires: bool,
		test_parameters := [
			[1, true],   # p1's code inside p0's resolving ability
			[0, false],  # p0's own code inside p1's resolving ability
		]) -> void:
	var card := Real.instance("EBP04-046")
	var state := States.make_state({"p0": {"hand": [card]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [4]}
	var handler := _handler(state, input)

	await handler.check_timing.run_effect(1 - controller_id, {"id": "FX-RESOLVING"}, func() -> void:
		await States.as_card_code_of(handler, controller_id, func() -> void:
			await handler.select_hand_card(0, func(_c: Dictionary) -> bool: return true, "")))
	await handler.check_timing.resolve()

	assert_bool(state.players[0].zone_has_cards(4)).override_failure_message(
			"controller=%d" % controller_id).is_equal(fires)


func test_the_gain_rage_discard_during_the_opponents_ability_is_a_rule_for_ebp04_046() -> void:
	var card := Real.instance("EBP04-046")
	var state := States.make_state({"p0": {"hand": [card]}})
	var input := ScriptedPlayerInput.new()
	input.answers = {"select_zone": [4]}
	var handler := _handler(state, input)

	await handler.check_timing.run_effect(1, {"id": "OPP-FX"}, func() -> void:
		handler.mover.discard_from_hand(0, [card] as Array[Dictionary], CardMover.DiscardCause.GAIN_RAGE))
	await handler.check_timing.resolve()

	assert_int(input.count_calls("select_zone")).is_equal(0)
	assert_bool(state.players[0].zone_has_cards(4)).is_false()


## hunterdurbin/godzilla-sim-issue-tracker#141: the discard-from-hand line
## names the effect controller and its card, like the destroy line.
func test_an_opponents_discard_outside_run_effect_logs_its_line() -> void:
	var state := States.make_state({"p0": {"hand": [Cards.battle(1, 1000, "GONE")]}})
	var handler := _handler(state)
	var tokens: Array[Dictionary] = []
	handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))

	await States.as_card_code_of(handler, 1, func() -> void:
		await handler.discard_hand_to(0, 0))

	var lines := _tokens_of(tokens, "effect_discarded_cards")
	assert_int(lines.size()).is_equal(1)
	if lines.size() != 1:
		return
	assert_int(int(lines[0]["source_player_id"])).is_equal(1)
	assert_str(str(lines[0]["source_id"])).is_equal("FX-1")
	assert_int(int(lines[0]["player_id"])).is_equal(0)
	assert_array(lines[0]["card_ids"]).contains_exactly(["GONE"])
	assert_bool(bool(lines[0]["from_hand"])).is_true()


func test_the_discard_line_names_the_controller_not_the_resolving_ability() -> void:
	# p1's ability resolves, but the discard is p0's card code.
	var state := States.make_state({"p1": {"hand": [Cards.battle(1, 1000, "GONE")]}})
	var handler := _handler(state)
	var tokens: Array[Dictionary] = []
	handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))

	await handler.check_timing.run_effect(1, {"id": "P1-FX"}, func() -> void:
		await States.as_card_code_of(handler, 0, func() -> void:
			await handler.discard_hand_to(1, 0)))

	var lines := _tokens_of(tokens, "effect_discarded_cards")
	assert_int(lines.size()).is_equal(1)
	if lines.size() != 1:
		return
	assert_int(int(lines[0]["source_player_id"])).is_equal(0)
	assert_str(str(lines[0]["source_id"])).is_equal("FX-0")


# --- Leave: the cards under a leaving card ---


func test_the_cards_under_a_leaving_card_are_logged_with_the_controller_outside_run_effect() -> void:
	var state := States.make_state({"p0": {"zone_cards": {2: Cards.battle(1, 1000, "UNDER")}}})
	state.players[0].push_zone_card(2, Cards.battle(2, 2000, "TOP"))
	var handler := _handler(state)
	var tokens: Array[Dictionary] = []
	handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))

	await States.as_card_code_of(handler, 1, func() -> void:
		handler.move_zone_card_to_deck_bottom(state.players[0], state.players[0].get_zone_top_card(2)))

	var lines := _tokens_of(tokens, "effect_discarded_cards")
	assert_int(lines.size()).is_equal(1)
	if lines.size() != 1:
		return
	assert_int(int(lines[0]["source_player_id"])).is_equal(1)
	assert_str(str(lines[0]["source_id"])).is_equal("FX-1")
	assert_int(int(lines[0]["player_id"])).is_equal(0)
	assert_array(lines[0]["card_ids"]).contains_exactly(["UNDER"])
	assert_bool(bool(lines[0]["from_hand"])).is_false()


func test_a_replaced_crush_names_the_replacing_card_not_the_opponents_ability() -> void:
	# EBP05-030 Godzilla(2023): "When this card would be <Destroy>, place it on
	# the bottom of your deck instead." A crush is a rule (no controller), so
	# the cards under it go to the discard pile by the replacement effect: the
	# line names p0's EBP05-030, not p1's resolving ability.
	var card := Real.instance("EBP05-030")
	var state := States.make_state({"allow_illegal": true,
			"p0": {"monster_zone": 3, "zone_cards": {2: Cards.battle(2, 2000, "UNDER")}}})
	state.players[0].push_zone_card(2, card)
	var handler := _handler(state)
	var tokens: Array[Dictionary] = []
	handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))

	await handler.check_timing.run_effect(1, {"id": "OPP-FX"}, func() -> void:
		handler.check_timing.crush_now(0))

	var lines := _tokens_of(tokens, "effect_discarded_cards")
	assert_int(lines.size()).is_equal(1)
	if lines.size() != 1:
		return
	assert_int(int(lines[0]["source_player_id"])).is_equal(0)
	assert_str(str(lines[0]["source_id"])).is_equal(str(card.get("id")))
	assert_array(lines[0]["card_ids"]).contains_exactly(["UNDER"])


# --- Discard pile return (EBP05-020) ---


## EBP05-020 King Ghidorah(1965) as p0's monster: "Your discard pile cannot
## be returned to your deck by your opponent's battle card effects."
func _ghidorah_state() -> GameState:
	var state := States.make_state({"p0": {"current_monster": Real.instance("EBP05-020")}})
	state.players[0].discard_pile.append(Cards.battle(1, 1000, "D1"))
	return state


func test_an_opponents_discard_return_outside_run_effect_is_stopped_by_ebp05_020() -> void:
	var state := _ghidorah_state()
	var handler := _handler(state)

	await States.as_card_code_of(handler, 1, func() -> void:
		handler.shuffle_discard_into_deck(0), Cards.battle(1, 1000, "OPP-BATTLE"))

	assert_int(state.players[0].discard_pile.size()).is_equal(1)


func test_a_discard_return_by_nested_card_code_is_judged_by_its_controller(controller_id: int, stopped: bool,
		test_parameters := [
			[1, true],   # p1's battle card code inside p0's resolving ability
			[0, false],  # p0's own battle card code inside p1's resolving ability
		]) -> void:
	var state := _ghidorah_state()
	var handler := _handler(state)

	await handler.check_timing.run_effect(1 - controller_id, Cards.battle(1, 1000, "RESOLVING"), func() -> void:
		await States.as_card_code_of(handler, controller_id, func() -> void:
			handler.shuffle_discard_into_deck(0), Cards.battle(1, 1000, "BATTLE-%d" % controller_id)))

	assert_int(state.players[0].discard_pile.size()).override_failure_message(
			"controller=%d" % controller_id).is_equal(1 if stopped else 0)


# --- Monster move ---


## p1's monster in zone 3 under EBP04-076 Godzilla's Dormancy ("your monster
## cannot be moved by your opponent's effects").
func _dormant_state() -> GameState:
	return States.make_state({"p1": {"monster_zone": 3, "strategy_zones": [Real.instance("EBP04-076")]}})


func test_an_opponents_move_outside_run_effect_is_stopped_by_ebp04_076() -> void:
	var state := _dormant_state()
	var handler := _handler(state)
	var teleported: Array[bool] = []

	await States.as_card_code_of(handler, 0, func() -> void:
		teleported.append(handler.teleport_monster(1, 5))
		handler.advance_monster_to_zone(1, 4)
		handler.retreat_monster_to_zone(1, 2))

	assert_array(teleported).contains_exactly([false])
	assert_int(state.players[1].monster_zone).is_equal(3)


func test_a_move_by_nested_card_code_is_judged_by_its_controller(controller_id: int, expected_zone: int,
		test_parameters := [
			[0, 3],  # p0's code inside p1's resolving ability: stopped
			[1, 5],  # p1's own code inside p0's resolving ability: moves
		]) -> void:
	var state := _dormant_state()
	var handler := _handler(state)

	await handler.check_timing.run_effect(1 - controller_id, {"id": "FX-RESOLVING"}, func() -> void:
		await States.as_card_code_of(handler, controller_id, func() -> void:
			handler.teleport_monster(1, 5)))

	assert_int(state.players[1].monster_zone).override_failure_message(
			"controller=%d" % controller_id).is_equal(expected_zone)


func test_an_opponents_advance_outside_run_effect_is_stopped_by_ebp05_012() -> void:
	# EBP05-012: "This card cannot be advanced by your opponent's effects."
	var state := States.make_state({"p1": {"monster_zone": 3, "current_monster": Real.instance("EBP05-012", 1)}})
	var handler := _handler(state)

	await States.as_card_code_of(handler, 0, func() -> void:
		handler.advance_monster_to_zone(1, 5))
	assert_int(state.players[1].monster_zone).is_equal(3)

	await States.as_card_code_of(handler, 1, func() -> void:
		handler.advance_monster_to_zone(1, 5))
	assert_int(state.players[1].monster_zone).is_equal(5)


# --- Rage reduction (hunterdurbin/godzilla-sim-issue-tracker#144) ---


## EBP03-004 Godzilla(2001) as p0's monster in zone 4 on p1's turn: "<Opponent's
## Turn> <Awakening4> This card's <Rage> cannot be reduced by your opponent's
## effects."
func _rage_guard_state() -> GameState:
	return States.make_state({"current_player_id": 1,
		"p0": {"current_monster": Real.instance("EBP03-004"), "monster_zone": 4, "rage": 2}})


func test_an_opponents_rage_reduction_outside_run_effect_is_stopped_by_ebp03_004() -> void:
	var state := _rage_guard_state()
	var handler := _handler(state)

	await States.as_card_code_of(handler, 1, func() -> void:
		handler.reduce_rage(0, 1))
	assert_int(state.players[0].rage).is_equal(2)

	await States.as_card_code_of(handler, 0, func() -> void:
		handler.reduce_rage(0, 1))
	assert_int(state.players[0].rage).is_equal(1)


func test_an_opponent_card_script_reducing_rage_outside_run_effect_is_stopped_by_ebp03_004() -> void:
	# EBP01-024 Minilla: "<Enter> Reduce your opponent's <Rage> by 1." — its
	# hook run by an engine site outside run_effect.
	var minilla := Real.instance("EBP01-024", 1)
	var state := _rage_guard_state()
	var handler := _handler(state)

	await States.as_card_code_of(handler, 1, func() -> void:
		handler.get_effect(minilla).on_enter(EffectContext.create(state, 1, minilla, handler)), minilla)

	assert_int(state.players[0].rage).is_equal(2)


func test_a_rage_reduction_by_nested_card_code_is_judged_by_its_controller(controller_id: int, expected_rage: int,
		test_parameters := [
			[1, 2],  # p1's code inside p0's resolving ability: the opponent's, prevented
			[0, 1],  # p0's code inside p1's resolving ability: its own, reduces
		]) -> void:
	var state := _rage_guard_state()
	var handler := _handler(state)

	await handler.check_timing.run_effect(1 - controller_id, {"id": "FX-RESOLVING"}, func() -> void:
		await States.as_card_code_of(handler, controller_id, func() -> void:
			handler.reduce_rage(0, 1)))

	assert_int(state.players[0].rage).override_failure_message(
			"controller=%d" % controller_id).is_equal(expected_rage)


func test_halving_and_setting_rage_to_zero_are_judged_by_the_controller(controller_id: int, expected_rage: int,
		test_parameters := [
			[1, 4],  # the opponent's: prevented
			[0, 0],  # its own: halved 4 -> 2, then set to 0
		]) -> void:
	var state := _rage_guard_state()
	state.players[0].set_rage(4)
	var handler := _handler(state)

	await States.as_card_code_of(handler, controller_id, func() -> void:
		handler.reduce_rage_by_half(0)
		handler.set_rage_to_zero(0))

	assert_int(state.players[0].rage).override_failure_message(
			"controller=%d" % controller_id).is_equal(expected_rage)


func test_the_start_phase_rage_reset_during_the_opponents_card_code_is_a_rule() -> void:
	# 7.2.4's reset names no controller, whatever card code is open around it:
	# EBP03-004 judges only the opponent's effects, so it does not stop it.
	var state := _rage_guard_state()
	var handler := _handler(state)

	await States.as_card_code_of(handler, 1, func() -> void:
		await handler.rage_mover.reset(0))

	assert_int(state.players[0].rage).is_equal(0)


func test_the_bot_hint_plans_the_opponents_reduction_with_no_card_code_running() -> void:
	# A bot_can_fulfill_* hint asks about its owner's effect before any card
	# code runs: EBP03-004 stops p1's planned reduction, halving included.
	var state := _rage_guard_state()
	var handler := _handler(state)

	assert_bool(CardEffect.opponent_rage_reducible_now(state.players[1], state.players[0], handler)).is_false()
	assert_int(handler.queries.get_reducible_rage_by_opponent(0)).is_equal(0)
	assert_int(handler.get_half_reducible_rage_by_opponent(0)).is_equal(0)
	state.current_player_id = 0
	assert_bool(CardEffect.opponent_rage_reducible_now(state.players[1], state.players[0], handler)).is_true()
	assert_int(handler.get_half_reducible_rage_by_opponent(0)).is_equal(1)


# --- Deck, shuffle and placed-under log lines (hunterdurbin/godzilla-sim-issue-tracker#144) ---


## Run `body` as p1's card code outside run_effect, then as p0's card code
## nested in p1's resolving ability: the line names the controller's card both
## times ("FX-1", then "FX-0"), never the resolving ability's.
func _source_ids_of(handler: EffectHandler, type: String, body: Callable) -> Array:
	var tokens: Array[Dictionary] = []
	handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))
	await States.as_card_code_of(handler, 1, body)
	await handler.check_timing.run_effect(1, {"id": "P1-FX"}, func() -> void:
		await States.as_card_code_of(handler, 0, body))
	var ids: Array = []
	for line in _tokens_of(tokens, type):
		ids.append(str(line["source_id"]))
	return ids


func test_the_shuffle_into_deck_line_names_the_controller() -> void:
	var state := States.make_state({})
	var handler := _handler(state)
	var ids := await _source_ids_of(handler, "effect_shuffled_cards_into_deck", func() -> void:
		handler.shuffle_cards_into_deck(0, [Cards.battle(1, 1000, "BACK")] as Array[Dictionary]))
	assert_array(ids).contains_exactly(["FX-1", "FX-0"])


func test_the_shuffle_hand_into_deck_line_names_the_controller() -> void:
	var state := States.make_state({})
	var handler := _handler(state)
	var ids := await _source_ids_of(handler, "effect_shuffled_hand_into_deck", func() -> void:
		state.players[0].add_to_hand(Cards.battle(1, 1000, "HAND"))
		handler.shuffle_hand_into_deck(0))
	assert_array(ids).contains_exactly(["FX-1", "FX-0"])


func test_the_deck_bottom_line_names_the_controller() -> void:
	var state := States.make_state({})
	var handler := _handler(state)
	var ids := await _source_ids_of(handler, "effect_put_card_on_bottom_of_deck", func() -> void:
		var card := Cards.battle(1, 1000, "TOP")
		state.players[0].push_zone_card(2, card)
		handler.move_zone_card_to_deck_bottom(state.players[0], card)
		handler.put_card_on_bottom_of_deck(0, Cards.battle(1, 1000, "FROM-HAND")))
	assert_array(ids).contains_exactly(["FX-1", "FX-1", "FX-0", "FX-0"])


func test_the_placed_under_monster_line_names_the_controller() -> void:
	var state := States.make_state({"p0": {"current_monster": Cards.monster(1, 5000, [], "MON")}})
	var handler := _handler(state)
	var ids := await _source_ids_of(handler, "effect_placed_under_monster", func() -> void:
		handler.place_cards_under_monster(0, [Cards.battle(1, 1000, "UNDER")] as Array[Dictionary]))
	assert_array(ids).contains_exactly(["FX-1", "FX-0"])


func test_the_placed_under_strategy_line_names_the_controller() -> void:
	var strategy := Cards.strategy(1, "STRAT")
	var state := States.make_state({"p0": {"strategy_zones": [strategy]}})
	var handler := _handler(state)
	var ids := await _source_ids_of(handler, "effect_placed_under_strategy", func() -> void:
		state.players[0].push_zone_card(2, Cards.battle(1, 1000, "STACK"))
		handler.place_battle_cards_under_strategy(0, [2] as Array[int], strategy))
	assert_array(ids).contains_exactly(["FX-1", "FX-0"])


func test_the_hand_and_deck_top_lines_name_the_controller() -> void:
	var state := States.make_state({})
	var handler := _handler(state)
	var tokens: Array[Dictionary] = []
	handler.log_message.connect(func(t: Dictionary) -> void: tokens.append(t))
	var body := func() -> void:
		handler.add_card_to_hand(0, Cards.battle(1, 1000, "A"))
		handler.add_cards_to_hand(0, [Cards.battle(1, 1000, "B")] as Array[Dictionary])
		handler.put_card_on_top_of_deck(0, Cards.battle(1, 1000, "C"))
		var d := Cards.battle(1, 1000, "D")
		state.players[0].discard_pile.append(d)
		handler.return_discard_to_hand(0, d)

	await States.as_card_code_of(handler, 1, body)
	await handler.check_timing.run_effect(1, {"id": "P1-FX"}, func() -> void:
		await States.as_card_code_of(handler, 0, body))

	for type: String in ["effect_added_card_to_hand", "effect_added_cards_to_hand",
			"effect_put_card_on_top_of_deck", "effect_returned_card_to_hand"]:
		var ids: Array = []
		for line in _tokens_of(tokens, type):
			ids.append(str(line["source_id"]))
		assert_array(ids).override_failure_message(type).contains_exactly(["FX-1", "FX-0"])


func test_the_effect_play_line_names_the_controller() -> void:
	# Outside run_effect (an opponent's hook) and nested card code under
	# another player's ability: the line names the card code doing the play
	# (hunterdurbin/godzilla-sim-issue-tracker#146).
	var state := States.make_state({})
	var handler := _handler(state)
	var ids := await _source_ids_of(handler, "effect_played_card", func() -> void:
		state.players[0].zones[2].clear()
		var card := Cards.battle(1, 1000, "PLAYED")
		state.players[0].hand.append(card)
		handler.play_battle_card_from_hand(0, card, 2))
	assert_array(ids).contains_exactly(["FX-1", "FX-0"])
