class_name TriggerDispatcher
extends EffectModule

## Dispatches CardEffect trigger methods across active cards: walks the
## monster / zone tops / strategies, asks TriggerGate which printed abilities
## trigger (one live TriggerEvent per event and watching player), and feeds
## CheckTiming one StandbyEntry per matched ability (10.6).
## What happened is reported through the trigger_* functions, which find the
## watching abilities and submit them to CheckTiming; the private _collect_*
## functions are the only builders of StandbyEntry, and no caller outside
## this module handles StandbyEntry arrays. The change reports (a card
## changed place: enter, leave, destroy, a monster step, a zone move, a
## discard, a draw, a Rage change, …) are ChangeFinish's private reports:
## only its kind table calls them, after an operation's settle (ADR 0013;
## check_change_finish.py names them, REPORTS, and tests may call them).
## The rest are called by their operations: phase start / end, counter
## success, invasion observed and EBP04-041's <Enter> re-trigger report no
## change of place; the Burst discard's report is no change report because
## it awaits (its on_burst_discard resolves on the spot, and the finish
## never awaits), so PhaseActions runs it after the discard's settle.


func _collect(ev: TriggerEvent, areas: Array, args: Array = []) -> Array:
	## One standby entry per printed ability the gate matches for `ev` on each
	## card of `areas`, in that order (the order-choice prompt lists a
	## player's entries in submission order). Each calls `ev.method` with its
	## context, then `args`. Empty slots are skipped.
	var entries: Array = []
	for card: Dictionary in areas:
		var found := gate.matches(card, ev)
		if found.is_empty():
			continue
		var effect := get_effect(card)
		for found_match: TriggerMatch in found:
			var callback := Callable(effect, ev.method).bindv([found_match.ctx] + args)
			entries.append(_entry(ev.master_id, card, found_match, callback))
	return entries


func _entry(player_id: int, card: Dictionary, found: TriggerMatch, callback: Callable,
		still_applies: Callable = Callable()) -> StandbyEntry:
	## The standby entry of one matched ability. A "once per turn" ability
	## (TriggerMatch.once_per_turn_key) ceases to exist when another copy
	## activates first (10.6.3.2); CheckTiming records the activation when it
	## plays the entry. At an All Together table the entry first resolves its
	## opponent (resolve_opponent: a SINGLE ability's ctx.opponent).
	var entry := StandbyEntry.new(player_id, card, _resolving_opponent(found.ctx, callback), still_applies)
	entry.ability = found.ability
	entry.method = found.method
	entry.keywords = found.keywords
	var key := found.once_per_turn_key
	if key.is_empty():
		return entry
	var player := game_state.players[player_id]
	entry.still_applies = func() -> bool:
		return not player.ability_activated_in_turn(key, game_state.turn_number) \
				and (not still_applies.is_valid() or bool(still_applies.call()))
	entry.once_per_turn_key = key
	entry.copy_key = key
	return entry


func _resolving_opponent(ctx: EffectContext, callback: Callable) -> Callable:
	## `callback`, preceded at an All Together table by the resolution of
	## ctx's opponent (resolve_opponent, at the ability's resolution: inside
	## its resolution entry and controller scope). Head-to-head: `callback`.
	if not game_state.is_all_together():
		return callback
	return func() -> void:
		await resolve_opponent(ctx)
		@warning_ignore("redundant_await")
		await callback.call()


func _zone_tops(player: PlayerState, skip_id: String = "") -> Array[Dictionary]:
	## The player's zone top cards in zone order, but the one with `skip_id`.
	var cards: Array[Dictionary] = []
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty() and (skip_id.is_empty() or zone_card.get("id", "") != skip_id):
			cards.append(zone_card)
	return cards


func _strategies(player: PlayerState, skip_id: String = "") -> Array[Dictionary]:
	## The player's strategy cards in slot order, but the one with `skip_id`.
	var cards: Array[Dictionary] = []
	for sz_card in player.strategy_zones:
		if not sz_card.is_empty() and (skip_id.is_empty() or sz_card.get("id", "") != skip_id):
			cards.append(sz_card)
	return cards




# --- Trigger dispatchers ---

func trigger_enter(player_id: int, card_data: Dictionary, from_effect: bool = false, through_evolution: bool = false,
		by_play: bool = true) -> void:
	## Trigger <Enter> effect on the card that just entered play.
	## If from_effect is true, marks the card so enter effects know it wasn't played from hand.
	## If through_evolution is true, marks the card for through-evolution enter effects
	## (e.g. EBP01-054); only perform_evolution passes it.
	## Both marks describe THIS entry only: per-copy card dicts survive
	## discard/deck round-trips, so a mark left over from an earlier entry must
	## be cleared or a later normal replay would re-fire the gated effect.
	## The <Enter> ability enters standby and resolves at the next check
	## timing (10.6.2, 10.4.3), alongside whatever else the play triggered.
	## `by_play`: the card's own play set it off (StandbyEntry.by_play); false
	## for an <Enter> set off again later (EBP04-041).
	var entries := _collect_enter_entries(player_id, card_data, from_effect, through_evolution)
	for entry: StandbyEntry in entries:
		entry.by_play = by_play
	check_timing.submit(entries)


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
	return _collect(_live_event("on_enter").for_master(player_id).from_effect(from_effect), [card_data])




func trigger_when_invading(player_id: int, from_zone: int, to_zone: int) -> Array[EffectContext]:
	## The invading monster's <When invading> ability (12.3) enters standby —
	## one step of an advance from an invasion (MonsterMover.advance).
	## Returns the entries' contexts: the step's crush runs after this report
	## (Crush is an interrupt, ADR 0005), and MonsterMover.advance — the only
	## caller in play — stamps its outcome on them (crush_destroyed_battle_card)
	## before they resolve. Called on its own (a test), the key is absent:
	## read it with .get(…, false), "nothing crushed". The ability resolves
	## after the advance, Q137: "Q: Which resolves first: the 【When Invading】
	## effect, or the monster card’s advancement from invading? A: Monster
	## card effects that activate as a result of advancing will activate
	## first."
	var entries: Array = []
	var contexts: Array[EffectContext] = []
	var monster := game_state.players[player_id].current_monster
	## Each step of an invade 2 triggers 【When Invading】 again (12.3.2), and
	## each copy resolves on its own:
	##
	##   Q382: "Q: For abilities like 【When Invading】 or “When this advances,”
	##   if a monster advances multiple zones at once, can you resolve the
	##   multiple triggered effects together? A: No, you may not. In general,
	##   effects are resolved one at a time. If the effect can be shortcut, it
	##   may be, but if each resolution changes the outcome, you must resolve
	##   them individually."
	##
	## The copies share a copy_key, as Rage copies do:
	##
	##   Q381: "Q: For an ability that triggers “each time 【Rage】 increases,”
	##   if Rage increases by 3 at once, can you resolve the effect three times
	##   together? A: No, you may not. In general, effects are resolved one at
	##   a time. If the effect can be shortcut, it may be, but if each
	##   resolution changes the outcome (such as discarding cards from the top
	##   of the deck), you must resolve them one at a time."
	##
	## so copies that play alike resolve in step order with no order prompt.
	## A copy the card says plays differently (its override of
	## CardEffect.when_invading_copy_variant: its zone, its step's crush) is
	## listed apart and still prompts (hunterdurbin/godzilla-sim-issue-tracker#176).
	var effect := get_effect(monster)
	for found_match in gate.matches(monster, _live_event("on_when_invading").for_master(player_id)):
		contexts.append(found_match.ctx)
		var entry := _entry(player_id, monster, found_match,
				effect.on_when_invading.bind(found_match.ctx, from_zone, to_zone))
		if entry.copy_key.is_empty():
			entry.copy_key = TriggerGate.ability_key(monster, "on_when_invading", found_match.ability)
		entry.copy_variant = effect.when_invading_copy_variant.bind(found_match.ctx, from_zone, to_zone)
		entries.append(entry)
	check_timing.submit(entries)
	return contexts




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
	## With several printed crush or <Revenge> abilities, each is its own
	## entry; one of each merges.
	var entries: Array = []
	var crushes: Array[TriggerMatch] = []
	if crushed:
		crushes = gate.matches(card_data, _live_event("on_crush").for_master(player_id))
	var revenges := gate.matches(card_data, _live_event("on_revenge").for_master(player_id))
	if crushes.is_empty() and revenges.is_empty():
		return entries
	var effect := get_effect(card_data)
	if crushes.size() == 1 and revenges.size() == 1:
		var crush_ctx := crushes[0].ctx
		var revenge_ctx := revenges[0].ctx
		var combined_cb := func():
			# _entry resolves revenge_ctx's opponent; on_crush is its own ability.
			if game_state.is_all_together():
				await resolve_opponent(crush_ctx)
			@warning_ignore("redundant_await")
			await effect.on_crush(crush_ctx)
			@warning_ignore("redundant_await")
			await effect.on_revenge(revenge_ctx)
		var combined := _entry(player_id, card_data, revenges[0], combined_cb)
		# One entry plays both: its resolution entry names both
		# ("Crush · Revenge"), with the keywords of each.
		combined.method = "on_crush" + GameLog.ABILITY_JOIN + "on_revenge"
		combined.keywords = crushes[0].keywords.merged(revenges[0].keywords)
		entries.append(combined)
		return entries
	for found_match in crushes:
		entries.append(_entry(player_id, card_data, found_match, effect.on_crush.bind(found_match.ctx)))
	for found_match in revenges:
		entries.append(_entry(player_id, card_data, found_match, effect.on_revenge.bind(found_match.ctx)))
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
	# Crush and Overload are rule actions, never an effect: an on_destroy
	# gated "caused_by_opponent" (EBP05-034) does not trigger.
	return _collect(_live_event("on_destroy").for_master(player_id).caused_by(-1), [destroyed_card], [zone_idx])




func trigger_discard_from_hand(player_id: int, card_data: Dictionary) -> void:
	## Discard-from-hand ability of the card being discarded. It's an automatic
	## ability: it enters standby (10.6.2) and resolves at the next check
	## timing. Test seam for one card's hook: the engine discards through
	## CardMover.discard_from_hand, which submits every watcher in one batch.
	var entries := _collect_discard_from_hand_entries(player_id, card_data, check_timing.effect_controller_id)
	check_timing.submit(entries)




func _collect_discard_from_hand_entries(player_id: int, card_data: Dictionary, cause_player_id: int) -> Array:
	## The discard may happen on either player's turn, so "caused_by_opponent"
	## names who caused it (EBP04-046 Rodan): the discarding effect's
	## controller, `cause_player_id`; a player's own action (-1) matches
	## neither value.
	var entries: Array = []
	var ev := _live_event("on_discard_from_hand").for_master(player_id).caused_by(cause_player_id)
	for found_match in gate.matches(card_data, ev):
		var effect := get_effect(card_data)
		entries.append(_entry(player_id, card_data, found_match, effect.on_discard_from_hand.bind(found_match.ctx)))
	return entries




func trigger_hand_cards_discarded_batch(player_id: int, cards: Array, cause: CardMover.DiscardCause,
		cause_player_id: int) -> void:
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
		entries.append_array(_collect_discard_from_hand_entries(player_id, card, cause_player_id))
		entries.append_array(_collect_hand_card_discarded_entries(player_id, card, cause_player_id))
	check_timing.submit(entries)




func _collect_discarded_for_invasion_entries(player_id: int, card_data: Dictionary) -> Array:
	## The callback checks on_discarded_for_invasion and plays from discard if true.
	var entries: Array = []
	for found_match in gate.matches(card_data, _live_event("on_discarded_for_invasion").for_master(player_id)):
		entries.append(_entry(player_id, card_data, found_match,
				_resolve_discarded_for_invasion.bind(player_id, card_data, found_match.ctx)))
	return entries




func _resolve_discarded_for_invasion(player_id: int, card_data: Dictionary, ctx: EffectContext) -> void:
	var effect := get_effect(card_data)
	if effect and effect.on_discarded_for_invasion(ctx):
		await mover.play_from_discard(player_id, card_data)




func trigger_burst_discard(player_id: int, card_data: Dictionary) -> void:
	## Trigger on_burst_discard on the Burst monster being discarded at end of
	## turn — only a card with that ability resolves (and logs) one.
	var effect := get_effect(card_data)
	if effect and has_trigger(card_data, "on_burst_discard"):
		var ctx := _build_context(player_id, card_data)
		await check_timing.run_effect(player_id, card_data,
				_resolving_opponent(ctx, effect.on_burst_discard.bind(ctx)), "on_burst_discard")




func apply_rage_reset(player_id: int) -> int:
	## Called at start phase rage reset. Returns new rage value (0 by default).
	## Effects can intercept by returning a non-zero value from on_rage_reset.
	var ev := _live_event("on_rage_reset").for_master(player_id)
	var candidates: Array = []
	for card in _active_cards(player_id):
		for found_match in gate.matches(card, ev):
			candidates.append({"card": card, "effect": get_effect(card), "ctx": found_match.ctx,
					"once_per_turn_key": found_match.once_per_turn_key, "keywords": found_match.keywords})
	for entry in candidates:
		var eid := check_timing.open_ability_entry(player_id, entry.card, "on_rage_reset",
				CheckTiming.CAUSE_OPEN, -1, entry.keywords)
		check_timing.note_effect_resolving(player_id, entry.card)
		check_timing.note_ability_activated(player_id, entry.once_per_turn_key)
		var saved := check_timing.open_controller(player_id, entry.card)
		var result: int = await entry.effect.on_rage_reset(entry.ctx)
		check_timing.close_controller(saved)
		# A replacement that kept nothing and logged nothing did not apply
		# (its condition failed, EBP04-010): no ability resolution entry.
		check_timing.close_ability_entry(eid, result == 0)
		if result != 0:
			return result
	return 0




func trigger_rage_changed(player_id: int, old_rage: int, new_rage: int) -> void:
	## Rage abilities on every player's active cards (monster + zone tops —
	## stacked cards are inactive, 12.7.3 — + strategies) enter standby:
	## on_rage_changed on this player's, on_opponent_rage_changed on each
	## opponent's, clockwise from the player's left
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13), with this player
	## as their ctx.opponent. TriggerGate gates each (phase / own_turn /
	## direction and the rest).
	## A Rage increase of N is N increases (Q381: "each time 【Rage】
	## increases … resolve them one at a time"): an on_rage_changed
	## "increase" watcher gets one entry per point, each with its own
	## one-step span, sharing a copy_key so the order prompt lists the
	## ability once. Other watchers (EBP04-089 "place that many", the
	## on_opponent_rage_changed ones) get one entry with the whole span
	## (hunterdurbin/godzilla-sim-issue-tracker#29 row 2); TriggerMatch.per_step
	## says which. A "once per
	## turn" increase watcher ("once_per_turn", EBP05-013:
	## "If <Rage> increases by 2 or more at once, you still only send 2
	## cards") gets one entry for the whole increase, and none once it has
	## activated this turn.
	var entries: Array = []
	for card in _active_cards(player_id):
		entries.append_array(_collect_rage_entries(player_id, card, "on_rage_changed", old_rage, new_rage))
	for opponent in game_state.get_opponents(player_id):
		for card in _active_cards(opponent.player_id):
			entries.append_array(_collect_rage_entries(opponent.player_id, card, "on_opponent_rage_changed",
					old_rage, new_rage, player_id))
	check_timing.submit(entries)


func _collect_rage_entries(watcher_id: int, card: Dictionary, method: String, old_rage: int, new_rage: int,
		changed_id: int = -1) -> Array:
	## `changed_id`: whose Rage changed, for an opponent watcher (its
	## ctx.opponent, TriggerEvent.against); -1 for the player's own.
	var entries: Array = []
	var found := gate.matches(card, _live_event(method).for_master(watcher_id).rage(old_rage, new_rage)
			.against(changed_id))
	if found.is_empty():
		return entries
	var hook := Callable(get_effect(card), method)
	for found_match in found:
		if not found_match.per_step:
			entries.append(_entry(watcher_id, card, found_match, hook.bind(found_match.ctx, old_rage, new_rage)))
			continue
		var copy_key := TriggerGate.ability_key(card, method, found_match.ability)
		for step in range(old_rage, new_rage):
			var entry := _entry(watcher_id, card, found_match, hook.bind(found_match.ctx, step, step + 1))
			entry.copy_key = copy_key
			entries.append(entry)
	return entries




func trigger_cards_drawn(player_id: int, count: int, source_card: Dictionary) -> void:
	## `player_id` drew `count` cards with the effect of `source_card`
	## (CardMover.draw_cards): the on_opponent_draw abilities on each
	## opponent's active cards (3.2.3.1), clockwise from the drawer's left
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13), enter standby,
	## one entry per draw, with the drawer as their ctx.opponent. Their
	## "source_card_type" / "zone" keys are the trigger condition, checked
	## now (TriggerGate), not when the ability resolves.
	var entries: Array = []
	for watcher in game_state.get_opponents(player_id):
		var ev := _live_event("on_opponent_draw").for_master(watcher.player_id).about(source_card) \
				.against(player_id)
		entries.append_array(_collect(ev, _active_cards(watcher.player_id), [count, source_card]))
	check_timing.submit(entries)




func trigger_monster_advance(player_id: int, from_zone: int, to_zone: int) -> void:
	## "Whenever your monster advances" abilities on this player's active
	## cards enter standby (one step of an advance, from_zone → to_zone).
	check_timing.submit(_collect_monster_advance_entries(player_id, from_zone, to_zone))




func _collect_monster_advance_entries(player_id: int, from_zone: int, to_zone: int) -> Array:
	return _collect(_live_event("on_monster_advance").for_master(player_id), _active_cards(player_id),
			[from_zone, to_zone])


func trigger_monster_reached_zone(player_id: int, zone: int) -> void:
	## "When this card reaches zone X" abilities on this player's active cards
	## enter standby: their monster arrived in `zone` (1-8) by a move, a step
	## of an advance or a move straight there. Their "reached_zone" key is the
	## trigger condition, checked now (TriggerGate).
	var ev := _live_event("on_monster_reached_zone").for_master(player_id).at_zone(zone - 1)
	check_timing.submit(_collect(ev, _active_cards(player_id), [zone]))


func trigger_phase_start(phase: CardEnums.GamePhase) -> void:
	## Trigger phase start on all active cards for every player.
	## Per 10.4.3.2-10.4.3.3: turn player's abilities resolve first
	## (clockwise from them at All Together: CheckTiming).
	var entries: Array = []
	for player_id in range(game_state.seat_count()):
		entries.append_array(_collect_phase_entries(player_id, phase, true))
	check_timing.submit(entries)




func trigger_phase_end(phase: CardEnums.GamePhase) -> void:
	## Trigger phase end on all active cards for every player.
	## Per 10.4.3.2-10.4.3.3: turn player's abilities resolve first
	## (clockwise from them at All Together: CheckTiming).
	var entries: Array = []
	for player_id in range(game_state.seat_count()):
		entries.append_array(_collect_phase_entries(player_id, phase, false))
	check_timing.submit(entries)




func _collect_phase_entries(player_id: int, phase: CardEnums.GamePhase, is_start: bool) -> Array:
	## Standby entries for the phase-start / phase-end abilities on a
	## player's active cards (monster, zone tops, strategies). The event's
	## phase is the one starting or ending.
	var method_name: String = "on_phase_start" if is_start else "on_phase_end"
	var ev := _live_event(method_name).for_master(player_id).in_phase(phase)
	return _collect(ev, _active_cards(player_id), [phase])




func _resolve_discard_play(player_id: int, card_data: Dictionary, is_optional: bool) -> void:
	## Play a card from discard via on-monster-played trigger. For optional
	## ('may play') effects, route through play_from_discard_or_skip so the
	## prompt is the standard "Play <card> from discard to a zone (or skip)"
	## zone-picker rather than a Yes/No choice. Mandatory plays use
	## play_from_discard directly (auto-picks zone, no skip).
	## The play's own settle (EnterZone.enter, Source.DISCARD) reports it to
	## the "when played" watchers: one play meets their condition once
	## (10.6.2), so nothing is reported here.
	if is_optional:
		await mover.play_from_discard_or_skip(
			player_id, card_data, PromptText.of("STR_EFF_PLACE_DISCARD_FMT", [PromptText.card(card_data)]))
	else:
		await mover.play_from_discard(player_id, card_data)




func trigger_monster_played(player_id: int, old_monster: Dictionary, new_monster: Dictionary, discard_snapshot: Array = []) -> void:
	## Trigger on_monster_played on all active cards for this player.
	## Collects all applicable effects and submits them to standby (they
	## resolve at the next check timing).
	## `discard_snapshot` should be the discard pile captured BEFORE the new
	## monster's on_enter ran — cards milled into discard during enter (e.g.
	## EBP02-048 King Ghidorah 1991's mill 3) shouldn't qualify for
	## can_play_from_discard_on_monster_played because they weren't there to
	## "see" the monster get played. Empty array = use the current pile.
	var player := game_state.players[player_id]
	# Battle cards in zones (top card only), each copy once, then strategies.
	var watchers: Array[Dictionary] = []
	var seen_ids: Array[String] = []
	for zone_card in _zone_tops(player):
		var card_id: String = zone_card.get("id", "")
		if card_id not in seen_ids:
			seen_ids.append(card_id)
			watchers.append(zone_card)
	watchers.append_array(_strategies(player))
	check_timing.submit(_collect(_live_event("on_monster_played").for_master(player_id), watchers,
			[old_monster, new_monster]))

	# Check discard pile for cards that can play from discard on monster played.
	# Use the pre-enter snapshot when provided so newly-milled cards don't
	# retroactively qualify. Filter to cards that are still in the live discard
	# (so something an effect already removed doesn't try to play).
	var pool: Array = discard_snapshot if not discard_snapshot.is_empty() else player.discard_pile.duplicate()
	var discard_entries: Array = []
	var discard_ev := _live_event("can_play_from_discard_on_monster_played").for_master(player_id)
	for discard_card in pool:
		if not discard_card in player.discard_pile:
			continue
		for found_match in gate.matches(discard_card, discard_ev):
			var de := get_effect(discard_card)
			if de.can_play_from_discard_on_monster_played(found_match.ctx):
				var optional: bool = de.is_discard_play_optional()
				discard_entries.append(_entry(player_id, discard_card, found_match,
						_resolve_discard_play.bind(player_id, discard_card, optional)))

	check_timing.submit(discard_entries)




func trigger_battle_card_played(player_id: int, card_data: Dictionary, zone_index: int, played_from_deck: bool = false) -> void:
	## Trigger on_battle_card_played on all active cards from both players.
	## played_from_deck: true when the card was played directly from the deck (e.g. via a deck-dig effect).
	## Both sides are checked so opponent-watching effects (e.g. EBP04-028 Gigan) fire correctly.
	check_timing.submit(_collect_battle_card_played_entries(player_id, card_data, zone_index, played_from_deck))


func _collect_battle_card_played_entries(player_id: int, card_data: Dictionary, zone_index: int, played_from_deck: bool = false) -> Array:
	## The "when a battle card is played" watchers' entries (see
	## trigger_battle_card_played), without submitting them: the player's
	## monster, strategies (e.g. EBP02-073 Bloody Chainsaw — <Your Turn>) and
	## zone tops but the played card, then each opponent's monster (e.g.
	## EBP04-028 Gigan — <Opponent's Turn>), strategies and zone tops,
	## clockwise from the player's left, with the player as their
	## ctx.opponent (hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	## "played_by_opponent" (who played it) and "played_from_deck" gate them;
	## use it for "your opponent plays..." wording instead of own_turn, since
	## opponents can play cards on your turn via effects.
	var player := game_state.players[player_id]
	var args: Array = [zone_index, played_from_deck]
	var own: Array[Dictionary] = [player.current_monster]
	own.append_array(_strategies(player))
	own.append_array(_zone_tops(player, card_data.get("id", "")))
	var entries := _collect(_battle_card_played_event(player_id, player_id, card_data, played_from_deck), own, args)
	for opponent in game_state.get_opponents(player_id):
		var theirs: Array[Dictionary] = [opponent.current_monster]
		theirs.append_array(_strategies(opponent))
		theirs.append_array(_zone_tops(opponent))
		entries.append_array(_collect(_battle_card_played_event(opponent.player_id, player_id, card_data,
				played_from_deck).against(player_id), theirs, args))
	return entries


func _battle_card_played_event(watcher_id: int, played_player_id: int, card_data: Dictionary,
		played_from_deck: bool) -> TriggerEvent:
	return _live_event("on_battle_card_played").for_master(watcher_id).by_player(played_player_id) \
			.about(card_data).from_deck(played_from_deck)




func trigger_hand_card_discarded(player_id: int, card_data: Dictionary) -> void:
	## Trigger on ALL active cards when a card is discarded from the owner's hand.
	## Collects all applicable effects and submits them to standby (they
	## resolve at the next check timing). Test seam for the watchers: the
	## engine discards through CardMover.discard_from_hand.
	check_timing.submit(_collect_hand_card_discarded_entries(player_id, card_data, check_timing.effect_controller_id))




func _collect_hand_card_discarded_entries(player_id: int, card_data: Dictionary, cause_player_id: int) -> Array:
	## The player's monster, zone tops and strategies watching the discard:
	## "card_type" is the discarded card's, "caused_by_opponent" whose effect
	## discarded it (`cause_player_id`, -1 for none).
	var ev := _live_event("on_hand_card_discarded").for_master(player_id).about(card_data) \
			.caused_by(cause_player_id)
	return _collect(ev, _active_cards(player_id), [card_data])




func trigger_counter_success(counterer_player_id: int, countered_player_id: int) -> void:
	## Trigger when a counter succeeds (CP >= threat). Collects:
	##   - on_counter_success on all active cards for the counterer (the player whose
	##     CP overcame the opponent's threat — i.e. the turn player in this game)
	##   - on_self_countered on the countered player's monster card (the one whose
	##     monster retreats and ranks up — the opponent in this game)
	## Resolves with rule action checks between each ability.
	# Counterer side — "When you successfully counter your opponent's monster" cards
	var entries := _collect(_live_event("on_counter_success").for_master(counterer_player_id),
			_active_cards(counterer_player_id))
	# Countered side — only the monster card itself gets "countered" (battle cards aren't)
	entries.append_array(_collect(_live_event("on_self_countered").for_master(countered_player_id),
			[game_state.players[countered_player_id].current_monster]))
	check_timing.submit(entries)




func _collect_strategy_discarded_entries(player_id: int, strategy_card: Dictionary) -> Array:
	## The discarded card itself first — it reacts to its own discard, already
	## in the discard pile; it still resolves (10.6.7) — then the player's
	## monster, zone tops and the other strategies.
	var player := game_state.players[player_id]
	var watchers: Array[Dictionary] = [strategy_card, player.current_monster]
	watchers.append_array(_zone_tops(player))
	watchers.append_array(_strategies(player, strategy_card.get("id", "")))
	return _collect(_live_event("on_strategy_discarded").for_master(player_id), watchers, [strategy_card])




func trigger_strategy_area_left(player_id: int, strategy_card: Dictionary) -> void:
	## The strategy card left the strategy card area (any way: discarded,
	## intercepted, put under a battle card): its own on_strategy_area_left
	## enters standby (10.6.7: it resolves though the card changed areas).
	check_timing.submit(_collect_strategy_area_left_entries(player_id, strategy_card))


func _collect_strategy_area_left_entries(player_id: int, strategy_card: Dictionary) -> Array:
	return _collect(_live_event("on_strategy_area_left").for_master(player_id), [strategy_card])


func trigger_strategy_discarded(player_id: int, strategy_card: Dictionary) -> void:
	## Trigger on the discarded card itself + ALL active cards when a strategy
	## is sent from strategy zone to discard. Collects all applicable effects
	## and submits them to standby (they resolve at the next check timing).
	check_timing.submit(_collect_strategy_discarded_entries(player_id, strategy_card))




func trigger_invasion_observed(invading_player_id: int, from_zone: int, to_zone: int) -> void:
	## Trigger on ALL active cards for EVERY player when a monster invades.
	## Per 10.4.3.2-10.4.3.3: turn player's abilities resolve first.
	check_timing.submit(_collect_invasion_observed_entries(invading_player_id, from_zone, to_zone))




func _collect_invasion_observed_entries(invading_player_id: int, from_zone: int, to_zone: int) -> Array:
	var entries: Array = []
	for pid in range(game_state.seat_count()):
		entries.append_array(_collect(_live_event("on_invasion_observed").for_master(pid)
				.by_player(invading_player_id), _active_cards(pid),
				[invading_player_id, from_zone, to_zone]))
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
	var entries: Array = []
	for found_match in gate.matches(leaving_card, _live_event("on_leave_play").for_master(player_id)):
		var effect := get_effect(leaving_card)
		entries.append(_entry(player_id, leaving_card, found_match, effect.on_leave_play.bind(found_match.ctx, zone_index),
				effect.area_change_still_applies.bind(found_match.ctx)))
	return entries




func trigger_zone_changed(player_id: int, moved_card: Dictionary, from_zone: int, to_zone: int) -> void:
	## A card moved between zones while staying in play — an area-changing
	## trigger (10.6.4). Enters standby like trigger_leave_play.
	check_timing.submit(_collect_zone_changed_entries(player_id, moved_card, from_zone, to_zone))


func _collect_zone_changed_entries(player_id: int, moved_card: Dictionary, from_zone: int, to_zone: int) -> Array:
	var entries: Array = []
	for found_match in gate.matches(moved_card, _live_event("on_zone_changed").for_master(player_id)):
		var effect := get_effect(moved_card)
		entries.append(_entry(player_id, moved_card, found_match,
				effect.on_zone_changed.bind(found_match.ctx, from_zone, to_zone),
				effect.area_change_still_applies.bind(found_match.ctx)))
	return entries




func trigger_all_monster_enter_abilities(player_id: int) -> void:
	## Re-trigger the on_enter ability of the topmost monster card. Used by EBP04-041 (The New Gotengo).
	var player := game_state.players[player_id]
	if player.current_monster.is_empty():
		return
	# Pass the card's own marks back so the re-trigger keeps the original
	# entry's play mode instead of stamping a fresh "played from hand" entry.
	# Its own play does not set it off (by_play = false): it is showcased.
	trigger_enter(player_id, player.current_monster,
		player.current_monster.get("played_from_effect", false),
		player.current_monster.get("played_through_evolution", false), false)




func trigger_zone_card_destroyed(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> void:
	## "Whenever a battle card is <Destroy>ed" watchers on every side — the
	## destroyed card's owner (ally) first, then each opponent — enter standby.
	check_timing.submit(_collect_ally_zone_card_destroyed_entries(player_id, destroyed_card, zone_idx))
	check_timing.submit(_collect_opponent_zone_card_destroyed_entries(player_id, destroyed_card, zone_idx))




func _collect_ally_zone_card_destroyed_entries(player_id: int, destroyed_card: Dictionary, zone_idx: int) -> Array:
	## Standby entries for on_ally_zone_card_destroyed: the destroyed card's
	## owner's other zone tops ("column": "monster" — the destroyed zone is in
	## their monster's column).
	var ev := _live_event("on_ally_zone_card_destroyed").for_master(player_id).at_zone(zone_idx)
	return _collect(ev, _zone_tops(game_state.players[player_id], destroyed_card.get("id", "")),
			[destroyed_card, zone_idx])




func _collect_opponent_zone_card_destroyed_entries(destroyed_player_id: int, destroyed_card: Dictionary, zone_idx: int) -> Array:
	## Standby entries for on_opponent_zone_card_destroyed: each opponent's
	## monster and zone tops, clockwise from the destroyed card's owner's
	## left (hunterdurbin/godzilla-sim-issue-tracker#211 row 13), with that
	## owner as their ctx.opponent ("column": "monster" — across the board
	## from their monster's column: the column the watcher shares with that
	## owner, pairwise by hunterdurbin/godzilla-sim-issue-tracker#211 row 9).
	var entries: Array = []
	for watcher in game_state.get_opponents(destroyed_player_id):
		var watchers: Array[Dictionary] = [watcher.current_monster]
		watchers.append_array(_zone_tops(watcher))
		var ev := _live_event("on_opponent_zone_card_destroyed").for_master(watcher.player_id) \
				.at_zone(zone_idx).against(destroyed_player_id)
		entries.append_array(_collect(ev, watchers, [destroyed_card, zone_idx]))
	return entries




func _collect_card_returned_from_discard_entries(returning_player_id: int, card: Dictionary) -> Array:
	## Standby entries for on_card_returned_from_discard on EVERY player's zone
	## tops: "returned_by_opponent" names who returned it.
	var entries: Array = []
	for pid in range(game_state.seat_count()):
		var ev := _live_event("on_card_returned_from_discard").for_master(pid).by_player(returning_player_id)
		entries.append_array(_collect(ev, _zone_tops(game_state.players[pid]), [card]))
	return entries




func trigger_card_returned_from_discard(returning_player_id: int, card: Dictionary) -> void:
	## Fire on_card_returned_from_discard triggers when a player returns a card from discard to hand.
	var entries := _collect_card_returned_from_discard_entries(returning_player_id, card)
	check_timing.submit(entries)
