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
