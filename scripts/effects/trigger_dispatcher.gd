class_name TriggerDispatcher
extends EffectModule

## Dispatches CardEffect trigger methods across active cards:
## iterates monster / zone tops / strategies, consults the registry and
## TRIGGER_FILTERS gates, builds contexts, and feeds CheckTiming.
## Operations report what happened through the trigger_* functions, which
## find the watching abilities and submit them to CheckTiming; the private
## _collect_* functions are the only builders of StandbyEntry, and no
## caller outside this module handles StandbyEntry arrays.


func has_trigger(card_data: Dictionary, method_name: String) -> bool:
	## EffectModule.has_trigger for automatic abilities: every _collect_*
	## function asks it when the trigger condition occurs. Two gates on the
	## ability existing, both read here and nowhere else (ADR 0002, ADR 0004):
	## - Lose abilities: noting the source when a card's ability is skipped
	##   because the card lost its abilities (GameEvents.passive_applied
	##   lose_abilities): the dispatcher is where the engine acts on the loss.
	##   Only an ability whose TRIGGER_FILTERS turn / phase gates pass now is
	##   noted — one its filter would have dropped anyway changed nothing.
	## - Condition keywords (TriggerFilters.CONDITION_KEYWORDS, <Dominate>
	##   12.10): the ability is active, so can trigger, only while the
	##   keyword's condition holds. Checked at trigger time only — an ability
	##   in standby still resolves after the condition stops holding (10.6.7).
	if not registry.has_trigger(card_data, method_name):
		return false
	var remover := queries.ability_remover(card_data)
	if remover.is_empty():
		return _condition_keywords_pass(card_data, method_name)
	if _turn_and_phase_gates_pass(card_data, method_name):
		check_timing.note_passive_applied(int(remover["owner"]), remover["card"],
				GameEvents.PASSIVE_LOSE_ABILITIES)
	return false


func _condition_keywords_pass(card_data: Dictionary, method_name: String) -> bool:
	## The condition-keyword keys of the card's TRIGGER_FILTERS for
	## `method_name` (TriggerFilters.passes_condition_keywords), against its
	## master's board. A card with no master in any area fails a declared
	## keyword (no "your invading monster" to compare).
	var filter := registry.get_trigger_filter(card_data, method_name)
	if not TriggerFilters.has_condition_keyword(filter):
		return true
	var master_id := _master_of(card_data)
	if master_id < 0:
		return false
	return TriggerFilters.passes_condition_keywords(filter,
			game_state.players[master_id].monster_zone, game_state.players[1 - master_id].monster_zone)


func _master_of(card_data: Dictionary) -> int:
	## The player whose area holds the card (per-copy instance id): its
	## active cards first, then the cards under them, the hand, the discard
	## pile and the deck. -1 when no area holds it.
	var card_id: String = card_data.get("id", "")
	for pid in range(2):
		for card: Dictionary in _active_cards(pid):
			if card.get("id", "") == card_id:
				return pid
	for pid in range(2):
		var player := game_state.players[pid]
		var areas: Array = [player.monster_stack, player.hand, player.discard_pile, player.main_deck]
		for i in range(8):
			areas.append(player.get_zone_stack(i))
		for area: Array in areas:
			for card: Dictionary in area:
				if card.get("id", "") == card_id:
					return pid
	return -1


func _turn_and_phase_gates_pass(card_data: Dictionary, method_name: String) -> bool:
	## The "own_turn" and "phase" keys of the card's TRIGGER_FILTERS for
	## `method_name`, against the live turn and phase (its master is the
	## player whose topmost monster card it is).
	var filter := registry.get_trigger_filter(card_data, method_name)
	if filter.has("phase") and int(filter["phase"]) != game_state.current_phase:
		return false
	if filter.has("own_turn"):
		var master_id: int = 0 if game_state.players[0].current_monster.get("id", "") == card_data.get("id", "") else 1
		if bool(filter["own_turn"]) != (game_state.current_player_id == master_id):
			return false
	return true


func _passes_trigger_filter(filter: Dictionary, player_id: int, old_value: int, new_value: int) -> bool:
	return TriggerFilters.passes_basic(filter, game_state.current_phase, game_state.current_player_id == player_id, old_value, new_value)




# --- Trigger dispatchers ---

func _passes_enter_filter(card_data: Dictionary) -> bool:
	## Evaluate TRIGGER_FILTERS["on_enter"].
	## "played_from_hand": bool — gate by how the card entered play. true =
	##   only fire when played from hand (matches "if played from hand" rule
	##   text); false = only when entered via an effect (search / evolution /
	##   discard / etc.). Reads `card_data["played_from_effect"]` (set by
	##   trigger_enter) and inverts it for the filter API.
	return TriggerFilters.passes_enter(get_trigger_filter(card_data, "on_enter"), card_data.get("played_from_effect", false))




func trigger_enter(player_id: int, card_data: Dictionary, from_effect: bool = false, through_evolution: bool = false) -> void:
	## Trigger <Enter> effect on the card that just entered play.
	## If from_effect is true, marks the card so enter effects know it wasn't played from hand.
	## If through_evolution is true, marks the card for through-evolution enter effects
	## (e.g. EBP01-054); only perform_evolution passes it.
	## Both marks describe THIS entry only: per-copy card dicts survive
	## discard/deck round-trips, so a mark left over from an earlier entry must
	## be cleared or a later normal replay would re-fire the gated effect.
	## The <Enter> ability enters standby and resolves at the next check
	## timing (10.6.2, 10.4.3), alongside whatever else the play triggered.
	check_timing.submit(_collect_enter_entries(player_id, card_data, from_effect, through_evolution))


func _collect_enter_entries(player_id: int, card_data: Dictionary, from_effect: bool = false, through_evolution: bool = false) -> Array:
	## Stamp this entry's play marks on the card (see trigger_enter) and
	## collect its <Enter> ability, without submitting it.
	if from_effect:
		card_data["played_from_effect"] = true
	else:
		card_data.erase("played_from_effect")
	if through_evolution:
		card_data["played_through_evolution"] = true
	else:
		card_data.erase("played_through_evolution")
	if not has_trigger(card_data, "on_enter"):
		return []
	if not _passes_enter_filter(card_data):
		return []
	var effect := get_effect(card_data)
	if not effect:
		return []
	return [StandbyEntry.new(
			player_id, card_data, effect.on_enter.bind(_build_context(player_id, card_data)))]




func trigger_when_invading(player_id: int, from_zone: int, to_zone: int) -> void:
	## The invading monster's <When invading> ability (12.3) enters standby —
	## one step of an advance from an invasion (MonsterMover.advance).
	check_timing.submit(_collect_when_invading_entries(player_id, from_zone, to_zone))




func _collect_when_invading_entries(player_id: int, from_zone: int, to_zone: int) -> Array:
	## The <When invading> entry; zone_had_card captures the zone before Crush.
	var entries: Array = []
	var player := game_state.players[player_id]
	if has_trigger(player.current_monster, "on_when_invading"):
		var effect := get_effect(player.current_monster)
		var ctx := _build_context(player_id, player.current_monster)
		# Capture zone state before crush resolves (for effects that check zone occupancy)
		var zone_idx := to_zone - 1
		if zone_idx >= 0 and zone_idx < 8:
			ctx.metadata["zone_had_card"] = player.zone_has_cards(zone_idx)
		entries.append(StandbyEntry.new(player_id, player.current_monster, effect.on_when_invading.bind(ctx, from_zone, to_zone)))
	return entries




func trigger_crush_and_revenge(player_id: int, card_data: Dictionary, crushed: bool) -> void:
	## A destroyed card's <Revenge> (12.7) and, when `crushed`, crush abilities
	## enter standby.
	check_timing.submit(_collect_crush_and_revenge_entries(player_id, card_data, crushed))




func _collect_crush_and_revenge_entries(player_id: int, card_data: Dictionary, crushed: bool) -> Array:
	## The <Revenge> standby entry for a destroyed card (12.7) — and, when it
	## was `crushed` (11.3), its crush ability. The card is already in the
	## discard pile; the entries still resolve (10.6.7). When a crushed card
	## has both on_crush and on_revenge, they are merged into a single entry
	## so the card only appears once in standby choice prompts.
	## DestructionEngine.destroy decides which causes fire <Revenge>.
	var entries: Array = []
	var has_crush := crushed and has_trigger(card_data, "on_crush")
	var has_revenge := has_trigger(card_data, "on_revenge")
	if has_crush and has_revenge:
		var effect := get_effect(card_data)
		var ctx := _build_context(player_id, card_data)
		var combined_cb := func():
			@warning_ignore("redundant_await")
			await effect.on_crush(ctx)
			h.log_message.emit(GameLog.revenge_triggered(player_id, card_data.get("id", "")))
			@warning_ignore("redundant_await")
			await effect.on_revenge(ctx)
		entries.append(StandbyEntry.new(player_id, card_data, combined_cb))
	elif has_crush:
		var effect := get_effect(card_data)
		var ctx := _build_context(player_id, card_data)
		entries.append(StandbyEntry.new(player_id, card_data, effect.on_crush.bind(ctx)))
	elif has_revenge:
		var effect := get_effect(card_data)
		var ctx := _build_context(player_id, card_data)
		var revenge_cb := func():
			h.log_message.emit(GameLog.revenge_triggered(player_id, card_data.get("id", "")))
			@warning_ignore("redundant_await")
			await effect.on_revenge(ctx)
		entries.append(StandbyEntry.new(player_id, card_data, revenge_cb))
	return entries



func trigger_on_destroy(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> void:
	## The destroyed card's own on_destroy ability enters standby (Crush and
	## Overload; an effect destroy resolves it on the spot).
	check_timing.submit(_collect_on_destroy_entries(player_id, destroyed_card, zone_idx))




func _collect_on_destroy_entries(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> Array:
	## Standby entry for the destroyed card's own on_destroy ability. The card
	## is already in the discard pile; the entry still resolves (10.6.7).
	## Submitted (trigger_on_destroy) by DestructionEngine.destroy for Crush
	## and Overload; an effect destroy resolves on_destroy on the spot
	## (_destroy_by_effect).
	if not has_trigger(destroyed_card, "on_destroy"):
		return []
	# Crush and Overload are rule actions, never an effect: an on_destroy
	# gated "caused_by_opponent" (EBP05-034) does not trigger.
	if not TriggerFilters.passes_cause_gate(get_trigger_filter(destroyed_card, "on_destroy"), -1, player_id):
		return []
	var effect := get_effect(destroyed_card)
	if effect == null:
		return []
	return [StandbyEntry.new(player_id, destroyed_card,
			effect.on_destroy.bind(_build_context(player_id, destroyed_card), zone_idx))]




func _passes_discard_from_hand_filter(card_data: Dictionary, player_id: int) -> bool:
	## Evaluate TRIGGER_FILTERS["on_discard_from_hand"] for the discarded card's
	## self-trigger. The discard may happen on either player's turn, so the
	## relevant gate is who *caused* the discard, not whose turn it is.
	## "caused_by_opponent": bool — true = fire only when an opponent effect caused
	##   the discard (e.g. EBP04-046 Rodan); false = fire only when the owner's own
	##   effect caused it. Rules-based discards (no active effect) match neither
	##   value, so the trigger is skipped under either setting.
	## "own_turn": bool — secondary gate by the card owner's turn ownership.
	return TriggerFilters.passes_discard_from_hand(
		get_trigger_filter(card_data, "on_discard_from_hand"),
		game_state.current_player_id == player_id, check_timing.active_player_id, player_id)


func _passes_discard_condition(effect: CardEffect, card_data: Dictionary, ctx: EffectContext) -> bool:
	## Card-specific trigger-time gate (e.g. EBP03-067's 2-color check), checked
	## once at discard time; NOT re-evaluated when a deferred entry resolves.
	if not has_trigger(card_data, "discard_from_hand_condition"):
		return true
	return effect.discard_from_hand_condition(ctx)




func trigger_discard_from_hand(player_id: int, card_data: Dictionary) -> void:
	## Discard-from-hand ability of the card being discarded. It's an automatic
	## ability: it enters standby (10.6.2) and resolves at the next check
	## timing. Test seam for one card's hook: the engine discards through
	## CardMover.discard_from_hand, which submits every watcher in one batch.
	var entries := _collect_discard_from_hand_entries(player_id, card_data)
	check_timing.submit(entries)




func _collect_discard_from_hand_entries(player_id: int, card_data: Dictionary) -> Array:
	var entries: Array = []
	if has_trigger(card_data, "on_discard_from_hand") and _passes_discard_from_hand_filter(card_data, player_id):
		var effect := get_effect(card_data)
		var ctx := _build_context(player_id, card_data)
		if _passes_discard_condition(effect, card_data, ctx):
			entries.append(StandbyEntry.new(player_id, card_data, effect.on_discard_from_hand.bind(ctx)))
	return entries




func trigger_hand_cards_discarded_batch(player_id: int, cards: Array, cause: CardMover.DiscardCause) -> void:
	## Standby-resolve on_discard_from_hand and on_hand_card_discarded for a
	## set of cards discarded simultaneously, per rule 10.4.3. Bundling all
	## entries into one batch lets the player choose resolution order when
	## multiple cards trigger at once (e.g. discarding two EBP04-046 Rodans
	## from hand). The INVASION_COST cause adds each card's
	## on_discarded_for_invasion. Called by CardMover.discard_from_hand.
	if cards.is_empty():
		return
	var entries: Array = []
	for card in cards:
		if cause == CardMover.DiscardCause.INVASION_COST:
			entries.append_array(_collect_discarded_for_invasion_entries(player_id, card))
		entries.append_array(_collect_discard_from_hand_entries(player_id, card))
		entries.append_array(_collect_hand_card_discarded_entries(player_id, card))
	check_timing.submit(entries)




func _collect_discarded_for_invasion_entries(player_id: int, card_data: Dictionary) -> Array:
	## The callback checks on_discarded_for_invasion and plays from discard if true.
	var entries: Array = []
	if has_trigger(card_data, "on_discarded_for_invasion"):
		entries.append(StandbyEntry.new(player_id, card_data, _resolve_discarded_for_invasion.bind(player_id, card_data)))
	return entries




func _resolve_discarded_for_invasion(player_id: int, card_data: Dictionary) -> void:
	var effect := get_effect(card_data)
	if effect:
		var ctx := _build_context(player_id, card_data)
		if effect.on_discarded_for_invasion(ctx):
			await mover.play_from_discard(player_id, card_data)




func trigger_burst_discard(player_id: int, card_data: Dictionary) -> void:
	## Trigger on_burst_discard on the Burst monster being discarded at end of turn.
	var effect := get_effect(card_data)
	if effect:
		await check_timing.run_effect(player_id, card_data, effect.on_burst_discard.bind(_build_context(player_id, card_data)))




func apply_rage_reset(player_id: int) -> int:
	## Called at start phase rage reset. Returns new rage value (0 by default).
	## Effects can intercept by returning a non-zero value from on_rage_reset.
	var player := game_state.players[player_id]
	var candidates: Array = []
	var me := get_effect(player.current_monster)
	if me and has_trigger(player.current_monster, "on_rage_reset"):
		candidates.append({"card": player.current_monster, "effect": me})
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty():
			var ze := get_effect(zone_card)
			if ze and has_trigger(zone_card, "on_rage_reset"):
				candidates.append({"card": zone_card, "effect": ze})
	for sz_card in player.strategy_zones:
		if not sz_card.is_empty():
			var se := get_effect(sz_card)
			if se and has_trigger(sz_card, "on_rage_reset"):
				candidates.append({"card": sz_card, "effect": se})
	for entry in candidates:
		var ctx := _build_context(player_id, entry.card)
		check_timing.note_effect_resolving(player_id, entry.card)
		var result: int = await entry.effect.on_rage_reset(ctx)
		if result != 0:
			return result
	return 0




func trigger_rage_changed(player_id: int, old_rage: int, new_rage: int) -> void:
	## Rage abilities on both players' active cards (monster + zone tops —
	## stacked cards are inactive, 12.7.3 — + strategies) enter standby:
	## on_rage_changed on this player's, on_opponent_rage_changed on the
	## other player's. Each candidate is gated through TRIGGER_FILTERS
	## (phase / own_turn / direction).
	## A Rage increase of N is N increases (Q381: "each time 【Rage】
	## increases … resolve them one at a time"): an on_rage_changed
	## "increase" watcher gets one entry per point, each with its own
	## one-step span, sharing a copy_key so the order prompt lists the
	## ability once. Other watchers (EBP04-089 "place that many", the
	## on_opponent_rage_changed ones) get one entry with the whole span
	## (hunterdurbin/godzilla-sim-issue-tracker#29 row 2). A "once per
	## turn" increase watcher (TRIGGER_FILTERS once_per_turn, EBP05-013:
	## "If <Rage> increases by 2 or more at once, you still only send 2
	## cards") gets one entry for the whole increase, and none once it has
	## activated this turn.
	var entries: Array = []
	for card in _active_cards(player_id):
		entries.append_array(_collect_rage_entries(player_id, card, "on_rage_changed", old_rage, new_rage))
	var opp_id: int = 1 - player_id
	for card in _active_cards(opp_id):
		entries.append_array(_collect_rage_entries(opp_id, card, "on_opponent_rage_changed", old_rage, new_rage))
	check_timing.submit(entries)


func _collect_rage_entries(watcher_id: int, card: Dictionary, method: String, old_rage: int, new_rage: int) -> Array:
	if not has_trigger(card, method):
		return []
	var filter := get_trigger_filter(card, method)
	if not _passes_trigger_filter(filter, watcher_id, old_rage, new_rage):
		return []
	var effect := get_effect(card)
	var ctx := _build_context(watcher_id, card)
	var hook := Callable(effect, method)
	if filter.get("once_per_turn", false):
		return _once_per_turn_entries(watcher_id, card, method, hook.bind(ctx, old_rage, new_rage))
	if method != "on_rage_changed" or filter.get("direction", "") != "increase":
		return [StandbyEntry.new(watcher_id, card, hook.bind(ctx, old_rage, new_rage))]
	var entries: Array = []
	var copy_key := "%s:%s" % [card.get("id", ""), method]
	for step in range(old_rage, new_rage):
		var entry := StandbyEntry.new(watcher_id, card, hook.bind(ctx, step, step + 1))
		entry.copy_key = copy_key
		entries.append(entry)
	return entries




func _once_per_turn_entries(watcher_id: int, card: Dictionary, method: String, callback: Callable) -> Array:
	## The standby entry of an ability that "can only activate once per
	## turn": none once it has activated this turn; otherwise one entry
	## whose still_applies gate drops it if another copy activates first
	## (10.6.3.2). CheckTiming records the activation when it plays it.
	var key := "%s:%s" % [card.get("id", ""), method]
	var player := game_state.players[watcher_id]
	if player.ability_activated_in_turn(key, game_state.turn_number):
		return []
	var entry := StandbyEntry.new(watcher_id, card, callback,
			func() -> bool: return not player.ability_activated_in_turn(key, game_state.turn_number))
	entry.once_per_turn_key = key
	entry.copy_key = key
	return [entry]




func trigger_cards_drawn(player_id: int, count: int, source_card: Dictionary) -> void:
	## `player_id` drew `count` cards with the effect of `source_card`
	## (CardMover.draw_cards): the on_opponent_draw abilities on the other
	## player's active cards (3.2.3.1) enter standby, one entry per draw.
	## TRIGGER_FILTERS (TriggerFilters.passes_draw) are the trigger
	## condition: checked now, not when the ability resolves.
	var watcher_id: int = 1 - player_id
	var watcher := game_state.players[watcher_id]
	var entries: Array = []
	for card in _active_cards(watcher_id):
		if not has_trigger(card, "on_opponent_draw"):
			continue
		var zone_number: int = 0
		for i in range(8):
			if watcher.get_zone_top_card(i) == card:
				zone_number = i + 1
				break
		if not TriggerFilters.passes_draw(get_trigger_filter(card, "on_opponent_draw"), source_card, zone_number):
			continue
		var effect := get_effect(card)
		var ctx := _build_context(watcher_id, card)
		entries.append(StandbyEntry.new(watcher_id, card, effect.on_opponent_draw.bind(ctx, count, source_card)))
	check_timing.submit(entries)




func trigger_monster_advance(player_id: int, from_zone: int, to_zone: int) -> void:
	## "Whenever your monster advances" abilities on this player's active
	## cards enter standby (one step of an advance, from_zone → to_zone).
	check_timing.submit(_collect_monster_advance_entries(player_id, from_zone, to_zone))




func _collect_monster_advance_entries(player_id: int, from_zone: int, to_zone: int) -> Array:
	var entries: Array = []
	var player := game_state.players[player_id]

	if has_trigger(player.current_monster, "on_monster_advance"):
		var me := get_effect(player.current_monster)
		var ctx := _build_context(player_id, player.current_monster)
		entries.append(StandbyEntry.new(player_id, player.current_monster, me.on_monster_advance.bind(ctx, from_zone, to_zone)))

	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty() and has_trigger(zone_card, "on_monster_advance"):
			var ze := get_effect(zone_card)
			var ctx := _build_context(player_id, zone_card)
			entries.append(StandbyEntry.new(player_id, zone_card, ze.on_monster_advance.bind(ctx, from_zone, to_zone)))

	for sz_card in player.strategy_zones:
		if not sz_card.is_empty() and has_trigger(sz_card, "on_monster_advance"):
			var se := get_effect(sz_card)
			var ctx := _build_context(player_id, sz_card)
			entries.append(StandbyEntry.new(player_id, sz_card, se.on_monster_advance.bind(ctx, from_zone, to_zone)))

	return entries




func trigger_phase_start(phase: CardEnums.GamePhase) -> void:
	## Trigger phase start on all active cards for both players.
	## Per 10.4.3.2-10.4.3.3: turn player's abilities resolve first.
	var entries: Array = []
	for player_id in range(2):
		entries.append_array(_collect_phase_entries(player_id, phase, true))
	check_timing.submit(entries)




func trigger_phase_end(phase: CardEnums.GamePhase) -> void:
	## Trigger phase end on all active cards for both players.
	## Per 10.4.3.2-10.4.3.3: turn player's abilities resolve first.
	var entries: Array = []
	for player_id in range(2):
		entries.append_array(_collect_phase_entries(player_id, phase, false))
	check_timing.submit(entries)




func _passes_phase_filter(card_data: Dictionary, method_name: String, player_id: int, phase: CardEnums.GamePhase) -> bool:
	## Check if a card's TRIGGER_FILTERS[method_name] entry matches the given
	## phase and turn ownership. method_name is "on_phase_start" or "on_phase_end".
	return TriggerFilters.passes_phase(get_trigger_filter(card_data, method_name), phase, game_state.current_player_id == player_id)




func _collect_phase_entries(player_id: int, phase: CardEnums.GamePhase, is_start: bool) -> Array:
	## Collect standby entries for phase triggers from all active cards of a player.
	## Only includes cards whose effect script overrides the method AND passes the phase filter.
	var entries: Array = []
	var player := game_state.players[player_id]
	var method_name: String = "on_phase_start" if is_start else "on_phase_end"

	# Monster card
	if has_trigger(player.current_monster, method_name):
		var me := get_effect(player.current_monster)
		if _passes_phase_filter(player.current_monster, method_name, player_id, phase):
			var ctx := _build_context(player_id, player.current_monster)
			if not is_start or me.phase_start_applies(ctx, phase):
				var method: Callable = me.on_phase_start if is_start else me.on_phase_end
				entries.append(StandbyEntry.new(player_id, player.current_monster, method.bind(ctx, phase)))

	# Battle cards in zones (top card only)
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty() and has_trigger(zone_card, method_name):
			var ze := get_effect(zone_card)
			if _passes_phase_filter(zone_card, method_name, player_id, phase):
				var ctx := _build_context(player_id, zone_card)
				if not is_start or ze.phase_start_applies(ctx, phase):
					var method: Callable = ze.on_phase_start if is_start else ze.on_phase_end
					entries.append(StandbyEntry.new(player_id, zone_card, method.bind(ctx, phase)))

	# Strategy cards
	for sz_card in player.strategy_zones:
		if not sz_card.is_empty() and has_trigger(sz_card, method_name):
			var se := get_effect(sz_card)
			if _passes_phase_filter(sz_card, method_name, player_id, phase):
				var ctx := _build_context(player_id, sz_card)
				if not is_start or se.phase_start_applies(ctx, phase):
					var method: Callable = se.on_phase_start if is_start else se.on_phase_end
					entries.append(StandbyEntry.new(player_id, sz_card, method.bind(ctx, phase)))

	return entries




func _resolve_discard_play(player_id: int, card_data: Dictionary, is_optional: bool) -> void:
	## Play a card from discard via on-monster-played trigger. For optional
	## ('may play') effects, route through play_from_discard_or_skip so the
	## prompt is the standard "Play <card> from discard to a zone (or skip)"
	## zone-picker rather than a Yes/No choice. Mandatory plays use
	## play_from_discard directly (auto-picks zone, no skip).
	var placed_zone: int
	if is_optional:
		var card_name: String = card_data.get("name", "Unknown")
		placed_zone = await mover.play_from_discard_or_skip(
			player_id, card_data, tr("STR_EFF_PLACE_DISCARD_FMT") % card_name)
	else:
		placed_zone = await mover.play_from_discard(player_id, card_data)
	if placed_zone >= 0:
		trigger_battle_card_played(player_id, card_data, placed_zone)




func trigger_monster_played(player_id: int, old_monster: Dictionary, new_monster: Dictionary, discard_snapshot: Array = []) -> void:
	## Trigger on_monster_played on all active cards for this player.
	## Collects all applicable effects and submits them to standby (they
	## resolve at the next check timing).
	## `discard_snapshot` should be the discard pile captured BEFORE the new
	## monster's on_enter ran — cards milled into discard during enter (e.g.
	## EBP02-048 King Ghidorah 1991's mill 3) shouldn't qualify for
	## can_play_from_discard_on_monster_played because they weren't there to
	## "see" the monster get played. Empty array = use the current pile.
	var entries: Array = []
	var player := game_state.players[player_id]
	var triggered_ids: Array[String] = []

	# Battle cards in zones (top card only)
	# Track triggered IDs because effects can move cards to new zones during iteration.
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty() and has_trigger(zone_card, "on_monster_played"):
			var card_id: String = zone_card.get("id", "")
			if card_id in triggered_ids:
				continue
			triggered_ids.append(card_id)
			var ze := get_effect(zone_card)
			var ctx := _build_context(player_id, zone_card)
			entries.append(StandbyEntry.new(player_id, zone_card, ze.on_monster_played.bind(ctx, old_monster, new_monster)))

	# Strategy cards
	for sz_card in player.strategy_zones:
		if not sz_card.is_empty() and has_trigger(sz_card, "on_monster_played"):
			var se := get_effect(sz_card)
			var ctx := _build_context(player_id, sz_card)
			entries.append(StandbyEntry.new(player_id, sz_card, se.on_monster_played.bind(ctx, old_monster, new_monster)))

	check_timing.submit(entries)

	# Check discard pile for cards that can play from discard on monster played.
	# Use the pre-enter snapshot when provided so newly-milled cards don't
	# retroactively qualify. Filter to cards that are still in the live discard
	# (so something an effect already removed doesn't try to play).
	var pool: Array = discard_snapshot if not discard_snapshot.is_empty() else player.discard_pile.duplicate()
	var discard_entries: Array = []
	for discard_card in pool:
		if not discard_card in player.discard_pile:
			continue
		var de := get_effect(discard_card)
		if de:
			var ctx := _build_context(player_id, discard_card)
			if de.can_play_from_discard_on_monster_played(ctx):
				var optional: bool = de.is_discard_play_optional()
				discard_entries.append(StandbyEntry.new(player_id, discard_card, _resolve_discard_play.bind(player_id, discard_card, optional)))

	check_timing.submit(discard_entries)




func _passes_battle_card_played_filter(card_data: Dictionary, watcher_player_id: int, played_player_id: int, played_from_deck: bool, played_card: Dictionary) -> bool:
	## Evaluate TRIGGER_FILTERS["on_battle_card_played"] for battle-card-played triggers.
	## "own_turn": bool — gate by watcher's turn ownership (false = opponent's turn).
	## "played_by_opponent": bool — gate by who played the card; true = only when
	##                              the watcher's opponent played it. Use this
	##                              instead of own_turn for "your opponent plays..."
	##                              wording, since opponents can play cards on
	##                              your turn via certain effects.
	## "played_from_deck": bool — true = only when the played card came from the deck;
	##                            false = only when NOT from the deck (i.e. from hand/discard).
	## "played_trait": CardTrait — only when the played card has the trait (EBP05-024).
	return TriggerFilters.passes_battle_card_played(
		get_trigger_filter(card_data, "on_battle_card_played"),
		game_state.current_player_id == watcher_player_id,
		played_player_id != watcher_player_id, played_from_deck, played_card)




func trigger_battle_card_played(player_id: int, card_data: Dictionary, zone_index: int, played_from_deck: bool = false) -> void:
	## Trigger on_battle_card_played on all active cards from both players.
	## played_from_deck: true when the card was played directly from the deck (e.g. via a deck-dig effect).
	## Both sides are checked so opponent-watching effects (e.g. EBP04-028 Gigan) fire correctly.
	check_timing.submit(_collect_battle_card_played_entries(player_id, card_data, zone_index, played_from_deck))


func _collect_battle_card_played_entries(player_id: int, card_data: Dictionary, zone_index: int, played_from_deck: bool = false) -> Array:
	## The "when a battle card is played" watchers' entries (see
	## trigger_battle_card_played), without submitting them.
	var entries: Array = []
	var player := game_state.players[player_id]
	var opponent_id: int = 1 - player_id
	var opponent := game_state.players[opponent_id]
	var played_id: String = card_data.get("id", "")

	# Own monster card
	if has_trigger(player.current_monster, "on_battle_card_played"):
		if _passes_battle_card_played_filter(player.current_monster, player_id, player_id, played_from_deck, card_data):
			var me := get_effect(player.current_monster)
			var ctx := _build_context(player_id, player.current_monster)
			entries.append(StandbyEntry.new(player_id, player.current_monster, me.on_battle_card_played.bind(ctx, zone_index, played_from_deck)))

	# Own strategy cards (e.g. EBP02-073 Bloody Chainsaw — <Your Turn> effect)
	for sz_card in player.strategy_zones:
		if not sz_card.is_empty() and has_trigger(sz_card, "on_battle_card_played"):
			if _passes_battle_card_played_filter(sz_card, player_id, player_id, played_from_deck, card_data):
				var se := get_effect(sz_card)
				var ctx := _build_context(player_id, sz_card)
				entries.append(StandbyEntry.new(player_id, sz_card, se.on_battle_card_played.bind(ctx, zone_index, played_from_deck)))

	# Own battle cards in zones (top card only, skip the card that was just played)
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty() and zone_card.get("id", "") != played_id and has_trigger(zone_card, "on_battle_card_played"):
			if _passes_battle_card_played_filter(zone_card, player_id, player_id, played_from_deck, card_data):
				var ze := get_effect(zone_card)
				var ctx := _build_context(player_id, zone_card)
				entries.append(StandbyEntry.new(player_id, zone_card, ze.on_battle_card_played.bind(ctx, zone_index, played_from_deck)))

	# Opponent monster card (e.g. EBP04-028 Gigan — <Opponent's Turn> effect)
	if has_trigger(opponent.current_monster, "on_battle_card_played"):
		if _passes_battle_card_played_filter(opponent.current_monster, opponent_id, player_id, played_from_deck, card_data):
			var ome := get_effect(opponent.current_monster)
			var octx := _build_context(opponent_id, opponent.current_monster)
			entries.append(StandbyEntry.new(opponent_id, opponent.current_monster, ome.on_battle_card_played.bind(octx, zone_index, played_from_deck)))

	# Opponent strategy cards
	for sz_card in opponent.strategy_zones:
		if not sz_card.is_empty() and has_trigger(sz_card, "on_battle_card_played"):
			if _passes_battle_card_played_filter(sz_card, opponent_id, player_id, played_from_deck, card_data):
				var se := get_effect(sz_card)
				var ctx := _build_context(opponent_id, sz_card)
				entries.append(StandbyEntry.new(opponent_id, sz_card, se.on_battle_card_played.bind(ctx, zone_index, played_from_deck)))

	# Opponent battle cards in zones (top card only)
	for i in range(8):
		var zone_card := opponent.get_zone_top_card(i)
		if not zone_card.is_empty() and has_trigger(zone_card, "on_battle_card_played"):
			if _passes_battle_card_played_filter(zone_card, opponent_id, player_id, played_from_deck, card_data):
				var ze := get_effect(zone_card)
				var ctx := _build_context(opponent_id, zone_card)
				entries.append(StandbyEntry.new(opponent_id, zone_card, ze.on_battle_card_played.bind(ctx, zone_index, played_from_deck)))

	return entries




func _passes_hand_discarded_filter(card_data: Dictionary, watcher_player_id: int, discarded_card: Dictionary) -> bool:
	## Evaluate TRIGGER_FILTERS["on_hand_card_discarded"] for hand-discard triggers.
	## "card_type": "battle" | "strategy" | "monster" — discarded card's type must match.
	## "own_turn": bool — gate by watcher's turn ownership (false = opponent's turn).
	## "caused_by_opponent": bool — gate by whose active effect discarded it.
	return TriggerFilters.passes_hand_discarded(
		get_trigger_filter(card_data, "on_hand_card_discarded"),
		game_state.current_player_id == watcher_player_id, discarded_card,
		check_timing.active_player_id, watcher_player_id)




func trigger_hand_card_discarded(player_id: int, card_data: Dictionary) -> void:
	## Trigger on ALL active cards when a card is discarded from the owner's hand.
	## Collects all applicable effects and submits them to standby (they
	## resolve at the next check timing). Test seam for the watchers: the
	## engine discards through CardMover.discard_from_hand.
	check_timing.submit(_collect_hand_card_discarded_entries(player_id, card_data))




func _collect_hand_card_discarded_entries(player_id: int, card_data: Dictionary) -> Array:
	var entries: Array = []
	var player := game_state.players[player_id]

	# Monster card
	if has_trigger(player.current_monster, "on_hand_card_discarded"):
		if _passes_hand_discarded_filter(player.current_monster, player_id, card_data):
			var me := get_effect(player.current_monster)
			var ctx := _build_context(player_id, player.current_monster)
			entries.append(StandbyEntry.new(player_id, player.current_monster, me.on_hand_card_discarded.bind(ctx, card_data)))

	# Battle cards in zones (top card only)
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty() and has_trigger(zone_card, "on_hand_card_discarded"):
			if _passes_hand_discarded_filter(zone_card, player_id, card_data):
				var ze := get_effect(zone_card)
				var ctx := _build_context(player_id, zone_card)
				entries.append(StandbyEntry.new(player_id, zone_card, ze.on_hand_card_discarded.bind(ctx, card_data)))

	# Strategy cards
	for sz_card in player.strategy_zones:
		if not sz_card.is_empty() and has_trigger(sz_card, "on_hand_card_discarded"):
			if _passes_hand_discarded_filter(sz_card, player_id, card_data):
				var se := get_effect(sz_card)
				var ctx := _build_context(player_id, sz_card)
				entries.append(StandbyEntry.new(player_id, sz_card, se.on_hand_card_discarded.bind(ctx, card_data)))

	return entries




func trigger_counter_success(counterer_player_id: int, countered_player_id: int) -> void:
	## Trigger when a counter succeeds (CP >= threat). Collects:
	##   - on_counter_success on all active cards for the counterer (the player whose
	##     CP overcame the opponent's threat — i.e. the turn player in this game)
	##   - on_self_countered on the countered player's monster card (the one whose
	##     monster retreats and ranks up — the opponent in this game)
	## Resolves with rule action checks between each ability.
	var entries: Array = []
	var counterer := game_state.players[counterer_player_id]

	# Counterer side — "When you successfully counter your opponent's monster" cards
	if has_trigger(counterer.current_monster, "on_counter_success"):
		var me := get_effect(counterer.current_monster)
		var ctx := _build_context(counterer_player_id, counterer.current_monster)
		entries.append(StandbyEntry.new(counterer_player_id, counterer.current_monster, me.on_counter_success.bind(ctx)))

	for i in range(8):
		var zone_card := counterer.get_zone_top_card(i)
		if not zone_card.is_empty() and has_trigger(zone_card, "on_counter_success"):
			var ze := get_effect(zone_card)
			var ctx := _build_context(counterer_player_id, zone_card)
			entries.append(StandbyEntry.new(counterer_player_id, zone_card, ze.on_counter_success.bind(ctx)))

	for sz_card in counterer.strategy_zones:
		if not sz_card.is_empty() and has_trigger(sz_card, "on_counter_success"):
			var se := get_effect(sz_card)
			var ctx := _build_context(counterer_player_id, sz_card)
			entries.append(StandbyEntry.new(counterer_player_id, sz_card, se.on_counter_success.bind(ctx)))

	# Countered side — only the monster card itself gets "countered" (battle cards aren't)
	var countered := game_state.players[countered_player_id]
	if has_trigger(countered.current_monster, "on_self_countered"):
		var cme := get_effect(countered.current_monster)
		var cctx := _build_context(countered_player_id, countered.current_monster)
		entries.append(StandbyEntry.new(countered_player_id, countered.current_monster, cme.on_self_countered.bind(cctx)))

	check_timing.submit(entries)




func _collect_strategy_discarded_entries(player_id: int, strategy_card: Dictionary) -> Array:
	var entries: Array = []
	var player := game_state.players[player_id]
	var discarded_id: String = strategy_card.get("id", "")

	# Self-trigger: the card being discarded reacts to its own discard
	# (already in the discard pile; it still resolves, 10.6.7).
	if has_trigger(strategy_card, "on_strategy_discarded"):
		var ds := get_effect(strategy_card)
		var dctx := _build_context(player_id, strategy_card)
		entries.append(StandbyEntry.new(player_id, strategy_card,
				ds.on_strategy_discarded.bind(dctx, strategy_card)))

	# Monster card
	if has_trigger(player.current_monster, "on_strategy_discarded"):
		var me := get_effect(player.current_monster)
		var ctx := _build_context(player_id, player.current_monster)
		entries.append(StandbyEntry.new(player_id, player.current_monster, me.on_strategy_discarded.bind(ctx, strategy_card)))

	# Battle cards in zones (top card only)
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty() and has_trigger(zone_card, "on_strategy_discarded"):
			var ze := get_effect(zone_card)
			var ctx := _build_context(player_id, zone_card)
			entries.append(StandbyEntry.new(player_id, zone_card, ze.on_strategy_discarded.bind(ctx, strategy_card)))

	# Strategy cards (skip the just-discarded card; it's already handled by self-trigger)
	for sz_card in player.strategy_zones:
		if not sz_card.is_empty() and sz_card.get("id", "") != discarded_id and has_trigger(sz_card, "on_strategy_discarded"):
			var se := get_effect(sz_card)
			var ctx := _build_context(player_id, sz_card)
			entries.append(StandbyEntry.new(player_id, sz_card, se.on_strategy_discarded.bind(ctx, strategy_card)))

	return entries




func trigger_strategy_area_left(player_id: int, strategy_card: Dictionary) -> void:
	## The strategy card left the strategy card area (any way: discarded,
	## intercepted, put under a battle card): its own on_strategy_area_left
	## enters standby (10.6.7: it resolves though the card changed areas).
	check_timing.submit(_collect_strategy_area_left_entries(player_id, strategy_card))


func _collect_strategy_area_left_entries(player_id: int, strategy_card: Dictionary) -> Array:
	var entries: Array = []
	if has_trigger(strategy_card, "on_strategy_area_left"):
		var effect := get_effect(strategy_card)
		entries.append(StandbyEntry.new(player_id, strategy_card,
				effect.on_strategy_area_left.bind(_build_context(player_id, strategy_card))))
	return entries


func trigger_strategy_discarded(player_id: int, strategy_card: Dictionary) -> void:
	## Trigger on the discarded card itself + ALL active cards when a strategy
	## is sent from strategy zone to discard. Collects all applicable effects
	## and submits them to standby (they resolve at the next check timing).
	check_timing.submit(_collect_strategy_discarded_entries(player_id, strategy_card))




func _passes_invasion_observed_filter(card_data: Dictionary, player_id: int) -> bool:
	## Evaluate TRIGGER_FILTERS["on_invasion_observed"] for an observer card.
	## "own_turn": bool — gate by the watcher's turn ownership.
	return TriggerFilters.passes_own_turn(get_trigger_filter(card_data, "on_invasion_observed"), game_state.current_player_id == player_id)




func trigger_invasion_observed(invading_player_id: int, from_zone: int, to_zone: int) -> void:
	## Trigger on ALL active cards for BOTH players when a monster invades.
	## Per 10.4.3.2-10.4.3.3: turn player's abilities resolve first.
	check_timing.submit(_collect_invasion_observed_entries(invading_player_id, from_zone, to_zone))




func _collect_invasion_observed_entries(invading_player_id: int, from_zone: int, to_zone: int) -> Array:
	var entries: Array = []
	for pid in range(2):
		var player := game_state.players[pid]

		if has_trigger(player.current_monster, "on_invasion_observed") \
				and _passes_invasion_observed_filter(player.current_monster, pid):
			var me := get_effect(player.current_monster)
			var ctx := _build_context(pid, player.current_monster)
			entries.append(StandbyEntry.new(pid, player.current_monster, me.on_invasion_observed.bind(ctx, invading_player_id, from_zone, to_zone)))

		for i in range(8):
			var zone_card := player.get_zone_top_card(i)
			if not zone_card.is_empty() and has_trigger(zone_card, "on_invasion_observed") \
					and _passes_invasion_observed_filter(zone_card, pid):
				var ze := get_effect(zone_card)
				var ctx := _build_context(pid, zone_card)
				entries.append(StandbyEntry.new(pid, zone_card, ze.on_invasion_observed.bind(ctx, invading_player_id, from_zone, to_zone)))

		for sz_card in player.strategy_zones:
			if not sz_card.is_empty() and has_trigger(sz_card, "on_invasion_observed") \
					and _passes_invasion_observed_filter(sz_card, pid):
				var se := get_effect(sz_card)
				var ctx := _build_context(pid, sz_card)
				entries.append(StandbyEntry.new(pid, sz_card, se.on_invasion_observed.bind(ctx, invading_player_id, from_zone, to_zone)))

	return entries




func trigger_leave_play(player_id: int, leaving_card: Dictionary, zone_index: int) -> void:
	## A card just left a zone for any reason (destroyed, overloaded, banished,
	## returned to hand/deck) — an area-changing trigger (10.6.4). The
	## on_leave_play ability enters standby (10.6.2) and resolves at the next
	## check timing. Distinct from on_destroy/on_revenge, which only fire for
	## <Destroy>. Used by linked-card effects (e.g. EBP04-067 ↔ token).
	var entries := _collect_leave_play_entries(player_id, leaving_card, zone_index)
	check_timing.submit(entries)




func _collect_leave_play_entries(player_id: int, leaving_card: Dictionary, zone_index: int) -> Array:
	## Standby entry for the leaving card's on_leave_play ability.
	if leaving_card.is_empty() or not has_trigger(leaving_card, "on_leave_play"):
		return []
	var effect := get_effect(leaving_card)
	if effect == null:
		return []
	var ctx := _build_context(player_id, leaving_card)
	return [StandbyEntry.new(player_id, leaving_card, effect.on_leave_play.bind(ctx, zone_index),
			effect.area_change_still_applies.bind(ctx))]




func trigger_zone_changed(player_id: int, moved_card: Dictionary, from_zone: int, to_zone: int) -> void:
	## A card moved between zones while staying in play — an area-changing
	## trigger (10.6.4). Enters standby like trigger_leave_play.
	check_timing.submit(_collect_zone_changed_entries(player_id, moved_card, from_zone, to_zone))


func _collect_zone_changed_entries(player_id: int, moved_card: Dictionary, from_zone: int, to_zone: int) -> Array:
	if moved_card.is_empty() or not has_trigger(moved_card, "on_zone_changed"):
		return []
	var effect := get_effect(moved_card)
	if effect == null:
		return []
	var ctx := _build_context(player_id, moved_card)
	return [StandbyEntry.new(player_id, moved_card, effect.on_zone_changed.bind(ctx, from_zone, to_zone),
			effect.area_change_still_applies.bind(ctx))]




func trigger_all_monster_enter_abilities(player_id: int) -> void:
	## Re-trigger the on_enter ability of the topmost monster card. Used by EBP04-041 (The New Gotengo).
	var player := game_state.players[player_id]
	if player.current_monster.is_empty():
		return
	# Pass the card's own marks back so the re-trigger keeps the original
	# entry's play mode instead of stamping a fresh "played from hand" entry.
	trigger_enter(player_id, player.current_monster,
		player.current_monster.get("played_from_effect", false),
		player.current_monster.get("played_through_evolution", false))




func trigger_zone_card_destroyed(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> void:
	## "Whenever a battle card is <Destroy>ed" watchers on both sides — the
	## destroyed card's owner (ally) first, then the opponent — enter standby.
	check_timing.submit(_collect_ally_zone_card_destroyed_entries(player_id, destroyed_card, zone_idx))
	check_timing.submit(_collect_opponent_zone_card_destroyed_entries(player_id, destroyed_card, zone_idx))




func _collect_ally_zone_card_destroyed_entries(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> Array:
	## Collect standby entries for on_ally_zone_card_destroyed triggers.
	## Iterates the destroying player's zone cards for cards with this trigger.
	var entries: Array = []
	var player := game_state.players[player_id]
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if zone_card.is_empty():
			continue
		if zone_card.get("id", "") == destroyed_card.get("id", ""):
			continue  # Skip the card that was just destroyed
		if not has_trigger(zone_card, "on_ally_zone_card_destroyed"):
			continue
		if not _passes_zone_destroyed_filter(zone_card, "on_ally_zone_card_destroyed", player, zone_idx, false):
			continue
		var effect := get_effect(zone_card)
		if effect:
			var ctx := _build_context(player_id, zone_card)
			entries.append(StandbyEntry.new(player_id, zone_card, effect.on_ally_zone_card_destroyed.bind(ctx, destroyed_card, zone_idx)))
	return entries




func _collect_opponent_zone_card_destroyed_entries(destroyed_player_id: int, destroyed_card: Dictionary, zone_idx: int) -> Array:
	## Collect standby entries for on_opponent_zone_card_destroyed triggers.
	## Iterates the opponent of the destroyed card's owner (they react when opponent's card is destroyed).
	var entries: Array = []
	var watcher_id: int = 1 - destroyed_player_id
	var watcher := game_state.players[watcher_id]
	var monster := watcher.current_monster
	if not monster.is_empty() and has_trigger(monster, "on_opponent_zone_card_destroyed"):
		if _passes_zone_destroyed_filter(monster, "on_opponent_zone_card_destroyed", watcher, zone_idx, true):
			var effect := get_effect(monster)
			if effect:
				var ctx := _build_context(watcher_id, monster)
				entries.append(StandbyEntry.new(watcher_id, monster, effect.on_opponent_zone_card_destroyed.bind(ctx, destroyed_card, zone_idx)))
	for i in range(8):
		var zone_card := watcher.get_zone_top_card(i)
		if zone_card.is_empty():
			continue
		if not has_trigger(zone_card, "on_opponent_zone_card_destroyed"):
			continue
		if not _passes_zone_destroyed_filter(zone_card, "on_opponent_zone_card_destroyed", watcher, zone_idx, true):
			continue
		var effect := get_effect(zone_card)
		if effect:
			var ctx := _build_context(watcher_id, zone_card)
			entries.append(StandbyEntry.new(watcher_id, zone_card, effect.on_opponent_zone_card_destroyed.bind(ctx, destroyed_card, zone_idx)))
	return entries




func _passes_zone_destroyed_filter(card_data: Dictionary, method_name: String, watcher: PlayerState, zone_idx: int, is_cross_board: bool) -> bool:
	## Evaluate TRIGGER_FILTERS[method_name] for zone-card-destroyed triggers.
	## `column: "monster"` — destroyed zone must be in the watcher's monster column.
	## `is_cross_board` distinguishes ally (false, same side) vs opponent (true, cross-board).
	return TriggerFilters.passes_zone_destroyed(get_trigger_filter(card_data, method_name), watcher.monster_zone, zone_idx, is_cross_board,
			game_state.current_player_id == watcher.player_id)




func _passes_card_returned_filter(card_data: Dictionary, watcher_player_id: int, returning_player_id: int) -> bool:
	## Evaluate TRIGGER_FILTERS["on_card_returned_from_discard"].
	## "own_turn": bool — gate by watcher's turn ownership.
	## "returned_by_opponent": bool — true = only when the watcher's opponent
	##                                returned the card.
	return TriggerFilters.passes_card_returned(
		get_trigger_filter(card_data, "on_card_returned_from_discard"),
		game_state.current_player_id == watcher_player_id, returning_player_id != watcher_player_id)




func _collect_card_returned_from_discard_entries(returning_player_id: int, card: Dictionary) -> Array:
	## Collect standby entries for on_card_returned_from_discard triggers from
	## active cards on BOTH players. TRIGGER_FILTERS gates by turn / who returned.
	var entries: Array = []
	for pid in range(2):
		var observer := game_state.players[pid]
		for i in range(8):
			var zone_card := observer.get_zone_top_card(i)
			if zone_card.is_empty():
				continue
			if not has_trigger(zone_card, "on_card_returned_from_discard"):
				continue
			if not _passes_card_returned_filter(zone_card, pid, returning_player_id):
				continue
			var effect := get_effect(zone_card)
			if effect:
				var ctx := _build_context(pid, zone_card)
				entries.append(StandbyEntry.new(pid, zone_card, effect.on_card_returned_from_discard.bind(ctx, card)))
	return entries




func trigger_card_returned_from_discard(returning_player_id: int, card: Dictionary) -> void:
	## Fire on_card_returned_from_discard triggers when a player returns a card from discard to hand.
	var entries := _collect_card_returned_from_discard_entries(returning_player_id, card)
	check_timing.submit(entries)
