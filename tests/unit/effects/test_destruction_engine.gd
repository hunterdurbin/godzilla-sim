extends GdUnitTestSuite

## DestructionEngine.destroy — the single destroy operation. The cause
## (effect / Crush / Overload) is its only behaviour switch:
##   - replacement effects (on_would_be_destroyed) apply for all three;
##   - destruction protection applies to effect destroys only (every
##     protecting card is worded "by your opponent's effects");
##   - <Revenge> fires for effect and Crush, never for Overload (12.7.2);
##   - on_destroy and the ally / opponent destroyed watchers fire for all
##     three, unless a replacement effect moved the card instead.
## The module moves the cards and returns the StandbyEntry objects the
## destruction triggered; the caller submits them.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")

const Cause := DestructionEngine.Cause

const REVENGE := "test://destroy_revenge"
const REPLACE := "test://destroy_replace"
const PROTECTED := "test://destroy_cannot_be_destroyed"
const LEAVE := "test://destroy_leave"
const WATCHER := "test://destroy_ally_watcher"
const OPP_WATCHER := "test://destroy_opponent_watcher"
const SELF_DESTROY := "test://destroy_own_on_destroy"

## Target zone for every test: away from the default monster zone (1), so no
## crush rule action interferes.
const ZONE := 4


class RecordRevenge:
	extends CardEffect
	var seen: Array = []

	func on_revenge(ctx: EffectContext) -> void:
		seen.append("revenge:%s" % ctx.card_data.get("id"))


## <Destroy> replacement: moves to the deck bottom instead (EBP01-080 style).
class ReplaceDestroy:
	extends CardEffect

	func on_would_be_destroyed(_ctx: EffectContext) -> bool:
		return true


## Unconditional "cannot be <Destroy>".
class CannotBeDestroyed:
	extends CardEffect

	func can_be_destroyed(_ctx: EffectContext) -> bool:
		return false


class RecordLeave:
	extends CardEffect
	var seen: Array = []

	func on_leave_play(ctx: EffectContext, zone_index: int) -> void:
		seen.append("leave:%s:%d" % [ctx.card_data.get("id"), zone_index])


## Watches its owner's other battle cards being destroyed.
class RecordAllyDestroyed:
	extends CardEffect
	var seen: Array = []

	func on_ally_zone_card_destroyed(_ctx: EffectContext, destroyed_card: Dictionary, zone_idx: int) -> void:
		seen.append("ally_destroyed:%s:%d" % [destroyed_card.get("id"), zone_idx])


## Watches the opponent's battle cards being destroyed.
class RecordOpponentDestroyed:
	extends CardEffect
	var seen: Array = []

	func on_opponent_zone_card_destroyed(_ctx: EffectContext, destroyed_card: Dictionary, zone_idx: int) -> void:
		seen.append("opp_destroyed:%s:%d" % [destroyed_card.get("id"), zone_idx])


## Its own "when this card is <Destroy>" ability.
class RecordOwnDestroy:
	extends CardEffect
	var seen: Array = []

	func on_destroy(ctx: EffectContext, zone_idx: int) -> void:
		seen.append("destroy:%s:%d" % [ctx.card_data.get("id"), zone_idx])


func _handler(state: GameState, input: PlayerInput = null) -> EffectHandler:
	var handler := EffectHandler.new()
	handler.setup(state, input if input else ScriptedPlayerInput.new())
	return handler


func _card(id: String, script_path: String) -> Dictionary:
	var c := Cards.battle(1, 5000, id)
	c["effect_script"] = script_path
	return c


func _state_with(card: Dictionary) -> GameState:
	return States.make_state({"p0": {"zone_cards": {ZONE: card}}})


func _resolve(handler: EffectHandler, _outcome: DestructionEngine.Outcome) -> void:
	## Takes the destroy's outcome only to sequence the destroy first: the
	## destroy submitted its abilities to standby itself.
	await handler.check_timing.resolve()


# --- Plain destroy ---

func test_destroy_moves_stack_to_discard_and_counts_as_destroyed() -> void:
	for cause: DestructionEngine.Cause in [Cause.EFFECT, Cause.CRUSH, Cause.OVERLOAD]:
		var card := Cards.battle(1, 5000, "PLAIN")
		var state := _state_with(card)
		var handler := _handler(state)
		var p0 := state.players[0]

		var outcome := handler.destruction.destroy(p0, ZONE, cause)

		assert_dict(outcome.card).is_equal(card)
		assert_bool(outcome.replaced).is_false()
		assert_bool(p0.zone_has_cards(ZONE)).is_false()
		assert_bool(p0.discard_pile.has(card)).is_true()
		assert_bool(p0.cards_destroyed_this_turn.has(card)).is_true()
		handler.teardown()


func test_destroy_empty_zone_is_a_no_op() -> void:
	var state := States.make_state()
	var handler := _handler(state)
	var outcome := handler.destruction.destroy(state.players[0], ZONE, Cause.EFFECT)
	assert_dict(outcome.card).is_empty()
	assert_bool(handler.check_timing.has_pending()).is_false()
	handler.teardown()


# --- Replacement: all three causes ---

func test_replacement_applies_for_every_cause() -> void:
	for cause: DestructionEngine.Cause in [Cause.EFFECT, Cause.CRUSH, Cause.OVERLOAD]:
		var card := _card("REPL", REPLACE)
		var state := _state_with(card)
		var handler := _handler(state)
		handler.registry.register_for_test(REPLACE, ReplaceDestroy.new(), ["on_would_be_destroyed"])
		var p0 := state.players[0]

		var outcome := handler.destruction.destroy(p0, ZONE, cause)

		assert_bool(outcome.replaced).override_failure_message("cause %d" % cause).is_true()
		assert_bool(p0.zone_has_cards(ZONE)).is_false()
		assert_dict(p0.main_deck.back()).is_equal(card)
		assert_bool(p0.discard_pile.has(card)).is_false()
		assert_bool(p0.cards_destroyed_this_turn.has(card)).is_false()
		handler.teardown()


func test_replaced_card_still_triggers_leave_play_but_not_revenge() -> void:
	for cause: DestructionEngine.Cause in [Cause.EFFECT, Cause.CRUSH, Cause.OVERLOAD]:
		var card := _card("REPL", REPLACE)
		var state := _state_with(card)
		var handler := _handler(state)
		var effect := RecordLeaveReplaceRevenge.new()
		handler.registry.register_for_test(REPLACE, effect,
				["on_would_be_destroyed", "on_leave_play", "on_revenge"])

		await _resolve(handler, handler.destruction.destroy(state.players[0], ZONE, cause))

		assert_array(effect.seen).override_failure_message("cause %d" % cause) \
			.contains_exactly(["leave"])
		handler.teardown()


class RecordLeaveReplaceRevenge:
	extends CardEffect
	var seen: Array = []

	func on_would_be_destroyed(_ctx: EffectContext) -> bool:
		return true

	func on_leave_play(_ctx: EffectContext, _zone_index: int) -> void:
		seen.append("leave")

	func on_revenge(_ctx: EffectContext) -> void:
		seen.append("revenge")


# --- Protection: effect only ---

func test_protection_stops_an_effect_destroy() -> void:
	var card := _card("SAFE", PROTECTED)
	var state := _state_with(card)
	var handler := _handler(state)
	handler.registry.register_for_test(PROTECTED, CannotBeDestroyed.new(), ["can_be_destroyed"])
	var p0 := state.players[0]

	var outcome := handler.destruction.destroy(p0, ZONE, Cause.EFFECT)

	assert_dict(outcome.card).is_empty()
	assert_bool(handler.check_timing.has_pending()).is_false()
	assert_dict(p0.get_zone_top_card(ZONE)).is_equal(card)
	handler.teardown()


func test_protection_does_not_stop_crush_or_overload() -> void:
	for cause: DestructionEngine.Cause in [Cause.CRUSH, Cause.OVERLOAD]:
		var card := _card("SAFE", PROTECTED)
		var state := _state_with(card)
		var handler := _handler(state)
		handler.registry.register_for_test(PROTECTED, CannotBeDestroyed.new(), ["can_be_destroyed"])
		var p0 := state.players[0]

		var outcome := handler.destruction.destroy(p0, ZONE, cause)

		assert_dict(outcome.card).override_failure_message("cause %d" % cause).is_equal(card)
		assert_bool(p0.discard_pile.has(card)).is_true()
		handler.teardown()


# --- <Revenge>: effect and Crush, never Overload ---

func test_revenge_fires_for_effect_and_crush() -> void:
	for cause: DestructionEngine.Cause in [Cause.EFFECT, Cause.CRUSH]:
		var card := _card("REV", REVENGE)
		var state := _state_with(card)
		var handler := _handler(state)
		var effect := RecordRevenge.new()
		handler.registry.register_for_test(REVENGE, effect, ["on_revenge"])

		await _resolve(handler, handler.destruction.destroy(state.players[0], ZONE, cause))

		assert_array(effect.seen).override_failure_message("cause %d" % cause) \
			.contains_exactly(["revenge:REV"])
		handler.teardown()


func test_revenge_never_fires_for_overload() -> void:
	var card := _card("REV", REVENGE)
	var state := _state_with(card)
	var handler := _handler(state)
	var effect := RecordRevenge.new()
	handler.registry.register_for_test(REVENGE, effect, ["on_revenge"])

	var outcome := handler.destruction.destroy(state.players[0], ZONE, Cause.OVERLOAD)
	assert_bool(handler.check_timing.has_pending()).is_false()
	await _resolve(handler, outcome)

	assert_array(effect.seen).is_empty()
	handler.teardown()


func test_leave_play_entry_returned_for_every_cause() -> void:
	for cause: DestructionEngine.Cause in [Cause.EFFECT, Cause.CRUSH, Cause.OVERLOAD]:
		var card := _card("LEAVER", LEAVE)
		var state := _state_with(card)
		var handler := _handler(state)
		var effect := RecordLeave.new()
		handler.registry.register_for_test(LEAVE, effect, ["on_leave_play"])

		await _resolve(handler, handler.destruction.destroy(state.players[0], ZONE, cause))

		assert_array(effect.seen).override_failure_message("cause %d" % cause) \
			.contains_exactly(["leave:LEAVER:%d" % ZONE])
		handler.teardown()


# --- Destroyed triggers: every cause (Crush 11.3.3 and Overload 11.5.1 are <Destroy>) ---

func test_ally_destroyed_watcher_fires_for_every_cause() -> void:
	for cause: DestructionEngine.Cause in [Cause.EFFECT, Cause.CRUSH, Cause.OVERLOAD]:
		var watcher := _card("WATCHER", WATCHER)
		var state := States.make_state({"p0": {"zone_cards": {
			ZONE: Cards.battle(1, 5000, "VICTIM"), ZONE + 1: watcher}}})
		var handler := _handler(state)
		var effect := RecordAllyDestroyed.new()
		handler.registry.register_for_test(WATCHER, effect, ["on_ally_zone_card_destroyed"])

		await _resolve(handler, handler.destruction.destroy(state.players[0], ZONE, cause))

		assert_array(effect.seen).override_failure_message("cause %d" % cause) \
			.contains_exactly(["ally_destroyed:VICTIM:%d" % ZONE])
		handler.teardown()


func test_opponent_destroyed_watcher_fires_for_every_cause() -> void:
	for cause: DestructionEngine.Cause in [Cause.EFFECT, Cause.CRUSH, Cause.OVERLOAD]:
		var watcher := _card("OPP-WATCHER", OPP_WATCHER)
		var state := States.make_state({
			"p0": {"zone_cards": {ZONE: Cards.battle(1, 5000, "VICTIM")}},
			"p1": {"zone_cards": {ZONE: watcher}},
		})
		var handler := _handler(state)
		var effect := RecordOpponentDestroyed.new()
		handler.registry.register_for_test(OPP_WATCHER, effect, ["on_opponent_zone_card_destroyed"])

		await _resolve(handler, handler.destruction.destroy(state.players[0], ZONE, cause))

		assert_array(effect.seen).override_failure_message("cause %d" % cause) \
			.contains_exactly(["opp_destroyed:VICTIM:%d" % ZONE])
		handler.teardown()


func test_own_on_destroy_enters_standby_for_crush_and_overload() -> void:
	for cause: DestructionEngine.Cause in [Cause.CRUSH, Cause.OVERLOAD]:
		var card := _card("SELF", SELF_DESTROY)
		var state := _state_with(card)
		var handler := _handler(state)
		var effect := RecordOwnDestroy.new()
		handler.registry.register_for_test(SELF_DESTROY, effect, ["on_destroy"])

		await _resolve(handler, handler.destruction.destroy(state.players[0], ZONE, cause))

		assert_array(effect.seen).override_failure_message("cause %d" % cause) \
			.contains_exactly(["destroy:SELF:%d" % ZONE])
		handler.teardown()


func test_own_on_destroy_fires_for_effect_destroy() -> void:
	# The effect path resolves it on the spot (destroy_zones et al.).
	var card := _card("SELF", SELF_DESTROY)
	var state := _state_with(card)
	var handler := _handler(state)
	var effect := RecordOwnDestroy.new()
	handler.registry.register_for_test(SELF_DESTROY, effect, ["on_destroy"])

	await handler.destroy_zones(state.players[0], [ZONE])
	await handler.check_timing.resolve()

	assert_array(effect.seen).contains_exactly(["destroy:SELF:%d" % ZONE])
	handler.teardown()


func test_replaced_card_triggers_no_destroyed_watchers() -> void:
	for cause: DestructionEngine.Cause in [Cause.EFFECT, Cause.CRUSH, Cause.OVERLOAD]:
		var watcher := _card("WATCHER", WATCHER)
		var state := States.make_state({"p0": {"zone_cards": {
			ZONE: _card("REPL", REPLACE), ZONE + 1: watcher}}})
		var handler := _handler(state)
		handler.registry.register_for_test(REPLACE, ReplaceDestroy.new(), ["on_would_be_destroyed"])
		var effect := RecordAllyDestroyed.new()
		handler.registry.register_for_test(WATCHER, effect, ["on_ally_zone_card_destroyed"])

		await _resolve(handler, handler.destruction.destroy(state.players[0], ZONE, cause))

		assert_array(effect.seen).override_failure_message("cause %d" % cause).is_empty()
		handler.teardown()


# --- Signals ---

func test_crush_emits_battle_card_crushed() -> void:
	var card := Cards.battle(1, 5000, "CRUSHED")
	var state := _state_with(card)
	var handler := _handler(state)
	handler.events = GameEvents.new()
	var crushed: Array = []
	handler.events.battle_card_crushed.connect(func(pid: int, z: int, c: Dictionary) -> void:
		crushed.append([pid, z, c.get("id")]))

	handler.destruction.destroy(state.players[0], ZONE, Cause.CRUSH)

	assert_array(crushed).contains_exactly([[0, ZONE, "CRUSHED"]])
	handler.teardown()


func test_effect_destroy_emits_card_destroyed() -> void:
	var state := _state_with(Cards.battle(1, 5000, "GONE"))
	var handler := _handler(state)
	var destroyed: Array = []
	handler.card_destroyed.connect(func(pid: int, z: int) -> void: destroyed.append([pid, z]))

	handler.destruction.destroy(state.players[0], ZONE, Cause.EFFECT)

	assert_array(destroyed).contains_exactly([[0, ZONE]])
	handler.teardown()


# --- Bot rank cap rides on the prompt request ---

func test_destroy_zone_and_adjacent_puts_rank_cap_on_the_zone_prompt() -> void:
	var state := States.make_state({"p1": {"zone_cards": {ZONE: Cards.battle(3, 5000, "BIG")}}})
	var input := ScriptedPlayerInput.new()
	var handler := _handler(state, input)

	await handler.destroy_zone_and_adjacent(0, state.players[1], [ZONE] as Array[int], "pick", CardEnums.Whose.OPPONENTS, 2)

	var calls := input.calls_of("select_zone")
	assert_int(calls.size()).is_equal(1)
	assert_int(calls[0]["max_rank"]).is_equal(2)
	# Rank 3 is over the cap: nothing destroyed.
	assert_bool(state.players[1].zone_has_cards(ZONE)).is_true()
	handler.teardown()


# --- Every destroy settles (ADR 0013, hunterdurbin/godzilla-sim-issue-tracker#261) ---


## Records each change handed to the change finish ("settle:" … "settled:"
## around its finish), then finishes it as the real one does: what lies
## between the two markers is that settle's work.
class FinishSpy:
	extends ChangeFinish
	var trace: Array[String]

	func _init(into: Array[String]) -> void:
		super()
		trace = into

	func settle_all(changes: Array[Change]) -> Array[Change]:
		for change in changes:
			trace.append("settle:%s" % ChangeFinish.Kind.keys()[change.kind])
		var out := super(changes)
		for change in changes:
			trace.append("settled:%s" % ChangeFinish.Kind.keys()[change.kind])
		return out


## The destroy and strategy reports, in order: set on the FinishSpy only, so
## a report in the trace came through settle.
class ReportSpy:
	extends TriggerDispatcher
	var trace: Array[String]

	func _init(into: Array[String]) -> void:
		trace = into

	func trigger_leave_play(player_id: int, leaving_card: Dictionary, zone_index: int) -> void:
		trace.append("report:leave_play(%d,%s,%d)" % [player_id, leaving_card.get("id"), zone_index])

	func trigger_on_destroy(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> void:
		trace.append("report:on_destroy(%d,%s,%d)" % [player_id, destroyed_card.get("id"), zone_idx])

	func trigger_crush_and_revenge(player_id: int, card_data: Dictionary, crushed: bool) -> void:
		trace.append("report:crush_and_revenge(%d,%s,%s)" % [player_id, card_data.get("id"), crushed])

	func trigger_zone_card_destroyed(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> void:
		trace.append("report:zone_card_destroyed(%d,%s,%d)" % [player_id, destroyed_card.get("id"), zone_idx])

	func trigger_strategy_discarded(player_id: int, strategy_card: Dictionary) -> void:
		trace.append("report:strategy_discarded(%d,%s)" % [player_id, strategy_card.get("id")])

	func trigger_strategy_area_left(player_id: int, strategy_card: Dictionary) -> void:
		trace.append("report:strategy_area_left(%d,%s)" % [player_id, strategy_card.get("id")])


## A session over `state` tracing log lines, card flights (with their
## group), the destroy signals and the reports, with LeaveZone's and
## DestructionEngine's change finish spied on (FinishSpy).
func _traced(state: GameState) -> Dictionary:
	var s := States.make_session(state)
	var handler: EffectHandler = s["effect_handler"]
	var trace: Array[String] = []
	var tokens: Array[Dictionary] = []
	var groups: Array[int] = []
	s["trace"] = trace
	s["tokens"] = tokens
	s["groups"] = groups
	handler.log_message.connect(func(token: Dictionary) -> void:
		tokens.append(token)
		trace.append("log:%s" % token.get("type")))
	handler.events.card_flight.connect(func(flight: Dictionary) -> void:
		groups.append(int(flight[CardFlight.KEY_GROUP]))
		trace.append("flight:%s" % flight[CardFlight.KEY_CAUSE]))
	handler.events.battle_card_crushed.connect(func(pid: int, z: int, c: Dictionary) -> void:
		trace.append("signal:battle_card_crushed(%d,%d,%s)" % [pid, z, c.get("id")]))
	handler.card_destroyed.connect(func(pid: int, z: int) -> void:
		trace.append("signal:card_destroyed(%d,%d)" % [pid, z]))
	var finish_spy := FinishSpy.new(trace)
	finish_spy.wire(handler)
	finish_spy.dispatcher = ReportSpy.new(trace)
	handler.leave_zone.change_finish = finish_spy
	handler.destruction.change_finish = finish_spy
	s["spy"] = finish_spy
	return s


func _teardown_traced(s: Dictionary) -> void:
	(s["spy"] as FinishSpy).unwire()
	(s["action_handler"] as ActionHandler).teardown()
	(s["effect_handler"] as EffectHandler).teardown()


func test_an_effect_destroy_settles_the_leave_then_the_destroy() -> void:
	var s := _traced(_state_with(Cards.battle(1, 5000, "GONE")))
	var handler: EffectHandler = s["effect_handler"]
	var p0: PlayerState = handler.game_state.players[0]
	var saved := handler.check_timing.open_controller(1, {"id": "SRC"})

	handler.destruction.destroy(p0, ZONE, Cause.EFFECT)

	handler.check_timing.close_controller(saved)
	assert_array(s["trace"]).is_equal(["settle:LEAVE", "flight:destroy", "report:leave_play(0,GONE,4)",
			"settled:LEAVE", "settle:DESTROY", "log:effect_destroyed_card", "signal:card_destroyed(0,4)",
			"report:crush_and_revenge(0,GONE,false)", "report:zone_card_destroyed(0,GONE,4)", "settled:DESTROY"])
	_teardown_traced(s)


func test_a_crush_settles_the_leave_then_the_destroy() -> void:
	var s := _traced(_state_with(Cards.battle(1, 5000, "GONE")))
	var handler: EffectHandler = s["effect_handler"]

	handler.destruction.destroy(handler.game_state.players[0], ZONE, Cause.CRUSH)

	assert_array(s["trace"]).is_equal(["settle:LEAVE", "flight:crush", "report:leave_play(0,GONE,4)",
			"settled:LEAVE", "settle:DESTROY", "log:battle_card_crushed", "signal:battle_card_crushed(0,4,GONE)",
			"report:on_destroy(0,GONE,4)", "report:crush_and_revenge(0,GONE,true)",
			"report:zone_card_destroyed(0,GONE,4)", "settled:DESTROY"])
	_teardown_traced(s)


func test_an_overload_settles_the_leave_then_the_destroy() -> void:
	var s := _traced(_state_with(Cards.battle(1, 5000, "GONE")))
	var handler: EffectHandler = s["effect_handler"]

	handler.destruction.destroy(handler.game_state.players[0], ZONE, Cause.OVERLOAD)

	assert_array(s["trace"]).is_equal(["settle:LEAVE", "flight:overload", "report:leave_play(0,GONE,4)",
			"settled:LEAVE", "settle:DESTROY", "log:battle_card_overloaded", "report:on_destroy(0,GONE,4)",
			"report:zone_card_destroyed(0,GONE,4)", "settled:DESTROY"])
	_teardown_traced(s)


func test_a_replaced_destroy_settles_its_leave_under_its_would_be_line() -> void:
	# Two levels (hunterdurbin/godzilla-sim-issue-tracker#123 row 28): the
	# "would be destroyed" entry, and under it the leave (the line for the
	# card under it, the flights, the leave-play report) and the replacement
	# entry; then the effect destroy's signal. Nothing else is reported.
	var state := States.make_state({"p0": {"zone_cards": {ZONE: Cards.battle(1, 5000, "UNDER")}}})
	state.players[0].push_zone_card(ZONE, _card("REPL", REPLACE))
	var s := _traced(state)
	var handler: EffectHandler = s["effect_handler"]
	handler.registry.register_for_test(REPLACE, ReplaceDestroy.new(), ["on_would_be_destroyed"])
	var saved := handler.check_timing.open_controller(1, {"id": "SRC"})

	handler.destruction.destroy(state.players[0], ZONE, Cause.EFFECT)

	handler.check_timing.close_controller(saved)
	var trace: Array[String] = s["trace"]
	assert_array(trace.slice(trace.find("settle:DESTROY"))).is_equal(["settle:DESTROY",
			"log:would_be_destroyed", "settle:LEAVE", "log:effect_discarded_cards", "flight:destroy",
			"flight:destroy", "report:leave_play(0,REPL,4)", "settled:LEAVE", "log:destroy_replacement",
			"signal:card_destroyed(0,4)", "settled:DESTROY"])
	var tokens: Array[Dictionary] = s["tokens"]
	var would: Dictionary = tokens.filter(func(t: Dictionary) -> bool: return t["type"] == "would_be_destroyed")[0]
	for type: String in ["effect_discarded_cards", "destroy_replacement"]:
		var under: Dictionary = tokens.filter(func(t: Dictionary) -> bool: return t["type"] == type)[0]
		assert_int(int(under.get("cause", -1))).override_failure_message("%s under would_be_destroyed" % type) \
				.is_equal(int(would.get("eid", -100)))
	_teardown_traced(s)


func test_the_start_phase_strategy_clear_settles_each_card_in_one_flight_group() -> void:
	var state := States.make_state({"turn_number": 3,
			"p0": {"strategy_zones": [Cards.strategy(1, "S1"), Cards.strategy(1, "S2")]}})
	state.players[0].strategy_zone_turn_placed[0] = 1
	state.players[0].strategy_zone_turn_placed[1] = 1
	var s := _traced(state)

	await (s["action_handler"] as ActionHandler).execute_start_phase_discard(state)

	assert_array(s["trace"]).is_equal([
			"settle:STRATEGY_LEFT", "log:strategy_left", "flight:strategy_clear",
			"report:strategy_discarded(0,S1)", "report:strategy_area_left(0,S1)", "settled:STRATEGY_LEFT",
			"settle:STRATEGY_LEFT", "log:strategy_left", "flight:strategy_clear",
			"report:strategy_discarded(0,S2)", "report:strategy_area_left(0,S2)", "settled:STRATEGY_LEFT"])
	var groups: Array[int] = s["groups"]
	assert_int(groups.size()).is_equal(2)
	if groups.size() == 2:
		assert_int(groups[0]).is_equal(groups[1])
	_teardown_traced(s)


func test_an_effect_destroying_a_strategy_card_settles_it() -> void:
	var s := _traced(States.make_state({"p1": {"strategy_zones": [Cards.strategy(1, "S1")]}}))
	var handler: EffectHandler = s["effect_handler"]
	var saved := handler.check_timing.open_controller(0, {"id": "SRC"})

	await handler.destroy_strategy_zone(handler.game_state.players[1], 0)

	handler.check_timing.close_controller(saved)
	assert_array(s["trace"]).is_equal(["settle:STRATEGY_LEFT", "log:strategy_left", "flight:destroy",
			"report:strategy_discarded(1,S1)", "report:strategy_area_left(1,S1)", "settled:STRATEGY_LEFT"])
	_teardown_traced(s)
