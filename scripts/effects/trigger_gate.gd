class_name TriggerGate
extends RefCounted

## The one answer to "does this printed ability trigger now?" for every
## filtered CardEffect method (ADR 0006; hunterdurbin/godzilla-sim-issue-tracker#112).
## A caller describes what happened in a TriggerEvent; the gate reads the
## card's declarations for the event's method (EffectRegistry.get_abilities,
## one dict per printed ability) and evaluates each declared key generically
## from TriggerEvent.SUPPORTED_KEYS. Per ability, in this order:
##  1. the static keys, against the event;
##  2. the condition keywords (<Dominate> 12.10, <Awakening N> 12.4), against
##     the master's monster zone and, for <Dominate>, the opponent pool's
##     (TriggerFilters.dominate_holds) — at trigger time only (10.6.7; ADR 0004);
##  3. once per turn, against the master's activation record;
##  4. lose abilities (ADR 0002): when an ability survived but the card has
##     lost its abilities, note it once (automatic methods only) and match
##     nothing — an ability its keys would have dropped changed nothing;
##  5. the card's CardEffect.ability_applies hook.
## Fully synchronous, and it reads no turn or phase itself: the event carries
## them (scripts/tools/check_trigger_gate_reads.py). Walking the board stays
## with the callers.

var _game_state: GameState
var _registry: EffectRegistry
## null = every card has its abilities (tests).
var _queries: EffectQueries
## (owner_id: int, remover_card: Dictionary) — the lose-abilities note;
## an invalid Callable notes nothing (planning queries).
var _note_loss: Callable
## (owner_id: int, card: Dictionary) -> EffectContext.
var _make_ctx: Callable


func _init(game_state: GameState, registry: EffectRegistry, queries: EffectQueries,
		note_loss: Callable, make_ctx: Callable) -> void:
	_game_state = game_state
	_registry = registry
	_queries = queries
	_note_loss = note_loss
	_make_ctx = make_ctx


func matches(card: Dictionary, event: TriggerEvent) -> Array[TriggerMatch]:
	## The printed abilities of `card` on the event's automatic method that
	## trigger now, in declaration order, each with its own context.
	var found: Array[TriggerMatch] = []
	if not TriggerEvent.is_automatic(event.method):
		push_error("TriggerGate.matches: %s is not a filtered automatic method" % event.method)
		return found
	var passing := _passing_abilities(card, event)
	if passing.is_empty() or _lost_abilities(card, true):
		return found
	var effect := _registry.get_effect(card)
	if effect == null:
		return found
	for i: int in passing:
		var ctx := _context(card, event, i)
		if not effect.ability_applies(ctx, event, i):
			continue
		var found_match := TriggerMatch.new()
		found_match.ability = i
		found_match.method = event.method
		found_match.ctx = ctx
		var ability := _ability(card, event.method, i)
		for key: String in TriggerEvent.CONDITION_KEYWORDS:
			if ability.has(key):
				found_match.keywords[key] = ability[key]
		if bool(ability.get("once_per_turn", false)):
			found_match.once_per_turn_key = ability_key(card, event.method, i)
		else:
			found_match.per_step = event.method == "on_rage_changed" \
					and str(ability.get("direction", "")) == "increase"
		found.append(found_match)
	return found


func filters_pass(card: Dictionary, event: TriggerEvent) -> bool:
	## Whether one of the card's printed abilities on the event's automatic
	## method passes its declared filters for `event`: steps 1–3 (the static
	## keys, the condition keywords, once per turn), not 4–5. For planning a
	## trigger still to come (the bot's rank-up pick,
	## hunterdurbin/godzilla-sim-issue-tracker#109): the card is not in play
	## yet, and its ability_applies hook judges the moment the event happens
	## (EBP01-012 and EBP05-001: "if this card invaded this turn"). Never
	## notes a lost ability.
	if not TriggerEvent.is_automatic(event.method):
		push_error("TriggerGate.filters_pass: %s is not a filtered automatic method" % event.method)
		return false
	return not _passing_abilities(card, event).is_empty()


func applies(card: Dictionary, event: TriggerEvent) -> bool:
	## Whether the card's override of the event's query / protection virtual
	## is consulted now. Never notes a lost ability.
	if not TriggerEvent.is_query(event.method):
		push_error("TriggerGate.applies: %s is not a filtered query virtual" % event.method)
		return false
	var passing := _passing_abilities(card, event)
	if passing.is_empty() or _lost_abilities(card, false):
		return false
	var effect := _registry.get_effect(card)
	return effect != null and effect.ability_applies(_context(card, event, 0), event, 0)


static func ability_key(card: Dictionary, method: String, ability: int) -> String:
	## Names one printed ability of one card copy: "id:method" for the first
	## (the format saves and replays already hold), "id:method:N" after it
	## (row 18). The once-per-turn key, and the copy key of a per-point Rage
	## split.
	var key := "%s:%s" % [card.get("id", ""), method]
	return key if ability == 0 else "%s:%d" % [key, ability]


static func validate(declarations: Dictionary, overrides: Array) -> PackedStringArray:
	## What is wrong with one script's declarations, {method: its
	## `<METHOD>_ABILITIES` value} (EffectRegistry.declared_abilities), given
	## the methods the script overrides
	## (hunterdurbin/godzilla-sim-issue-tracker#112 rows 9–11). Empty = valid.
	## Errors: a method the table doesn't name; a method the script doesn't
	## override; a value that isn't a non-empty list of dicts; an unknown key
	## for the method; a key only automatic abilities declare (a condition
	## keyword, once_per_turn) on a query virtual; more than one entry on a
	## query virtual; a value of the wrong type for its key
	## ("takes a value of type X, got Y"; TriggerEvent.KEY_TYPES: a bool, or
	## an int for "awakening", "zone", "reached_zone", "phase" and a trait;
	## the per-turn "awakening" dict is gone, row 11); a value outside
	## a key's closed set (TriggerEvent.KEY_VALUES).
	## The registry runs it when it caches a script, and
	## scripts/tools/check_ability_declarations.py over every effect script.
	var errors := PackedStringArray()
	for method: String in declarations:
		if not TriggerEvent.SUPPORTED_KEYS.has(method):
			errors.append("%s: not a filtered method" % method)
		elif not overrides.has(method):
			errors.append("%s: declared, but the script does not override it" % method)
		else:
			errors.append_array(_validate_method(method, declarations[method]))
	return errors


static func _validate_method(method: String, abilities: Variant) -> PackedStringArray:
	var errors := PackedStringArray()
	if not abilities is Array:
		errors.append("%s: the declaration must be a list, one dict per printed ability" % method)
		return errors
	var list: Array = abilities
	if list.is_empty():
		errors.append("%s: the list declares no ability (drop the const for one unfiltered ability)" % method)
	if TriggerEvent.is_query(method) and list.size() > 1:
		errors.append("%s: a query virtual has one ability, not %d" % [method, list.size()])
	var keys := TriggerEvent.supported_keys(method)
	for i in list.size():
		if not list[i] is Dictionary:
			errors.append("%s ability %d: not a dict of filter keys" % [method, i])
			continue
		var ability: Dictionary = list[i]
		for key: String in ability:
			var where := "%s ability %d" % [method, i]
			if TriggerEvent.AUTOMATIC_KEYS.has(key) and not keys.has(key):
				errors.append("%s: \"%s\" is for automatic abilities only" % [where, key])
			elif not keys.has(key):
				errors.append("%s: unknown key \"%s\"" % [where, key])
			elif TriggerEvent.KEY_TYPES.has(key) and typeof(ability[key]) != TriggerEvent.KEY_TYPES[key]:
				errors.append("%s: \"%s\" takes a value of type %s, got %s" % [where, key,
						type_string(TriggerEvent.KEY_TYPES[key]), ability[key]])
			elif TriggerEvent.KEY_VALUES.has(key) and not (TriggerEvent.KEY_VALUES[key] as Array).has(ability[key]):
				errors.append("%s: \"%s\" is one of %s, not %s"
						% [where, key, TriggerEvent.KEY_VALUES[key], ability[key]])
	return errors


# --- Evaluation ---


func _passing_abilities(card: Dictionary, event: TriggerEvent) -> Array[int]:
	## Steps 1–3: the indexes of the abilities whose static keys, condition
	## keywords and once-per-turn record let them trigger. An automatic
	## ability exists only where the trigger map lists the override; a query
	## virtual is asked of any effect (a non-override returns the default).
	var passing: Array[int] = []
	if card.is_empty() or (TriggerEvent.is_automatic(event.method)
			and not _registry.has_trigger(card, event.method)):
		return passing
	if not event.has("master_id"):
		push_error("TriggerGate: a %s event names no master" % event.method)
		return passing
	if event.master_id < 0 or event.master_id >= _game_state.players.size():
		push_error("TriggerGate: a %s event names master %d, not a player" % [event.method, event.master_id])
		return passing
	var abilities := _registry.get_abilities(card, event.method)
	for i in abilities.size():
		var ability: Dictionary = abilities[i]
		if _keys_pass(card, event, ability) and _keywords_pass(event, ability) \
				and _once_per_turn_passes(card, event, ability, i):
			passing.append(i)
	return passing


func _keys_pass(card: Dictionary, event: TriggerEvent, ability: Dictionary) -> bool:
	## Step 1. A key the method can't declare, or whose event field the
	## caller left unset, fails the ability (and is an error).
	var supported := TriggerEvent.supported_keys(event.method)
	for key: String in ability:
		if not supported.has(key):
			push_error("TriggerGate: %s declares unknown key \"%s\" on %s"
					% [card.get("effect_script", ""), key, event.method])
			return false
		if not event.has(supported[key]):
			push_error("TriggerGate: %s declares \"%s\" on %s, but the event has no %s"
					% [card.get("effect_script", ""), key, event.method, supported[key]])
			return false
		if not _key_passes(key, ability[key], card, event):
			return false
	return true


func _key_passes(key: String, value: Variant, card: Dictionary, event: TriggerEvent) -> bool:
	## One static key. Keys evaluated in later steps pass here.
	match key:
		"phase":
			return int(value) == event.phase
		"own_turn":
			return bool(value) == (event.turn_player_id == event.master_id)
		"direction":
			return TriggerFilters.direction_matches(str(value), event.old_value, event.new_value)
		"played_from_hand":
			return bool(value) == (not event.played_from_effect)
		"caused_by_opponent":
			return TriggerFilters.cause_matches(bool(value), event.cause_player_id, event.master_id)
		"played_by_opponent", "returned_by_opponent", "invaded_by_opponent":
			return bool(value) == (event.actor_id != event.master_id)
		"played_from_deck":
			return bool(value) == event.played_from_deck
		"subject_trait":
			return CardUtils.has_trait(event.subject_card, int(value))
		"card_type", "source_card_type":
			return TriggerFilters.card_is_type(event.subject_card, str(value))
		"zone":
			return _zone_number(card, event.master_id) == int(value)
		"reached_zone":
			return event.zone_idx + 1 == int(value)
		"column":
			return TriggerFilters.in_monster_column(_game_state.players[event.master_id].monster_zone,
					event.zone_idx, event.method == "on_opponent_zone_card_destroyed")
		"target_is_owner":
			return bool(value) == (event.target_player_id == event.master_id)
	return true


func _keywords_pass(event: TriggerEvent, ability: Dictionary) -> bool:
	## Step 2: the condition keywords, against the master's board.
	var own_zone: int = _game_state.players[event.master_id].monster_zone
	# A trigger event happens in the live turn: live.
	if bool(ability.get("dominate", false)) and not TriggerFilters.dominate_holds(
			_game_state, event.master_id, event.turn_player_id, event.phase, true):
		return false
	if ability.has("awakening") and not PlayerState.awakening_holds(own_zone, int(ability["awakening"])):
		return false
	return true


func _once_per_turn_passes(card: Dictionary, event: TriggerEvent, ability: Dictionary, index: int) -> bool:
	## Step 3: an ability that "can only activate once per turn" and already
	## activated this turn does not trigger.
	if not bool(ability.get("once_per_turn", false)):
		return true
	return not _game_state.players[event.master_id].ability_activated_in_turn(
			ability_key(card, event.method, index), _game_state.turn_number)


func _lost_abilities(card: Dictionary, note: bool) -> bool:
	## Step 4: whether the card has lost its abilities; when `note`, the
	## remover is noted (GameEvents.passive_applied lose_abilities).
	if _queries == null:
		return false
	if _queries.is_isolated_card(card):
		return true  # The counter phase's isolation (AT-5.4.2): a rule, nothing to note.
	var remover := _queries.ability_remover(card)
	if remover.is_empty():
		return false
	if note and _note_loss.is_valid():
		_note_loss.call(int(remover["owner"]), remover["card"])
	return true


func _context(card: Dictionary, event: TriggerEvent, ability: int) -> EffectContext:
	## The match's context; an opponent watcher's event names the opponent it
	## is about (TriggerEvent.against), who is its ctx.opponent. An ability
	## that triggers "by your opponent's effect" ("caused_by_opponent") names
	## the controller of that effect: its text's next "your opponent" is the
	## same player ("by your opponent's effect, and their monster card is in
	## zones 4-8", EBP01-059).
	var ctx: EffectContext = _make_ctx.call(event.master_id, card)
	ctx.ability = ability
	if event.against_id >= 0:
		ctx.name_opponent(_game_state.players[event.against_id])
	elif bool(_ability(card, event.method, ability).get("caused_by_opponent", false)):
		ctx.name_opponent(_game_state.players[event.cause_player_id])
	return ctx


func _ability(card: Dictionary, method: String, index: int) -> Dictionary:
	var abilities := _registry.get_abilities(card, method)
	return abilities[index] if index < abilities.size() else {}


func _zone_number(card: Dictionary, player_id: int) -> int:
	## The number (1–8) of the master's zone whose top card is `card`; 0 = none.
	var card_id: String = card.get("id", "")
	var player := _game_state.players[player_id]
	for i in range(8):
		if player.get_zone_top_card(i).get("id", "") == card_id:
			return i + 1
	return 0
