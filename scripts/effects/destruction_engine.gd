class_name DestructionEngine
extends EffectModule

## Card destruction: the single destroy operation (destroy), the
## protection/replacement checks (can_be_destroyed,
## protects_card_from_destruction, on_would_be_destroyed), the effect-driven
## zone and strategy destruction flows, and the destroy logging.


## Why a battle card is being destroyed. The cause is destroy()'s only
## behaviour switch:
##   EFFECT   — a card effect's <Destroy>.
##   CRUSH    — the crush rule action (11.3; <Destroy> per 11.3.3).
##   OVERLOAD — a card placed onto an occupied zone (11.5; <Destroy> per
##              11.5.1). Happens at placement (docs/adr/0001).
enum Cause { EFFECT, CRUSH, OVERLOAD }


## What one destroy() did to one zone.
class Outcome:
	extends RefCounted
	## The top card that left the zone; {} when nothing happened (empty zone,
	## or an effect destroy stopped by protection).
	var card: Dictionary = {}
	## A replacement effect moved the card to the deck bottom instead: it left
	## the zone but was not destroyed.
	var replaced: bool = false




func destroy(target: PlayerState, zone_idx: int, cause: Cause) -> Outcome:
	## Destroy the battle card on top of target's zone `zone_idx` — the one
	## destroy operation behind effect <Destroy>, crush (11.3) and overload
	## (11.5). The cause decides:
	##   - protection (can_be_destroyed / protects_card_from_destruction):
	##     EFFECT only — every protecting card is worded "by your opponent's
	##     effects". A protected card is left in place ({} outcome).
	##   - replacement (on_would_be_destroyed): every cause. The top card goes
	##     to the deck bottom instead and is not destroyed; cards stacked under
	##     it go to the discard (not "destroyed", 5.12.1.1).
	##   - <Revenge>: EFFECT and CRUSH, never OVERLOAD (12.7.2).
	##   - on_destroy: an entry for CRUSH and OVERLOAD; EFFECT resolves it on
	##     the spot (_destroy_by_effect).
	## The zone-card-destroyed watchers (ally / opponent) fire for every
	## cause: Crush and Overload are <Destroy> (11.3.3, 11.5.1).
	## Otherwise the stack goes to the discard and the top card counts as
	## destroyed this turn. Either way the card leaves through LeaveZone, which
	## submits its leave-play for every cause.
	## Signals: GameEvents.battle_card_crushed for a CRUSH that is not
	## replaced; GameEvents.passive_applied for the protecting card
	## (destroy_protection) or the replaced one (destroy_replacement). EFFECT also logs the destroy and emits
	## EffectHandler.card_destroyed, replaced or not.
	## Synchronous and never prompts: nothing resolves here — the abilities
	## it triggers enter standby (CheckTiming) for the next check timing.
	var out := Outcome.new()
	var top_card := target.get_zone_top_card(zone_idx)
	if top_card.is_empty():
		return out
	if cause == Cause.EFFECT and not _can_destroy_card(target, top_card):
		return out
	out.card = top_card
	# The card leaves the zone either way (LeaveZone submits its leave-play,
	# an area-changing trigger whatever the cause, replaced or not, 10.6.4):
	# to the deck bottom when a replacement effect applies (hunterdurbin/godzilla-sim-issue-tracker#35 row 13), to
	# the discard pile otherwise.
	out.replaced = _applies_destroy_replacement(target, top_card)
	if out.replaced:
		check_timing.note_passive_applied(target.player_id, top_card, GameEvents.PASSIVE_DESTROY_REPLACEMENT)
	leave_zone.leave(target.player_id, zone_idx,
			LeaveZone.Destination.DECK_BOTTOM if out.replaced else LeaveZone.Destination.DISCARD)
	if not out.replaced:
		target.cards_destroyed_this_turn.append(top_card)
		if cause == Cause.CRUSH and events:
			events.battle_card_crushed.emit(target.player_id, zone_idx, top_card)
	# Crush has its own notification (battle_card_crushed, above); an overload
	# is logged as the play that caused it.
	if cause == Cause.EFFECT:
		_log_destroy(target.player_id, zone_idx, top_card)
		h.card_destroyed.emit(target.player_id, zone_idx)
	if out.replaced:
		return out
	# Automatic abilities enter standby (10.6.2) and resolve at the next check
	# timing (10.4.3).
	# Crush (11.3.3) and Overload (11.5.1, 5.12.1.1) are <Destroy> too: the
	# card's own on_destroy and every "whenever … is <Destroy>" watcher fire
	# for all three causes. EFFECT resolves on_destroy on the spot instead
	# (_destroy_by_effect).
	if cause != Cause.EFFECT:
		dispatcher.trigger_on_destroy(target.player_id, top_card, zone_idx)
	if cause != Cause.OVERLOAD:
		dispatcher.trigger_crush_and_revenge(target.player_id, top_card, cause == Cause.CRUSH)
	dispatcher.trigger_zone_card_destroyed(target.player_id, top_card, zone_idx)
	return out




func _applies_destroy_replacement(target: PlayerState, top_card: Dictionary) -> bool:
	## Run the top card's <Destroy> replacement effect (on_would_be_destroyed,
	## 10.2.1.3). Returns true when it replaced the destruction: the caller
	## then sends the card to the deck bottom instead (LeaveZone). The hook
	## may change the zone itself first (e.g. return the cards under it to
	## the hand); it never moves the top card.
	var effect := get_effect(top_card)
	if not effect or not _passes_would_be_destroyed_filter(top_card, target.player_id):
		return false
	return effect.on_would_be_destroyed(_build_context(target.player_id, top_card))




func destroy_zone_target(player_id: int, target: PlayerState, filter: Callable, prompt: String) -> Dictionary:
	## Let a player choose one of the target player's battle cards matching filter to destroy.
	## filter receives (card_data: Dictionary) -> bool for each zone's top card.
	## Respects can_be_destroyed and on_would_be_destroyed replacement effects.
	## Returns the destroyed card data, or empty dict if nothing was destroyed.
	var valid_zones: Array[int] = []
	for i in range(8):
		var zone_card := target.get_zone_top_card(i)
		if not zone_card.is_empty() and filter.call(zone_card):
			# Check destroy prevention
			if not _can_destroy_card(target, zone_card):
				continue
			valid_zones.append(i)

	if valid_zones.is_empty():
		return {}

	var chosen: int = await h.select_zone_target(player_id, target.player_id, valid_zones, prompt)
	if chosen < 0:
		return {}

	return await _destroy_one_by_effect(target, chosen)




func destroy_zone_targets(player_id: int, target: PlayerState, filter: Callable, count: int, prompt: String, up_to: bool = false) -> Array[Dictionary]:
	## Let a player choose multiple battle cards matching filter to destroy in
	## one batch (revenge deferred per 10.4.3 via destroy_zones).
	## Exact mode (up_to = false): the player must pick count zones, clamped to
	## the number of valid targets. Up-to mode: 0..count, [] declines.
	## Returns the destroyed cards ([] when nothing was destroyed).
	var valid_zones: Array[int] = []
	for i in range(8):
		var zone_card := target.get_zone_top_card(i)
		if not zone_card.is_empty() and filter.call(zone_card):
			if not _can_destroy_card(target, zone_card):
				continue
			valid_zones.append(i)

	if valid_zones.is_empty() or count <= 0:
		return []

	var ask_count: int = count if up_to else mini(count, valid_zones.size())
	if ask_count == 1 or valid_zones.size() == 1:
		# Nothing to multi-select — the single-zone click prompt is better UX
		# than click + confirm (up-to declines via its allow_skip button).
		var zone: int = await h.select_zone_target(player_id, target.player_id, valid_zones, prompt, up_to)
		if zone < 0:
			return []
		return await destroy_zones(target, [zone])

	var chosen: Array[int] = await h.select_zones_target(player_id, target.player_id, valid_zones, ask_count, prompt, up_to)

	# Defensive re-validation (the UI/RPC layer validates too): membership,
	# dedupe, cap at the requested count.
	var cleaned: Array[int] = []
	for zi in chosen:
		if zi in valid_zones and zi not in cleaned:
			cleaned.append(zi)
	if cleaned.size() > ask_count:
		cleaned = cleaned.slice(0, ask_count)
	if cleaned.is_empty():
		return []
	return await destroy_zones(target, cleaned)




func destroy_zones_within_rank_budget(player_id: int, target: PlayerState, budget: int, prompt_fmt: String = "", filter: Callable = Callable()) -> Array[Dictionary]:
	## "<Destroy> any number of battle cards whose total ranks add up to
	## `budget` or less" (EBP04-024, ESD05-002). One multi-select prompt: the
	## player toggles cards on/off (each costs its effective field rank) and
	## confirms; the UI/bot/MP host keep the selected total within `budget`
	## (ZoneSelectConstraints). Confirming nothing declines. The confirmed
	## cards are destroyed together in one destroy_zones batch — a single
	## <Destroy> action (revenge etc. deferred per 10.4.3). `prompt_fmt` takes
	## the budget as its single %d (defaults to the shared rank-budget prompt);
	## `filter` (card_data) -> bool narrows the eligible cards further.
	## Returns the destroyed cards ([] when none).
	if prompt_fmt.is_empty():
		prompt_fmt = tr("STR_EFF_DESTROY_RANK_BUDGET_FMT")
	var eligible: Array[int] = []
	var weights: Dictionary = {}
	for i in range(8):
		var zone_card := target.get_zone_top_card(i)
		if zone_card.is_empty():
			continue
		if filter.is_valid() and not filter.call(zone_card):
			continue
		var rank: int = queries.get_effective_field_rank(zone_card, target.player_id)
		if rank > budget:
			continue
		if not _can_destroy_card(target, zone_card):
			continue
		eligible.append(i)
		weights[i] = rank
	if eligible.is_empty():
		return []

	var constraints := ZoneSelectConstraints.rank_budget(weights, budget)
	var chosen: Array[int] = await h.select_zones_target(
		player_id, target.player_id, eligible, eligible.size(), prompt_fmt % budget, true, constraints)

	# Defensive re-validation (the UI/RPC layer validates too): membership,
	# dedupe, and the budget — an over-budget answer destroys nothing.
	var picked: Array[int] = []
	for zi in chosen:
		if zi in eligible and zi not in picked:
			picked.append(zi)
	if picked.is_empty() or not ZoneSelectConstraints.is_valid(constraints, picked):
		return []
	return await destroy_zones(target, picked)




func destroy_chosen_zone(player_id: int, target: PlayerState, valid_zones: Array[int], prompt: String) -> Dictionary:
	## Let a player choose one zone from a pre-computed list to destroy.
	## Like destroy_zone_target but with pre-computed valid zones instead of a filter.
	## Respects can_be_destroyed and on_would_be_destroyed replacement effects.
	## Returns the destroyed card data, or empty dict if nothing was destroyed.
	var destroyable: Array[int] = []
	for zi in valid_zones:
		if zi < 0 or zi >= 8 or not target.zone_has_cards(zi):
			continue
		var top_card := target.get_zone_top_card(zi)
		if _can_destroy_card(target, top_card):
			destroyable.append(zi)

	if destroyable.is_empty():
		return {}

	var chosen: int = await h.select_zone_target(player_id, target.player_id, destroyable, prompt)
	if chosen < 0:
		return {}

	return await _destroy_one_by_effect(target, chosen)




func destroy_zones(target: PlayerState, zone_indices: Array[int]) -> Array[Dictionary]:
	## Destroy all occupied zones in the given list on the target player's board.
	## Respects can_be_destroyed and on_would_be_destroyed replacement effects
	## (those resolve immediately, mid-destruction).
	## Returns an array of the destroyed top cards (replaced cards included).
	## "When destroyed" automatic abilities (revenge, ally / opponent
	## zone-card-destroyed) enter standby as each card is destroyed and
	## resolve together at the next check timing (10.4.3).
	var batch := await _destroy_zones_batch(target, zone_indices)
	return batch["results"]




func destroy_zones_reporting_destroyed(target: PlayerState, zone_indices: Array[int]) -> Array[Dictionary]:
	## destroy_zones, but returns only the cards that were TRULY destroyed: a
	## card a replacement effect moved elsewhere is not included (tokens are).
	## For effects that count destructions ("If you <Destroy> 3", ESD05-005).
	## Triggers enter standby exactly as in destroy_zones.
	var batch := await _destroy_zones_batch(target, zone_indices)
	return batch["destroyed"]




func _destroy_zones_batch(target: PlayerState, zone_indices: Array[int]) -> Dictionary:
	## Destroy the zones; their abilities enter standby (nothing resolves).
	## Returns {"results": every destroyed-or-replaced top card,
	##          "destroyed": truly destroyed only}.
	## Zones whose card can't be destroyed are skipped (and not reported).
	## The targets are the top cards when the destroy starts: a card that
	## lands in a later zone meanwhile (an on_destroy playing a copy,
	## EBP05-034, resolves at once) is not one of them.
	var results: Array[Dictionary] = []
	var destroyed: Array[Dictionary] = []
	var targets: Dictionary = {}
	for zi in zone_indices:
		if zi >= 0 and zi < 8:
			targets[zi] = target.get_zone_top_card(zi).get("id", "")
	for zi in zone_indices:
		if zi < 0 or zi >= 8:
			continue
		if target.get_zone_top_card(zi).get("id", "") != targets[zi]:
			continue
		var outcome: Outcome = await _destroy_by_effect(target, zi)
		if outcome.card.is_empty():
			continue
		results.append(outcome.card)
		if not outcome.replaced:
			destroyed.append(outcome.card)
	return {"results": results, "destroyed": destroyed}




func destroy_zone_and_adjacent(player_id: int, target: PlayerState, valid_zones: Array[int], prompt: String, max_rank: int = -1) -> Array[Dictionary]:
	## Let a player choose a zone, then destroy all battle cards in that zone and adjacent zones.
	## If max_rank > 0, only cards with rank <= max_rank are destroyed.
	## valid_zones controls which zones can be chosen (e.g. all 8, or column-restricted).
	## Returns the array of destroyed card data.
	if valid_zones.is_empty():
		return []

	# The rank cap rides on the prompt request so the bot can score zones by
	# what would actually be destroyed.
	var chosen: int = await h.select_zone_target(player_id, target.player_id, valid_zones, prompt, false, "", max_rank)
	if chosen < 0:
		return []

	var affected: Array[int] = [chosen]
	for adj in CardEffect.get_adjacent_zones(chosen):
		if adj not in affected:
			affected.append(adj)

	if max_rank > 0:
		var filtered: Array[int] = []
		for zi in affected:
			var card := target.get_zone_top_card(zi)
			if not card.is_empty() and queries.get_effective_field_rank(card, target.player_id) <= max_rank:
				filtered.append(zi)
		return await destroy_zones(target, filtered)
	else:
		return await destroy_zones(target, affected)




func can_destroy_card(target: PlayerState, card_data: Dictionary) -> bool:
	## Whether no destroy protection stops an effect destroying this card now
	## (see _destruction_protector). A pure query: nothing is noted.
	return _destruction_protector(target, card_data).is_empty()




func _passes_can_be_destroyed_filter(card_data: Dictionary, watcher_player_id: int) -> bool:
	## Evaluate TRIGGER_FILTERS["can_be_destroyed"]. When the filter doesn't
	## pass, the card's can_be_destroyed override is skipped (defaulting to
	## "can be destroyed").
	## "caused_by_opponent": bool — true = override fires only when the
	##   opponent's active effect is causing the destruction (e.g.
	##   EBP01-075 "cannot be Destroyed by your opponent's effects").
	## "own_turn": bool — gate by the card owner's turn ownership.
	return TriggerFilters.passes_destruction_gate(
		get_trigger_filter(card_data, "can_be_destroyed"),
		game_state.current_player_id == watcher_player_id, check_timing.active_player_id, watcher_player_id)




func _passes_would_be_destroyed_filter(card_data: Dictionary, watcher_player_id: int) -> bool:
	## Evaluate TRIGGER_FILTERS["on_would_be_destroyed"]. When the filter doesn't
	## pass, the card's replacement hook is skipped (normal destruction proceeds).
	## Same keys as can_be_destroyed: "caused_by_opponent" gates on the opponent's
	## active effect causing the destruction (rule-driven overload/crush have no
	## active effect, so such hooks stay silent there), "own_turn" gates by turn.
	return TriggerFilters.passes_destruction_gate(
		get_trigger_filter(card_data, "on_would_be_destroyed"),
		game_state.current_player_id == watcher_player_id, check_timing.active_player_id, watcher_player_id)




func _can_destroy_card(target: PlayerState, card_data: Dictionary) -> bool:
	## Whether an effect destroying this card now — the destroy itself or a
	## destroy prompt about to offer it — may destroy it. A protecting card
	## is noted (GameEvents.passive_applied destroy_protection).
	var protector := _destruction_protector(target, card_data)
	if protector.is_empty():
		return true
	check_timing.note_passive_applied(target.player_id, protector, GameEvents.PASSIVE_DESTROY_PROTECTION)
	return false


func _destruction_protector(target: PlayerState, card_data: Dictionary) -> Dictionary:
	## The card whose effect keeps an effect from destroying this card now,
	## or {}: the card's own can_be_destroyed, else any of the owner's active
	## cards (monster, battle zones, strategy zones) whose
	## `protects_card_from_destruction` returns true.
	## `card_data` may be a battle card (zone_idx 0-7) or a strategy card
	## (zone_idx -1 since strategies don't sit in numbered zones).
	var effect := get_effect(card_data)
	if effect and _passes_can_be_destroyed_filter(card_data, target.player_id):
		var ctx := _build_context(target.player_id, card_data)
		# The destroying card, for protection worded by source type
		# ("by your opponent's monster card effects", EBP05-040).
		ctx.metadata["destroy_source_card"] = check_timing.active_card
		if not effect.can_be_destroyed(ctx):
			return card_data

	var card_id: String = card_data.get("id", "")
	var zone_idx: int = -1
	for i in range(8):
		if target.get_zone_top_card(i).get("id", "") == card_id:
			zone_idx = i
			break

	if not target.current_monster.is_empty() \
			and _passes_protects_filter(target.current_monster, target.player_id):
		var m_effect := get_effect(target.current_monster)
		if m_effect and m_effect.protects_card_from_destruction(
				_build_context(target.player_id, target.current_monster), card_data, zone_idx):
			return target.current_monster
	for i in range(8):
		var zc := target.get_zone_top_card(i)
		if zc.is_empty():
			continue
		if not _passes_protects_filter(zc, target.player_id):
			continue
		var ze := get_effect(zc)
		if ze and ze.protects_card_from_destruction(
				_build_context(target.player_id, zc), card_data, zone_idx):
			return zc
	for sz_card in target.strategy_zones:
		if sz_card.is_empty():
			continue
		if not _passes_protects_filter(sz_card, target.player_id):
			continue
		var sz_effect := get_effect(sz_card)
		if sz_effect and sz_effect.protects_card_from_destruction(
				_build_context(target.player_id, sz_card), card_data, zone_idx):
			return sz_card
	return {}




func _passes_protects_filter(card_data: Dictionary, watcher_player_id: int) -> bool:
	## Evaluate TRIGGER_FILTERS["protects_card_from_destruction"] for protector
	## cards. When the filter doesn't pass the override is skipped.
	## Supported keys (same semantics as can_be_destroyed):
	## "caused_by_opponent": bool — true = protect only when opponent's effect
	##   caused the destruction (e.g. EBP04-048 Little Godzilla).
	## "own_turn": bool — gate by the protector's turn ownership.
	return TriggerFilters.passes_destruction_gate(
		get_trigger_filter(card_data, "protects_card_from_destruction"),
		game_state.current_player_id == watcher_player_id, check_timing.active_player_id, watcher_player_id)




func _destroy_by_effect(target: PlayerState, zone_idx: int) -> Outcome:
	## destroy() with cause EFFECT, plus the destroyed card's own on_destroy
	## hook (resolved on the spot).
	var outcome := destroy(target, zone_idx, Cause.EFFECT)
	if outcome.card.is_empty() or outcome.replaced or not has_trigger(outcome.card, "on_destroy"):
		return outcome
	# "When this card is <Destroy> by your opponent's effect" (EBP05-034):
	# the destroying ability is the one resolving now.
	if not TriggerFilters.passes_cause_gate(get_trigger_filter(outcome.card, "on_destroy"),
			check_timing.active_player_id, target.player_id):
		return outcome
	var d_effect := get_effect(outcome.card)
	check_timing.note_effect_resolving(target.player_id, outcome.card)
	@warning_ignore("redundant_await")
	await d_effect.on_destroy(_build_context(target.player_id, outcome.card), zone_idx)
	return outcome




func _destroy_one_by_effect(target: PlayerState, zone_idx: int) -> Dictionary:
	## A single effect destroy (its abilities enter standby). Returns the
	## destroyed/replaced card, or {} when nothing was destroyed.
	var outcome: Outcome = await _destroy_by_effect(target, zone_idx)
	return outcome.card




func _log_destroy(target_player_id: int, zone_idx: int, destroyed_card: Dictionary) -> void:
	if not check_timing.active_card.is_empty():
		h.log_message.emit(GameLog.effect_destroyed_card(
			check_timing.active_player_id, check_timing.active_card.get("id", ""),
			target_player_id, zone_idx, destroyed_card.get("id", "")
		))




func get_strategy_discard_interceptor(player_id: int) -> int:
	## Check if any zone card can intercept strategy discards (e.g. EBP02-012 in zone 8).
	## Returns the zone index (0-indexed) of the intercepting card, or -1 if none.
	var player := game_state.players[player_id]
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty():
			var effect := get_effect(zone_card)
			if effect and effect.can_intercept_strategy_discard(_build_context(player_id, zone_card)):
				return i
	return -1




func destroy_strategy_zone(player: PlayerState, zone_index: int) -> Dictionary:
	## Effect-driven destroy of a strategy card. Thin wrapper over
	## discard_strategy_from_zone that takes a PlayerState (ergonomic for card
	## scripts holding ctx.owner / ctx.opponent) and uses default options:
	## interceptor + banish_or_discard + strategy_discarded triggers, with
	## destruction-protection (EBP04-048) honored. Use this instead of raw
	## strategy_zones[i] = {} + discard_pile.append patterns.
	return await discard_strategy_from_zone(player.player_id, zone_index)




func discard_strategy_from_zone(player_id: int, zone_index: int, bypass_protection: bool = false) -> Dictionary:
	## Remove a strategy card from a strategy zone, applying replacement effects (10.2.1.3).
	## If an interceptor is active, stacks the card under it instead of discarding.
	## The strategy_discarded abilities (not when intercepted) and the card's
	## own on_strategy_area_left enter standby.
	## When bypass_protection is true, skips the destruction-protection check —
	## set this for rule-driven moves (start phase discard, invasion-base destruction)
	## that aren't <Destroy> by an effect. Effect-driven destroys leave it false so
	## protectors like EBP04-048 (Little Godzilla) take effect.
	## Returns the removed card (empty dict if zone was already empty or protected).
	var player := game_state.players[player_id]
	var card: Dictionary = player.strategy_zones[zone_index]
	if card.is_empty():
		return {}
	if not bypass_protection and not _can_destroy_card(player, card):
		return {}
	# Also drops any cards stacked under this strategy (e.g. EBP04-089's RAGE
	# markers): they never enter the discard pile; the only other under-stack
	# user (EBP03-013) never places real cards there.
	player.clear_strategy_zone(zone_index)

	var intercept_zone := get_strategy_discard_interceptor(player_id)
	var intercepted: bool = intercept_zone >= 0
	if intercepted:
		# Let the interceptor card opt out of the replacement (e.g. EBP02-012
		# Frozen Godzilla prompts the player). Default returns true so cards
		# without an override keep mandatory-replacement semantics.
		var interceptor_card: Dictionary = player.get_zone_top_card(intercept_zone)
		var effect := get_effect(interceptor_card)
		if effect:
			@warning_ignore("redundant_await")
			intercepted = await effect.should_intercept_strategy_discard(
				_build_context(player_id, interceptor_card), card)

	if intercepted:
		player.add_card_under_zone(intercept_zone, card)
	else:
		CardMover.banish_or_discard(player, [card])

	# Replacement means it wasn't truly discarded — skip discard triggers;
	# it left the strategy card area either way.
	if not intercepted:
		dispatcher.trigger_strategy_discarded(player_id, card)
	dispatcher.trigger_strategy_area_left(player_id, card)
	# The zone-write hook, after the reports (a no-op: the interceptor's
	# zone holds a card, so it is not the monster's).
	check_timing.crush_now(player_id)
	return card




func destroy_base_strategies_on_invasion(to_zone: int) -> void:
	## Destroy all <Base> strategy cards when any monster invades into zones 6-8 (12.9.2).
	## Checks both players' strategy zones. Uses discard_strategy_from_zone for replacement effects.
	if to_zone < 6:
		return
	for pid in range(2):
		var player := game_state.players[pid]
		for i in range(player.strategy_zones.size() - 1, -1, -1):
			if not player.strategy_zones[i].is_empty() and queries.is_base_strategy(player.strategy_zones[i]):
				# Rule-driven invasion destruction (12.9.2) — bypass protection.
				await discard_strategy_from_zone(pid, i, true)
