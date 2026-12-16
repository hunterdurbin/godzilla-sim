class_name EnterZone
extends EffectModule

## The one "card enters a zone" operation (GLOSSARY: Play, Appear, Evolve).
## Every engine path that puts a battle card or token into a zone runs
## `enter(...)`: the main-phase Play action, the effect plays from hand /
## deck / discard, tokens and Evolution. All of them are one act in the
## Japanese rules, 出現 (5.11 "play", 5.11.4 "play a token", 5.17.1 Evolve
## "重ねて出現させます"); the English text's play / appear split is a
## translation artifact (comprehensive_rules/rules-ja.txt). (A card moving between zones
## stays in play, so it is a Move — `move_stack` / `move_under` — not an
## entry; a card leaving the zones is LeaveZone's.) `enter` owns, in
## this order:
##   1. rule legality (`is_rule_legal`) — refuse the zone and report "not
##      played"; the card stays in (or, for the deck, returns to) its area;
##   2. taking the card out of its area (hand / discard);
##   3. stack-on-play, or Overload of the old stack through the destroy
##      module (placement-time, ADR 0001);
##   4. placement and its signals / log line (the Play action announced
##      its entry before step 2, and an effect play onto a stack logs its
##      line before step 3, so the Overload nests under it:
##      CauseScope.announce_action, _overload_logging_play_first);
##   5. collecting the overloaded stack's leave-play entries, the card's
##      <Enter> entry and the "when played" watchers' entries, then
##      submitting them to CheckTiming together, so they share one pool.
##
## The invading monster and the strategy zones have their own plays:
## `play_monster` (the Play action, an effect play from the monster deck,
## the counter rank-up) and `play_strategy` (the Activate action, effect
## plays). They own placement, the signal, the log line and the standby
## entries the same way; their legality is RulesEngine's or the effect's.
##
## Legality is split: RULE legality lives here; COST legality (rank vs the
## opponent's monster zone + modifiers) stays in RulesEngine, which asks
## this class for rule legality. See "Rule legality" below for the checks,
## and `_fires_played` for which plays fire the "when played" watchers.

## Where the entering card comes from.
enum Source {
	HAND,        ## the Play action, or an effect playing it from the hand
	DECK,        ## an effect playing it from the deck (the caller took it out)
	DISCARD,     ## an effect playing it from the discard pile
	TOKEN,       ## an effect putting a token into existence
	EVOLUTION,   ## Evolve: played from the deck on top of the zone's battle card (5.17)
	UNDER_STRATEGY,  ## a stack placed under a strategy card, played back still stacked (EBP05-058; `enter_stack`)
}

## Where a monster card played as the new invading monster comes from.
enum MonsterSource {
	HAND,          ## the Play Monster action (normal, Burst or alternate cost)
	MONSTER_DECK,  ## an effect play (EBP03-074) or the counter rank-up (5.15.1.2)
}

# --- Rule legality ---
#
# Every entry, Evolve included, is a play (出現), so every source shares one
# rule set. A zone (0-7) is rule-legal unless it is:
#   - the master's monster zone (5.11.1.1);
#   - a zone an opponent blocks (at All Together every opponent's:
#     hunterdurbin/godzilla-sim-issue-tracker#211 row 13) — EBP02-055 "相手は…交戦カードを出現させる
#     ことができない"; Q270: "この効果は【進化】などのカードの効果による出現も
#     「できない」のですか？ A: はい、そうです。";
#   - for the Play action only (by_effect = false), outside the card's
#     required zones (an effect names its own zone).


static func rule_legal_zones(q: EffectQueries, player: PlayerState, opponent: PlayerState,
		card: Dictionary, by_effect: bool = true) -> Array[int]:
	## The zones (0-7) `card` may enter by rule. An empty `card` asks for
	## "any card": the card's required zones are not applied. At an All
	## Together table every opponent's blocks apply, whichever `opponent`
	## the caller named.
	var blocked: Array[int] = []
	for blocker in _blocking_opponents(q, player, opponent):
		for zone_idx in q.get_opponent_blocked_zones(blocker.player_id, player.player_id):
			if zone_idx not in blocked:
				blocked.append(zone_idx)
	var required: Array[int] = []
	if not by_effect and not card.is_empty():
		required = q.get_card_required_play_zones(player.player_id, card)
	var legal: Array[int] = []
	for zone_idx in range(8):
		if zone_idx == player.monster_zone - 1:
			continue
		if zone_idx in blocked:
			continue
		if not required.is_empty() and zone_idx not in required:
			continue
		legal.append(zone_idx)
	return legal


static func _blocking_opponents(q: EffectQueries, player: PlayerState, opponent: PlayerState) -> Array[PlayerState]:
	## The players whose zone blocks rule_legal_zones reads: every opponent of
	## `player` at an All Together table
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13), else `opponent`.
	if q != null and q.game_state != null and q.game_state.is_all_together():
		return q.game_state.get_opponents(player.player_id)
	return [opponent] as Array[PlayerState]


static func is_rule_legal(q: EffectQueries, player: PlayerState, opponent: PlayerState,
		card: Dictionary, zone_idx: int, by_effect: bool = true) -> bool:
	## Whether `card` may enter `zone_idx` by rule (cost legality is
	## RulesEngine's). Pure: reads state through `q`.
	return zone_idx in rule_legal_zones(q, player, opponent, card, by_effect)


static func can_play_monster_on_top(player: PlayerState, q: EffectQueries = null) -> bool:
	## Whether any monster card may be played on top of `player`'s invading
	## monster (5.11.2) — the Play action (normal, Burst, alternate cost),
	## an effect play and the counter rank-up alike. False while the topmost
	## monster card is an <Overlord> (EBP05-005, EBP05-019), at any rank:
	## <Overlord> means "you cannot play monster cards" (12.11.2), and
	## 12.11.3 "If another monster would be stacked on top of an invading
	## monster with Overlord, it is not stacked, and the monster that would
	## have been stacked remains in its original area." So a player whose
	## topmost monster card is an Overlord can never rank up. Being countered
	## then loses the game: 1.2.1.2 "A player who is unable to play a new
	## monster card when their monster card is countered (5.15.1.2.1) loses
	## the game." (the reading decided in
	## hunterdurbin/godzilla-sim-issue-tracker#52 row 3; 12.11.3 alone does
	## not say whether the countered player loses).
	## <Overlord> is effect text, so an Overlord that has lost its abilities
	## (EffectQueries.has_abilities, `q`) no longer blocks
	## (hunterdurbin/godzilla-sim-issue-tracker#65 row 12) — this matters on
	## the opponent's turn, where the rank-up happens. Without `q` (a bot
	## hint holding no queries) only the template flag is read.
	if not CardUtils.is_overlord(player.current_monster):
		return true
	return q != null and not q.has_abilities(player.current_monster)


func can_enter(player_id: int, card: Dictionary, zone_idx: int, by_effect: bool = true) -> bool:
	## `is_rule_legal` for `player_id` on the live state.
	return is_rule_legal(queries, game_state.players[player_id],
			game_state.players[game_state.previous_player(player_id)], card, zone_idx, by_effect)


func legal_zones(player_id: int, card: Dictionary, by_effect: bool = true) -> Array[int]:
	## `rule_legal_zones` for `player_id` on the live state.
	return rule_legal_zones(queries, game_state.players[player_id],
			game_state.players[game_state.previous_player(player_id)], card, by_effect)


func enter(player_id: int, card: Dictionary, zone_idx: int, source: Source,
		by_effect: bool = true, stack_on_top: bool = false) -> bool:
	## `card` enters `zone_idx` of `player_id`'s field from `source`.
	## by_effect: false only for the main-phase Play action, whose legality
	##   RulesEngine decided when it offered the action (cost + rule), and
	##   whose caller already took the card out of the hand to pay its cost.
	## stack_on_top: "play it on top of" (Source.DECK): keep the old stack.
	## Where the card must be: HAND / DISCARD — still in that area, or
	## already taken out by the caller; DECK — already taken out; TOKEN /
	## EVOLUTION — a card in no area.
	## Never prompts. Overload runs the destroy module, so replacement
	## effects (on_would_be_destroyed) apply at once; everything else it
	## triggers only enters standby (CheckTiming.submit).
	## Signals: the destroy module's own on Overload; card_evolved (Evolve);
	## GameEvents.card_flight (CardFlight.CAUSE_PLAY_BATTLE, from `source`'s
	## area — a token from nowhere — to the zone);
	## GameEvents.battle_card_played (the Play action); GameEvents.passive_applied
	## (hosts_play_on_top) when the zone's card hosts it on top; one
	## log_message (the Play action's line, an effect play's from any area,
	## or Evolve's).
	## Returns false when the zone is rule-illegal for the source: nothing
	## enters, the card stays in its area (a deck or Evolve card goes back
	## on the deck bottom).
	var player := game_state.players[player_id]
	if by_effect and not can_enter(player_id, card, zone_idx):
		h.mover.take_origin(card)  # back where it was taken from: no flight
		if (source == Source.DECK or source == Source.EVOLUTION) and not player.main_deck.has(card):
			player.put_on_deck_bottom(card)
		return false

	_take_from_area(player, card, source)

	var play_logged := false
	if not _stacks_on_entry(player, card, zone_idx, source, stack_on_top):
		play_logged = _overload_logging_play_first(player, card, zone_idx, source, by_effect)

	if source == Source.EVOLUTION:
		_announce_evolution(player, card, zone_idx, by_effect)
	player.push_zone_card(zone_idx, card)
	h.mover.take_origin(card)  # it flies from `source`, never from a noted take
	CardFlight.emit(events, [card], _origin(player_id, source),
			LogPlace.location(player_id, LogPlace.AREA_ZONE, zone_idx), CardFlight.CAUSE_PLAY_BATTLE)
	if not by_effect and events != null:
		events.battle_card_played.emit(player_id, card, zone_idx)
	if not play_logged:
		_log_entry(player_id, card, zone_idx, source, by_effect)

	# One play's leave-play, <Enter> and "when played" abilities share a pool.
	dispatcher.trigger_enter(player_id, card, by_effect, source == Source.EVOLUTION)
	if _fires_played(card, source):
		dispatcher.trigger_battle_card_played(
				player_id, card, zone_idx, source == Source.DECK or source == Source.EVOLUTION)
	# The zone-write hook (CheckTiming.crush_now). Rule legality keeps an
	# entry out of the monster's zone (5.11.1.1), so this never crushes today.
	check_timing.crush_now(player_id)
	return true


func enter_stack(player_id: int, stack: Array, zone_idx: int, strategy_idx: int = -1) -> bool:
	## A battle-card stack placed under a strategy card (top first) is played
	## into `zone_idx`, keeping it stacked ("play each battle card underneath
	## it, keeping them stacked", EBP05-058;
	## hunterdurbin/godzilla-sim-issue-tracker#65 row 4). An effect play of
	## the top card: rule legality applies (the monster's zone, a zone the
	## opponent blocks — Q270: "Q: Does this effect also prevent cards from
	## being played via effects such as 【Evolution】? A: Yes, it does."), rank
	## does not; the zone's old stack is overloaded, unless the top card
	## stacks on play (Godzilla Jr. on Little Godzilla, as `enter`), when
	## the whole stack goes on top of it; the top card's <Enter> and the
	## "when played" watchers enter standby. The caller has taken the stack out of
	## PlayerState.stacks_under_strategy. Never prompts.
	## Signals: the destroy module's own on Overload; GameEvents.card_flight
	## (CAUSE_PLAY_BATTLE, the top card, strategy zone `strategy_idx` → zone:
	## the zone of the strategy card it was under, -1 for the whole strategy
	## area when that card has left it; hunterdurbin/godzilla-sim#373
	## review); one log_message.
	## Returns false (nothing enters) for a rule-illegal zone or an empty stack.
	if stack.is_empty() or not can_enter(player_id, stack[0], zone_idx):
		return false
	var player := game_state.players[player_id]
	var top: Dictionary = stack[0]
	var play_logged := false
	if not (player.zone_has_cards(zone_idx) and queries.should_stack_on_play(player_id, top, zone_idx)):
		play_logged = _overload_logging_play_first(player, top, zone_idx, Source.UNDER_STRATEGY, true)
	for i in range(stack.size() - 1, -1, -1):
		player.push_zone_card(zone_idx, stack[i])
	CardFlight.emit(events, [top], LogPlace.location(player_id, LogPlace.AREA_STRATEGY, strategy_idx),
			LogPlace.location(player_id, LogPlace.AREA_ZONE, zone_idx), CardFlight.CAUSE_PLAY_BATTLE)
	if not play_logged:
		_log_entry(player_id, top, zone_idx, Source.UNDER_STRATEGY, true)
	dispatcher.trigger_enter(player_id, top, true)
	if _fires_played(top, Source.UNDER_STRATEGY):
		dispatcher.trigger_battle_card_played(player_id, top, zone_idx, false)
	check_timing.crush_now(player_id)  # zone-write hook; legality keeps it a no-op
	return true


func play_monster(player_id: int, card: Dictionary, source: MonsterSource) -> bool:
	## `card` becomes `player_id`'s new invading monster (5.11.2): every
	## monster play — the Play action, an effect play from the monster deck
	## and the counter rank-up (Q288: "You can no longer play a monster
	## card, so your opponent wins by Counter Victory.") — runs this, so each
	## fires the card's <Enter> and the "when your monster card is played"
	## watchers (hunterdurbin/godzilla-sim-issue-tracker#35 rows 14, 16).
	## Owns taking the card out of its area, pushing the old monster under
	## it, setting the current monster, GameEvents.card_flight
	## (CAUSE_PLAY_MONSTER, hand or monster deck → the invading monster),
	## GameEvents.monster_played, the log
	## line (the Play action's, or monster_deck_played) and the standby entries. The caller owns the rest
	## of the Play action — the once-per-turn flag, the +1 Rage (raised
	## after this call through RageMover, 8.5.1.1, so this log line shows
	## the Rage before it and RageMover's line follows), Burst detection (set
	## before this call, so the log line names the Burst rank) and the
	## alternate cost. A monster play never clears Burst state: the Burst
	## card is discarded at the end phase wherever it is (12.5.2.1). Never
	## prompts.
	## Returns false, with nothing played and nothing taken out of an area,
	## when no monster card may be played on top of the invading monster
	## (`can_play_monster_on_top`: an <Overlord>). A play on an Overlord that
	## lost its abilities notes the remover (GameEvents.passive_applied
	## lose_abilities). The Play action checks
	## first (its card is already out of the hand here) and the rank-up has
	## no candidates then, so this refuses effect plays (EBP03-074).
	var player := game_state.players[player_id]
	if not can_play_monster_on_top(player, queries):
		return false
	var old_monster: Dictionary = player.current_monster
	if CardUtils.is_overlord(old_monster):
		# Played on an <Overlord> that lost its abilities
		# (hunterdurbin/godzilla-sim-issue-tracker#65 row 12).
		var remover := queries.ability_remover(old_monster)
		if not remover.is_empty():
			check_timing.note_passive_applied(int(remover["owner"]), remover["card"],
					GameEvents.PASSIVE_LOSE_ABILITIES)
	if source == MonsterSource.MONSTER_DECK:
		player.remove_from_monster_deck(card)
	else:
		_take_from_area(player, card, Source.HAND)
	if not old_monster.is_empty():
		player.push_under_monster(old_monster)
	player.set_current_monster(card)
	h.mover.take_origin(card)
	CardFlight.emit(events, [card], LogPlace.location(player_id, LogPlace.AREA_MONSTER_DECK
			if source == MonsterSource.MONSTER_DECK else LogPlace.AREA_HAND),
			LogPlace.location(player_id, LogPlace.AREA_MONSTER), CardFlight.CAUSE_PLAY_MONSTER)
	if events != null:
		events.monster_played.emit(player_id, old_monster, card)
	if source == MonsterSource.HAND:
		_log_monster_play(player, card)
	else:
		h.log_message.emit(GameLog.monster_deck_played(player_id, card.get("id", "")))
	# Snapshot the discard pile before <Enter> runs, so cards milled during
	# it don't retroactively qualify for can_play_from_discard_on_monster_played
	# (e.g. EBP02-048 milling EBP03-063 into the discard pile).
	var discard_snapshot: Array = player.discard_pile.duplicate()
	dispatcher.trigger_enter(player_id, card, source == MonsterSource.MONSTER_DECK)
	dispatcher.trigger_monster_played(player_id, old_monster, card, discard_snapshot)
	return true


func _log_monster_play(player: PlayerState, card: Dictionary) -> void:
	## The Play action's log line: a Burst play names its Burst rank. Not
	## emitted when the action announced its entry and it is out already
	## (CauseScope.action_line_due).
	if not h.log_scope.action_line_due():
		return
	if player.burst_monster == card:
		var burst_effect := get_effect(card)
		var burst_rank: int = burst_effect.get_burst_rank() if burst_effect else -1
		h.log_message.emit(GameLog.burst_played(player.player_id, card.get("id", ""), burst_rank, player.rage))
	else:
		h.log_message.emit(GameLog.played_monster(player.player_id, card.get("id", ""), player.rage))


func play_strategy(player_id: int, card: Dictionary, source: Source, by_effect: bool = true,
		zone_idx: int = -1) -> int:
	## `card` is played into `player_id`'s strategy zone `zone_idx` (the
	## first empty one when -1), from `source` (HAND / DECK / DISCARD) —
	## the Activate action (by_effect = false) or an effect playing it,
	## regardless of rank (8.3.1 restricts only the Activate action)
	## (hunterdurbin/godzilla-sim-issue-tracker#35 row 17).
	## Owns taking the card out of the hand / discard pile if it is still
	## there (deck cards: the caller), placing it with this turn's stamp (so
	## the 7.2.3 start-phase discard treats it as placed this turn),
	## GameEvents.card_flight (CAUSE_PLAY_STRATEGY, `source`'s area → the
	## strategy zone), GameEvents.strategy_card_played, the log line and its
	## <Enter> entry.
	## Never prompts. Returns the strategy zone index, or -1 (nothing moves)
	## when that zone is taken or there is no empty one.
	var player := game_state.players[player_id]
	var idx: int = zone_idx if zone_idx >= 0 else player.get_first_empty_strategy_zone_index()
	if idx < 0 or idx >= player.strategy_zones.size() or not player.strategy_zones[idx].is_empty():
		return -1
	_take_from_area(player, card, source)
	player.place_strategy(idx, card, game_state.turn_number)
	h.mover.take_origin(card)
	CardFlight.emit(events, [card], _origin(player_id, source),
			LogPlace.location(player_id, LogPlace.AREA_STRATEGY, idx), CardFlight.CAUSE_PLAY_STRATEGY)
	if events != null:
		events.strategy_card_played.emit(player_id, card, idx)
	h.log_message.emit(GameLog.played_strategy(player_id, card.get("id", ""), CardUtils.is_base(card),
			by_effect))
	dispatcher.trigger_enter(player_id, card, by_effect)
	return idx


static func _origin(player_id: int, source: Source) -> Dictionary:
	## Where a play's flight leaves from (CardFlight): the area `source`
	## names. A token comes from nowhere ({}: it appears mid-board), and a
	## stack under a strategy card from the strategy area (`enter_stack`
	## names its zone).
	match source:
		Source.HAND:
			return LogPlace.location(player_id, LogPlace.AREA_HAND)
		Source.DECK, Source.EVOLUTION:
			return LogPlace.location(player_id, LogPlace.AREA_DECK)
		Source.DISCARD:
			return LogPlace.location(player_id, LogPlace.AREA_DISCARD)
		Source.UNDER_STRATEGY:
			return LogPlace.location(player_id, LogPlace.AREA_STRATEGY)
	return {}


func _take_from_area(player: PlayerState, card: Dictionary, source: Source) -> void:
	## Take the card out of the hand / discard pile if it is still there (the
	## Play action and a prompted discard play took it out already). Deck
	## cards are taken out by the caller (search / reveal); tokens and
	## Evolve's deck card have no area to leave here.
	if source != Source.HAND and source != Source.DISCARD:
		return
	var area: Array = player.hand if source == Source.HAND else player.discard_pile
	var card_id: String = card.get("id", "")
	for i in range(area.size() - 1, -1, -1):
		if area[i].get("id", "") == card_id:
			if source == Source.HAND:
				player.remove_hand_card_at(i)
			else:
				player.remove_discard_card_at(i)
			return


func _stacks_on_entry(player: PlayerState, card: Dictionary, zone_idx: int, source: Source,
		stack_on_top: bool) -> bool:
	## Whether the card goes on top of the zone's stack instead of
	## overloading it: Evolve always, "play it on top of" effects, a
	## stack-on-play card (Godzilla Jr. on Little Godzilla), whether the Play
	## action or an effect plays it, and a play from the hand onto a battle
	## card that hosts it (EBP05-031 Baby Godzilla; noted, GameEvents.passive_applied).
	if source == Source.EVOLUTION or stack_on_top:
		return true
	if player.zone_has_cards(zone_idx):
		if source == Source.HAND and queries.is_play_on_top_hosted(player.player_id, card, zone_idx):
			check_timing.note_passive_applied(player.player_id, player.get_zone_top_card(zone_idx),
					GameEvents.PASSIVE_HOSTS_PLAY_ON_TOP)
			return true
		return queries.should_stack_on_play(player.player_id, card, zone_idx)
	return false


func _fires_played(card: Dictionary, source: Source) -> bool:
	## "Whenever … plays a battle card" (…が出現するたび) watchers: every
	## play — hand, deck, discard pile, Evolve, and battle tokens. Evolve
	## plays from the deck (Q176: "山札から…重ねて出現させる"), so it counts
	## as played from the deck for EBP04-028 / EBP04-072.
	match source:
		Source.HAND, Source.DECK, Source.DISCARD, Source.EVOLUTION, Source.UNDER_STRATEGY:
			return true
		Source.TOKEN:
			return card.get("card_type") == CardEnums.CardType.BATTLE
	return false


func _announce_evolution(player: PlayerState, card: Dictionary, zone_idx: int, by_effect: bool) -> void:
	## Evolve's log line and card_evolved signal, before the new card lands
	## on top. The early through-evolution mark (re-stamped with the <Enter>
	## entry) keeps the flag on the dict for the board's zone sync.
	var under := player.get_zone_top_card(zone_idx)
	h.log_message.emit(GameLog.evolution(player.player_id, zone_idx, under.get("evolution_rank", -1),
			under.get("id", ""), card.get("id", ""), _enter_triggers(player.player_id, card, by_effect)))
	h.card_evolved.emit(player.player_id, card, zone_idx)
	card["played_through_evolution"] = true


func _enter_triggers(player_id: int, card: Dictionary, by_effect: bool) -> bool:
	## Whether the entering card's <Enter> ability triggers, for its log line.
	## `player_id` names its master: an Evolve card is announced before it
	## lands, so no area holds it yet.
	var ev := _live_event("on_enter").for_master(player_id).from_effect(by_effect)
	return queries.ability_triggers(card, ev)


func played_battle_token(player_id: int, card: Dictionary, zone_idx: int) -> Dictionary:
	## The Play action's log token. Built before placement too, when the
	## action announces its entry (CauseScope.announce_action): whether the
	## <Enter> triggers is then read with no area holding the card, as for
	## Evolve.
	return GameLog.played_battle(player_id, card.get("id", ""), zone_idx, _enter_triggers(player_id, card, false))


func _log_entry(player_id: int, card: Dictionary, zone_idx: int, source: Source, by_effect: bool) -> void:
	## The play's log line, before its triggered abilities (causal order):
	## the Play action's, or an effect play's from any area (Evolve has its
	## own, _announce_evolution).
	if not by_effect:
		if h.log_scope.action_line_due():
			h.log_message.emit(GameLog.played_battle(player_id, card.get("id", ""), zone_idx,
					_enter_triggers(player_id, card, false)))
	elif source != Source.EVOLUTION:
		h.log_message.emit(GameLog.effect_played_card(player_id, _controller_source_id(), card.get("id", ""), zone_idx))


func _overload_logging_play_first(player: PlayerState, card: Dictionary, zone_idx: int, source: Source,
		by_effect: bool) -> bool:
	## Overload the zone's old stack before `card` lands (ADR 0001). An
	## effect play onto a stack first logs its own line (_log_entry), with
	## the Overload (or its "would be …" entry) and the abilities it
	## triggers under it, as the Play action's announced entry does
	## (CauseScope.announce_action;
	## hunterdurbin/godzilla-sim-issue-tracker#136;
	## hunterdurbin/godzilla-sim-issue-tracker#123 row 27). The line is
	## emitted while the card is in flight: LogPlaces lands it in the zone
	## (LANDS_IN_ZONE). Returns whether it logged the play's line (the
	## caller then skips it).
	if not by_effect or source == Source.EVOLUTION or not player.zone_has_cards(zone_idx):
		destruction.destroy(player, zone_idx, DestructionEngine.Cause.OVERLOAD)
		return false
	_log_entry(player.player_id, card, zone_idx, source, by_effect)
	var scope_eid := h.log_scope.push_last_entry()
	destruction.destroy(player, zone_idx, DestructionEngine.Cause.OVERLOAD)
	h.log_scope.pop_to_entry(scope_eid)
	return true


func move_stack(player_id: int, from_zone: int, to_zone: int) -> bool:
	## A zone's whole stack moves to another zone of the same field,
	## overloading the stack there (11.5) before the move — at placement,
	## not the check timing (ADR 0001, a known deviation). The moved card
	## stays in play, so it fires the area-changing on_zone_changed (EBP04-067 link), not
	## <Enter> or "when played", and no legality applies. A stack moved into
	## its monster's zone is crushed right away (11.3) — Crush is an
	## interrupt rule action (11.1.2.1) — and the abilities that triggers
	## enter standby. Never prompts.
	## Signals: the destroy module's on Overload; one card_flight (the whole
	## stack, CardFlight.CAUSE_MOVE); one log_message (zone_card_moved);
	## battle_card_crushed (GameEvents) on Crush.
	## Returns false (nothing moves) for an empty source, to_zone == from_zone
	## or a card that cannot be moved (EffectQueries.can_zone_card_move,
	## EBP05-044; noted and logged, CheckTiming.note_passive_stopped cannot_move).
	var player := game_state.players[player_id]
	if from_zone == to_zone or not player.zone_has_cards(from_zone):
		return false
	if not can_move_now(player_id, from_zone):
		return false
	destruction.destroy(player, to_zone, DestructionEngine.Cause.OVERLOAD)
	var moved_top: Dictionary = player.get_zone_top_card(from_zone)
	player.move_zone_stack(from_zone, to_zone)
	CardFlight.emit(events, player.get_zone_stack(to_zone), LogPlace.location(player_id, LogPlace.AREA_ZONE, from_zone),
			LogPlace.location(player_id, LogPlace.AREA_ZONE, to_zone), CardFlight.CAUSE_MOVE)
	h.log_message.emit(GameLog.zone_card_moved(player_id, moved_top.get("id", ""), from_zone, to_zone))
	dispatcher.trigger_zone_changed(player.player_id, moved_top, from_zone, to_zone)
	check_timing.crush_now(player_id)
	return true


func move_under(player_id: int, from_zone: int, to_zone: int) -> bool:
	## "Put this card under <card> in your zones" (EBP03-042 / 043): from_zone's
	## top card goes to the bottom of to_zone's stack. It stays in a zone, so
	## it is a Move (hunterdurbin/godzilla-sim-issue-tracker#35 row 9): it fires the area-changing
	## on_zone_changed, not on_leave_play. The cards that were under it go to
	## the discard pile (tokens banished) — not destroyed (5.12.1.1). Never
	## prompts.
	## Signals: card_flight, one group: the moved card (CardFlight.CAUSE_MOVE)
	## and the cards that were under it (zone → discard pile,
	## CAUSE_EFFECT_DISCARD); one log_message (zone_card_moved, `under`).
	## Returns false (nothing moves) for the same zone, a zone outside 0-7,
	## when either zone is empty, or for a card that cannot be moved
	## (EffectQueries.can_zone_card_move, EBP05-044; GameEvents.passive_applied
	## cannot_move).
	var player := game_state.players[player_id]
	if from_zone == to_zone or from_zone not in range(8) or to_zone not in range(8):
		return false
	if not player.zone_has_cards(from_zone) or not player.zone_has_cards(to_zone):
		return false
	if not can_move_now(player_id, from_zone):
		return false
	var stack: Array = player.clear_zone(from_zone)
	CardMover.banish_or_discard(player, stack.slice(1))
	player.add_card_under_zone(to_zone, stack[0])
	var from := LogPlace.location(player_id, LogPlace.AREA_ZONE, from_zone)
	var group := CardFlight.new_group(events)
	CardFlight.emit(events, [stack[0]], from, LogPlace.location(player_id, LogPlace.AREA_ZONE, to_zone),
			CardFlight.CAUSE_MOVE, group)
	CardFlight.fly_leaving(events, stack.slice(1), from,
			LogPlace.location(player_id, LogPlace.AREA_DISCARD), CardFlight.CAUSE_EFFECT_DISCARD, group)
	h.log_message.emit(GameLog.zone_card_moved(player_id, stack[0].get("id", ""), from_zone, to_zone, true))
	dispatcher.trigger_zone_changed(player_id, stack[0], from_zone, to_zone)
	# The zone-write hook. The card goes to the bottom of to_zone's stack,
	# below its top card, which the crush reads alone (11.3.3; Q163: "Cards stacked underneath are not
	# considered to be in the zone."): this move puts no battle card on top
	# of any zone.
	check_timing.crush_now(player_id)
	return true


func can_move_now(player_id: int, zone_idx: int) -> bool:
	## EffectQueries.can_zone_card_move for a Move about to happen, or a move
	## prompt about to offer the zone: a refusal is noted
	## and logged (CheckTiming.note_passive_stopped cannot_move). The Moves, swap_zones and
	## EffectHandler.movable_zones ask it; the bots ask the query.
	if queries.can_zone_card_move(player_id, zone_idx):
		return true
	check_timing.note_passive_stopped(player_id, game_state.players[player_id].get_zone_top_card(zone_idx),
			GameEvents.PASSIVE_CANNOT_MOVE)
	return false
