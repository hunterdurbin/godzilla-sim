class_name EffectModule
extends RefCounted

## Base for the engine modules behind the EffectHandler facade
## (TriggerDispatcher, DestructionEngine, CardMover, MonsterMover, EnterZone,
## LeaveZone, RageMover, ValueChange, EffectQueries). EffectHandler.setup wires each module once with direct
## references to the others (`wire`), so cross-module calls go straight to
## the owning module (`dispatcher.trigger_enter`, `queries.…`) —
## never through a facade delegate. The facade `h` is used only for what the
## facade itself owns: its signals (log_message, card_evolved, …) and the
## player-prompt primitives with their UI state (select_zone_target,
## select_choice, reveal_cards, choice_source_refs, …).

var h: EffectHandler
## Copied from the facade once by `wire`: EffectHandler.setup is the only
## place that assigns game_state / input / the modules (a later reassignment
## on the facade would not reach the modules).
var game_state: GameState
var input: PlayerInput
var registry: EffectRegistry
var check_timing: CheckTiming
var dispatcher: TriggerDispatcher
var destruction: DestructionEngine
var mover: CardMover
var monster_mover: MonsterMover
var enter_zone: EnterZone
var leave_zone: LeaveZone
var rage_mover: RageMover
var value_change: ValueChange
var queries: EffectQueries

## Wired after EffectHandler.setup (MatchFactory / TurnManager), so read
## through the facade on use.
var action_handler: Variant:
	get: return h.action_handler
var events: GameEvents:
	get: return h.events


func wire(hub: EffectHandler) -> void:
	h = hub
	game_state = hub.game_state
	input = hub.input
	registry = hub.registry
	check_timing = hub.check_timing
	dispatcher = hub.dispatcher
	destruction = hub.destruction
	mover = hub.mover
	monster_mover = hub.monster_mover
	enter_zone = hub.enter_zone
	leave_zone = hub.leave_zone
	rage_mover = hub.rage_mover
	value_change = hub.value_change
	queries = hub.queries


func unwire() -> void:
	## Break the module <-> module / facade reference cycles (teardown).
	h = null
	game_state = null
	input = null
	registry = null
	check_timing = null
	dispatcher = null
	destruction = null
	mover = null
	monster_mover = null
	enter_zone = null
	leave_zone = null
	rage_mover = null
	value_change = null
	queries = null


func get_effect(card_data: Dictionary) -> CardEffect:
	## The card's effect, or null when it has none — or has lost its
	## abilities (GLOSSARY: Lose abilities): its effect text counts as not
	## existing, so no module reads a modifier, restriction or keyword from
	## it (EffectQueries.has_abilities).
	if not _has_abilities(card_data):
		return null
	return registry.get_effect(card_data)


func has_trigger(card_data: Dictionary, method_name: String, master_id: int = -1) -> bool:
	## Whether the card's effect overrides `method_name`, the card has its
	## abilities (get_effect), and the condition keywords its TRIGGER_FILTERS
	## declare for the method hold (<Dominate> 12.10, <Awakening N> 12.4;
	## ADR 0004). The one dispatch point every collector and query asks
	## before reading a card's ability; an automatic ability asks it when it
	## triggers, so a condition keyword is checked then and not at resolution
	## (10.6.7). `master_id` names the card's master when no area holds it
	## yet (an Evolve card announced before it lands); -1 = find it.
	return registry.has_trigger(card_data, method_name) and _has_abilities(card_data) \
			and _condition_keywords_pass(card_data, method_name, master_id)


func _has_abilities(card_data: Dictionary) -> bool:
	return queries == null or queries.has_abilities(card_data)


func _condition_keywords_pass(card_data: Dictionary, method_name: String, master_id: int = -1) -> bool:
	## The condition-keyword keys of the card's TRIGGER_FILTERS for
	## `method_name` (TriggerFilters.passes_condition_keywords), against its
	## master's board. A card in no player's area has no "your invading
	## monster" to compare, so a declared keyword fails.
	## The turn is the live one, not a counter view's: the keywords sit on
	## automatic abilities only, which trigger in the live turn, and the one
	## module that applies a view (EffectQueries.in_counter_view) asks
	## has_trigger of continuous-ability virtuals only. Only the per-turn
	## "awakening" (EBP03-002) reads the turn
	## (check_card_condition_keyword_gate.py keeps the keywords on automatic
	## abilities; hunterdurbin/godzilla-sim-issue-tracker#96).
	var filter := registry.get_trigger_filter(card_data, method_name)
	if not TriggerFilters.has_condition_keyword(filter):
		return true
	if master_id < 0:
		master_id = _master_of(card_data)
	if master_id < 0:
		return false
	return TriggerFilters.passes_condition_keywords(filter,
			game_state.players[master_id].monster_zone, game_state.players[1 - master_id].monster_zone,
			game_state.current_player_id == master_id)


func _master_of(card_data: Dictionary) -> int:
	## The player whose area holds the card (per-copy instance id): its
	## active cards first, then every other PlayerState area — the cards
	## under the monster and in zone stacks, the Burst monsters, the hand,
	## discard pile, decks, and the cards under a strategy card. -1 when no
	## area holds it (a token that left play).
	var card_id: String = card_data.get("id", "")
	for pid in range(2):
		for card: Dictionary in _active_cards(pid):
			if card.get("id", "") == card_id:
				return pid
	for pid in range(2):
		var player := game_state.players[pid]
		var areas: Array = [player.monster_stack, [player.burst_monster, player.pre_burst_monster],
				player.hand, player.discard_pile, player.main_deck, player.monster_deck]
		for i in range(8):
			areas.append(player.get_zone_stack(i))
		areas.append_array(player.strategy_zone_stacks)
		for stacks: Array in player.stacks_under_strategy.values():
			areas.append_array(stacks)
		for area: Array in areas:
			for card: Dictionary in area:
				if card.get("id", "") == card_id:
					return pid
	return -1


func get_trigger_filter(card_data: Dictionary, method_name: String) -> Dictionary:
	return registry.get_trigger_filter(card_data, method_name)


func _active_cards(player_id: int) -> Array[Dictionary]:
	## The player's active cards (3.2.3.1, top cards only): the invading
	## monster, each zone's top card and each strategy card, in that order
	## (empty slots skipped).
	var player := game_state.players[player_id]
	var cards: Array[Dictionary] = []
	if not player.current_monster.is_empty():
		cards.append(player.current_monster)
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty():
			cards.append(zone_card)
	for sz_card in player.strategy_zones:
		if not sz_card.is_empty():
			cards.append(sz_card)
	return cards


func _build_context(owner_id: int, card_data: Dictionary) -> EffectContext:
	return EffectContext.create(game_state, owner_id, card_data, h)


func _highlight_active_effect() -> void:
	h._highlight_active_effect()


func _unhighlight_active_effect() -> void:
	h._unhighlight_active_effect()


func _get_card_location_label(player_id: int, card_data: Dictionary) -> String:
	return CheckTiming.card_location_label(game_state, player_id, card_data)
