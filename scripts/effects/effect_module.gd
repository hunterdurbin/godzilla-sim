class_name EffectModule
extends RefCounted

## Base for the engine modules behind the EffectHandler facade
## (TriggerDispatcher, DestructionEngine, CardMover, MonsterMover, EnterZone,
## LeaveZone, RageMover, ValueChange, LastingModifier, EffectQueries, TotalBreakdown, ChangeFinish). EffectHandler.setup wires each module once with direct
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
var lasting_modifier: LastingModifier
var queries: EffectQueries
var totals: TotalBreakdown
var change_finish: ChangeFinish
## Answers whether a filtered method's ability triggers / a filtered query
## virtual is consulted (ADR 0006). Built by `wire` with this module's
## context builder and lose-abilities note (_loss_note).
var gate: TriggerGate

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
	lasting_modifier = hub.lasting_modifier
	queries = hub.queries
	totals = hub.totals
	change_finish = hub.change_finish
	gate = TriggerGate.new(game_state, registry, queries, _loss_note(), _build_context)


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
	lasting_modifier = null
	queries = null
	totals = null
	change_finish = null
	gate = null


## Base card ids already reported as having no opponent-scope row, so a sim
## logs each once.
static var _unscoped_reported: Dictionary = {}


func resolve_opponent(ctx: EffectContext) -> void:
	## Resolve `ctx.opponent` before a SINGLE-scope ability resolves
	## (docs/adr/0011; hunterdurbin/godzilla-sim-issue-tracker#211 rows 6, 7,
	## 12) whose opponent pool holds more than one player: to the one the
	## effect controller chooses (choose_opponent) — at resolution, so before
	## any target is chosen. A pool of one needs no choice, whatever the scope
	## (EffectContext.opponent reads it). Head-to-head, every other scope and
	## an opponent the triggering event already named
	## (EffectContext.opponent_named: a watcher of that opponent's Rage, draw,
	## play or destroyed card, the opponent whose effect discarded the card;
	## row 7 asks the controller only when one opponent is needed) keep
	## ctx.opponent as built.
	if ctx == null or ctx.opponent_named or not game_state.is_all_together() \
			or not _resolves_single(ctx.card_data):
		return
	var pool := ctx.opponents
	if pool.size() == 1:
		return
	var candidates: Array[int] = []
	for player in pool:
		candidates.append(player.player_id)
	var chosen := await choose_opponent(ctx.owner.player_id, candidates, "STR_EFF_CHOOSE_OPPONENT",
			PlayerInput.OpponentChoice.PLAYER)
	if chosen >= 0:
		ctx.opponent = game_state.players[chosen]


func choose_opponent(player_id: int, candidates: Array[int], prompt: String, kind: PlayerInput.OpponentChoice) -> int:
	## `player_id` chooses one of `candidates` (player ids) through
	## PlayerInput.choose_opponent, with the resolving ability highlighted;
	## `kind` says whether the answer names a player or a target's board.
	## An answer outside `candidates` counts as the first; -1 with none.
	if candidates.is_empty():
		return -1
	if candidates.size() == 1:
		return candidates[0]
	_highlight_active_effect()
	@warning_ignore("redundant_await")
	var chosen: int = await input.choose_opponent(player_id, candidates, prompt, kind)
	_unhighlight_active_effect()
	return chosen if chosen in candidates else candidates[0]


func _resolves_single(card_data: Dictionary) -> bool:
	## Whether the card's opponent scope is SINGLE
	## (AllTogetherOpponentScope). A card with no ledger row counts as SINGLE
	## and is reported once as `[AllTogether] unscoped <id>`.
	var id := CardUtils.base_id(card_data)
	if not AllTogetherOpponentScope.CARDS.has(id):
		if not _unscoped_reported.has(id):
			_unscoped_reported[id] = true
			print("[AllTogether] unscoped %s" % id)
		return true
	return AllTogetherOpponentScope.scope_of(id) == AllTogetherOpponentScope.Scope.SINGLE


func get_effect(card_data: Dictionary) -> CardEffect:
	## The card's effect, or null when it has none — or has lost its
	## abilities (GLOSSARY: Lose abilities): its effect text counts as not
	## existing, so no module reads a modifier, restriction or keyword from
	## it (EffectQueries.has_abilities).
	if not _has_abilities(card_data):
		return null
	return registry.get_effect(card_data)


func has_trigger(card_data: Dictionary, method_name: String) -> bool:
	## Whether the card's effect overrides `method_name` and the card has its
	## abilities (get_effect) — for the virtuals no <METHOD>_ABILITIES key
	## gates. A filtered method (TriggerEvent.SUPPORTED_KEYS: every automatic
	## ability, the eight query / protection virtuals) asks `gate` instead.
	return registry.has_trigger(card_data, method_name) and _has_abilities(card_data)


func _has_abilities(card_data: Dictionary) -> bool:
	return queries == null or queries.has_abilities(card_data)


func _live_event(method_name: String) -> TriggerEvent:
	## A TriggerEvent for `method_name` in the live turn and phase: with
	## EffectQueries._view_event, the only code that reads them for the gate.
	return TriggerEvent.new(method_name).in_turn(game_state.current_player_id, game_state.current_phase)


func _loss_note() -> Callable:
	## The gate's lose-abilities note: GameEvents.passive_applied
	## lose_abilities, the engine acting on the loss (ADR 0002).
	if check_timing == null:
		return Callable()
	return check_timing.note_passive_applied.bind(GameEvents.PASSIVE_LOSE_ABILITIES)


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


func _controller_source_id() -> String:
	## The card a line names as its effect's source: the effect controller's
	## (CheckTiming.effect_controller_card, the card code doing it;
	## docs/adr/0008), like the destroy and discard lines — an opponent's hook
	## outside run_effect is named too, and nested card code names its own
	## card, not the resolving ability's
	## (hunterdurbin/godzilla-sim-issue-tracker#144). "" with no card code
	## running.
	return str(check_timing.effect_controller_card.get("id", ""))
