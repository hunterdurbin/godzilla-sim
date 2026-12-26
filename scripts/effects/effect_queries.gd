class_name EffectQueries
extends EffectModule

## Read-only aggregation over active card effects: CP / threat / rank
## modifiers, blocking and restriction queries, and rule-text predicates.
## This is the narrow surface RulesEngine and the multiplayer state
## broadcast depend on; it must stay side-effect-free.

## Player whose counter phase the passive queries evaluate in, or -1 for the
## live turn and phase. Set only by in_counter_view.
var _counter_view_pid: int = -1
## True while ability_remover asks the sources (its re-entry guard).
var _asking_abilities: bool = false


# --- Counter view ---


func in_counter_view(counterer_id: int, query: Callable) -> Variant:
	## Run `query` with every passive query evaluating as of `counterer_id`'s
	## counter phase, and return its result: every turn and phase this module
	## reads (EffectContexts it builds, its trigger-filter turn checks, the
	## counter-phase-only engagement restriction) is that player's turn and
	## COUNTER. The game state is not touched, and views nest.
	## RulesEngine.counter_numbers and the board's CP/threat numbers
	## (ModifierBreakdown.in_cp_view / in_threat_view) use it to show the
	## counter a player will make, from any phase or turn.
	var previous := _counter_view_pid
	_counter_view_pid = counterer_id
	var result: Variant = query.call()
	_counter_view_pid = previous
	return result


func _view_phase() -> CardEnums.GamePhase:
	## The phase queries evaluate in: COUNTER under a counter view, else live.
	if _counter_view_pid >= 0:
		return CardEnums.GamePhase.COUNTER
	return game_state.current_phase


func _view_turn_player_id() -> int:
	## The turn queries evaluate in: the counterer under a counter view, else live.
	if _counter_view_pid >= 0:
		return _counter_view_pid
	return game_state.current_player_id


func _build_context(owner_id: int, card_data: Dictionary) -> EffectContext:
	var ctx := super(owner_id, card_data)
	ctx.counter_view_pid = _counter_view_pid
	return ctx


func _build_context_against(owner_id: int, card_data: Dictionary, against_id: int) -> EffectContext:
	## A context for an `*opponent*` hook of `owner_id`'s card asked about
	## one opponent, `against_id`, who is its named ctx.opponent
	## (EffectContext.name_opponent): at an All Together table every
	## opponent is asked in turn
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13). -1 (or the owner
	## itself) keeps the built opponent. At Head-to-head the opponent is the
	## one built.
	var ctx := _build_context(owner_id, card_data)
	if against_id >= 0 and against_id != owner_id:
		ctx.name_opponent(game_state.players[against_id])
	return ctx


func active_card_owner(card: Dictionary) -> int:
	## The seat whose active card (_active_cards) `card` is, or -1: who to
	## name for a blocker an `*opponent*` query returned.
	var card_id: String = card.get("id", "")
	if card_id.is_empty():
		return -1
	for player: PlayerState in game_state.players:
		for active: Dictionary in _active_cards(player.player_id):
			if active.get("id", "") == card_id:
				return player.player_id
	return -1


func _view_event(method_name: String) -> TriggerEvent:
	## A TriggerEvent for `method_name` in the turn and phase queries evaluate
	## in (the counter view's, else live): the gate reads its "own_turn" there.
	return TriggerEvent.new(method_name).in_turn(_view_turn_player_id(), _view_phase())


func _loss_note() -> Callable:
	## Queries never note a lost ability: they only read (a planning query
	## through ability_triggers included).
	return Callable()


func ability_triggers(card: Dictionary, event: TriggerEvent) -> bool:
	## Whether one of `card`'s printed abilities on `event.method` would
	## trigger for `event` (TriggerGate.matches), without noting a lost
	## ability: for planning (the bot), which describes the event it plans.
	return not gate.matches(card, event).is_empty()


func ability_filters_pass(card: Dictionary, event: TriggerEvent) -> bool:
	## Whether one of `card`'s printed abilities on `event.method` passes its
	## declared filters (static keys, <Awakening N> / <Dominate>, once per
	## turn) for `event` (TriggerGate.filters_pass): for planning a card not
	## in play yet, whose ability_applies hook judges a moment still to come
	## (the bot's rank-up pick). Once per turn reads this turn's activation
	## record, which a candidate not yet in play has none of.
	return gate.filters_pass(card, event)


# --- Lose abilities ---


func has_abilities(card: Dictionary) -> bool:
	## Whether `card` has its abilities (GLOSSARY: Lose abilities;
	## hunterdurbin/godzilla-sim-issue-tracker#65 rows 1 and 12). False only
	## for a topmost monster card some active card makes lose them
	## (ability_remover): then all of its effect text counts as not existing
	## — automatic abilities, continuous effects and the keywords written in
	## it (<Overlord>, <Dominate>, <Revenge>). Its stats, traits and <Step N>
	## stay. Every module reads effects through it (EffectModule.get_effect /
	## has_trigger), and the <Overlord> rank-up block asks it
	## (EnterZone.can_play_monster_on_top). An isolated player's cards have
	## lost theirs too, whichever card (is_isolated_card).
	return not is_isolated_card(card) and ability_remover(card).is_empty()


func is_isolated_card(card: Dictionary) -> bool:
	## Whether `card` belongs to an isolated player (GameState.is_isolated):
	## in the turn player's counter phase at an All Together table, every
	## card of an opponent other than the counter opponent loses all its
	## abilities until the counter phase ends (AT-5.4.2;
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 16). The rule removes
	## them, not a card, so no remover is named and no loss is noted. Looked
	## up on the field, in the hand and in the discard pile. Only in the live
	## turn (is_isolated_in_view). Never at Head-to-head.
	if card.is_empty() or game_state == null or game_state.counter_opponent_id < 0 \
			or not game_state.is_all_together():
		return false
	var card_id: String = card.get("id", "")
	for player: PlayerState in game_state.players:
		if is_isolated_in_view(player.player_id) and _holds_card(player, card_id):
			return true
	return false


static func _holds_card(player: PlayerState, card_id: String) -> bool:
	for held: Dictionary in player.get_cards_in_play():
		if held.get("id", "") == card_id:
			return true
	for held: Dictionary in player.monster_stack:
		if held.get("id", "") == card_id:
			return true
	for held: Dictionary in player.hand:
		if held.get("id", "") == card_id:
			return true
	for held: Dictionary in player.discard_pile:
		if held.get("id", "") == card_id:
			return true
	return false


func ability_remover(card: Dictionary) -> Dictionary:
	## The card that makes `card` lose its abilities, as {owner, card}, or {}
	## when it has them. Only a topmost monster card can lose them (row 1);
	## each player's active cards are asked (CardEffect.makes_lose_abilities)
	## through the registry, never through get_effect, so the question never
	## asks itself; a source asking a query about the monster meanwhile sees
	## it with its abilities. An isolated player's cards ask nothing
	## (is_isolated_card).
	if card.is_empty() or _asking_abilities or not _is_topmost_monster(card):
		return {}
	_asking_abilities = true
	var found: Dictionary = {}
	for pid in range(game_state.seat_count()):
		if is_isolated_in_view(pid):
			continue
		for source: Dictionary in _active_cards(pid):
			if source.get("id", "") == card.get("id", "") \
					or not registry.has_trigger(source, "makes_lose_abilities"):
				continue
			var effect := registry.get_effect(source)
			if effect and effect.makes_lose_abilities(_build_context(pid, source), card):
				found = {"owner": pid, "card": source}
				break
		if not found.is_empty():
			break
	_asking_abilities = false
	return found


func _is_topmost_monster(card: Dictionary) -> bool:
	var card_id: String = card.get("id", "")
	for player: PlayerState in game_state.players:
		if not player.current_monster.is_empty() and player.current_monster.get("id", "") == card_id:
			return true
	return false


func get_burst_rank(card: Dictionary) -> int:
	## The rank this card's <Burst> allows it to be played from (-1 = no Burst).
	var effect := get_effect(card)
	return effect.get_burst_rank() if effect else -1


func rage_reduction_preventer_for(player_id: int, controller_id: int) -> Dictionary:
	## The card of this player that prevents an effect controlled by
	## `controller_id` (-1 = a rule) from reducing their Rage: their monster,
	## then the top battle cards, then the strategy cards — or {}. Its
	## "caused_by_opponent" key judges the controller (EBP03-004).
	## RageMover reads it with the effect controller (docs/adr/0008), a bot
	## hint with the opponent it plans for (get_reducible_rage_by_opponent).
	var player := game_state.players[player_id]
	var candidates: Array[Dictionary] = [player.current_monster]
	for i in range(8):
		candidates.append(player.get_zone_top_card(i))
	for sz_card: Dictionary in player.strategy_zones:
		candidates.append(sz_card)
	var event := _view_event("prevents_rage_reduction").for_master(player_id).caused_by(controller_id)
	for card in candidates:
		if card.is_empty() or not gate.applies(card, event):
			continue
		var effect := get_effect(card)
		if effect and effect.prevents_rage_reduction(_build_context(player_id, card)):
			return card
	return {}




func get_rage_floor(player_id: int) -> int:
	## The lowest value an effect may reduce this player's Rage to: the
	## highest `get_rage_floor` among their active cards (EBP05-005), 0 when
	## none applies.
	return int(get_rage_floor_source(player_id)["floor"])


func get_rage_floor_source(player_id: int) -> Dictionary:
	## get_rage_floor with the card that sets it: {floor, card} — the first
	## active card with the highest floor; card {} when the floor is 0.
	## RageMover.decrease reads it.
	var floor_value: int = 0
	var source: Dictionary = {}
	for card in _active_cards(player_id):
		var effect := get_effect(card)
		if effect:
			var value: int = effect.get_rage_floor(_build_context(player_id, card))
			if value > floor_value:
				floor_value = value
				source = card
	return {"floor": floor_value, "card": source}


func get_reducible_rage_by_opponent(player_id: int) -> int:
	## Bot planning (a bot_can_fulfill_* hint, before any card code runs):
	## how much of this player's Rage an effect of their opponent could take
	## away now (reducible_rage_for) — what "reduce your opponent's Rage"
	## would do. Any opponent stands for the controller: prevention judges
	## only whether it is an opponent ("caused_by_opponent").
	return reducible_rage_for(player_id, game_state.next_player(player_id))


func get_half_reducible_rage_by_opponent(player_id: int) -> int:
	## Bot planning, as get_reducible_rage_by_opponent: how much "reduce by
	## half" by an effect of this player's opponent would take now
	## (RageMover.reduce_by_half): half of it, rounded down (5.19.2,
	## ValueChange.half_decrease), stopped at the floor or by prevention
	## (5.19.2.1, reducible_rage_for).
	var half := ValueChange.half_decrease(game_state.players[player_id].rage)
	if half <= 0:
		return 0
	return mini(half, get_reducible_rage_by_opponent(player_id))


func reducible_rage_for(player_id: int, controller_id: int) -> int:
	## How much of this player's Rage an effect controlled by `controller_id`
	## (-1 = a rule) could take away now: 0 when prevented
	## (rage_reduction_preventer_for), else the Rage above the floor
	## (get_rage_floor) — the cap RageMover applies.
	if not rage_reduction_preventer_for(player_id, controller_id).is_empty():
		return 0
	return maxi(0, game_state.players[player_id].rage - get_rage_floor(player_id))




func is_discard_return_prevented(player_id: int) -> bool:
	## Whether this player's discard pile may not be returned to their deck
	## by the card code running now (CheckTiming.effect_controller_card,
	## controlled by effect_controller_id; docs/adr/0008): any of their
	## active cards' `prevents_discard_return` says so (EBP05-020). A return
	## with no card code running (a rule) is always allowed
	## (hunterdurbin/godzilla-sim-issue-tracker#141).
	return not discard_return_preventer(player_id).is_empty()


func discard_return_preventer(player_id: int) -> Dictionary:
	## The active card of this player that keeps their discard pile from the
	## effect controller's card (see is_discard_return_prevented), or {}.
	## Q715 (EBP05-020) "Q: If it is your opponent's effect, are cards in your
	## discard pile also not placed on the top or bottom of your deck? A: No,
	## they are not placed there either." Today only
	## CardMover.shuffle_discard_into_deck asks; any future primitive that
	## places a card from a player's discard pile on top of or underneath their
	## deck by the opponent's effect must consult this too.
	var source: Dictionary = check_timing.effect_controller_card
	if source.is_empty():
		return {}
	for card in _active_cards(player_id):
		var effect := get_effect(card)
		if effect and effect.prevents_discard_return(
				_build_context(player_id, card), source, check_timing.effect_controller_id):
			return card
	return {}




func is_opponent_advance_blocked(target_player_id: int) -> bool:
	## Whether the effect moving it may not advance this player's monster:
	## it is the opponent's (CheckTiming.effect_controller_id; none, -1, never
	## is) and the invading monster's `can_be_advanced_by_opponent` is false
	## (EBP05-012).
	var controller_id: int = check_timing.effect_controller_id
	if controller_id < 0 or controller_id == target_player_id:
		return false
	var monster: Dictionary = game_state.players[target_player_id].current_monster
	var effect := get_effect(monster)
	return effect != null and not effect.can_be_advanced_by_opponent(
			_build_context_against(target_player_id, monster, controller_id))




func can_zone_card_move(player_id: int, zone_idx: int) -> bool:
	## Whether the top card of this zone may be moved to another zone: false
	## when its `can_be_moved` says so (EBP05-044 Godzilla Tower). An empty
	## zone has nothing to refuse.
	var top := game_state.players[player_id].get_zone_top_card(zone_idx)
	if top.is_empty():
		return true
	var effect := get_effect(top)
	return effect == null or effect.can_be_moved(_build_context(player_id, top))




func is_play_on_top_hosted(player_id: int, card: Dictionary, zone_idx: int) -> bool:
	## Whether `card` may be played from the hand on top of this zone's top
	## battle card, ignoring its rank: that card's `hosts_play_on_top`
	## (EBP05-031 Baby Godzilla).
	if zone_idx < 0 or zone_idx >= 8:
		return false
	var top := game_state.players[player_id].get_zone_top_card(zone_idx)
	if top.is_empty():
		return false
	var effect := get_effect(top)
	return effect != null and effect.hosts_play_on_top(_build_context(player_id, top), card)




func is_opponent_strategy_card_blocked(player_id: int, card: Dictionary) -> bool:
	## Whether this player cannot play the strategy card `card` from their
	## hand: its original rank is the one an opponent's active card locks
	## (`locked_opponent_strategy_rank`, EBP05-045). The card-specific
	## sibling of are_opponent_strategy_plays_blocked.
	return not opponent_strategy_card_blocker(player_id, card).is_empty()


func opponent_strategy_card_blocker(player_id: int, card: Dictionary) -> Dictionary:
	## The opponent's active card that keeps this player from playing the
	## strategy card `card` from their hand (see
	## is_opponent_strategy_card_blocked), or {}.
	var rank := int(card.get("rank", 0))
	for lock: Dictionary in opponent_strategy_rank_locks(player_id):
		if int(lock["rank"]) == rank:
			return lock["card"]
	return {}


func opponent_strategy_rank_locks(player_id: int) -> Array[Dictionary]:
	## Each of the opponents' active cards whose per-card strategy lock
	## applies to this player now, as {card, rank, owner}: the original rank
	## it locks (CardEffect.locked_opponent_strategy_rank, EBP05-045) — every
	## opponent's, clockwise from the player's left
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13). Public state
	## only — no hand card is asked about: TurnManager logs these at the
	## main-phase pass (hunterdurbin/godzilla-sim-issue-tracker#134).
	var locks: Array[Dictionary] = []
	for opponent in view_opponents(player_id):
		var opponent_id: int = opponent.player_id
		for source in _active_cards(opponent_id):
			var effect := get_effect(source)
			if effect == null:
				continue
			var rank := effect.locked_opponent_strategy_rank(_build_context_against(opponent_id, source, player_id))
			if rank > 0:
				locks.append({"card": source, "rank": rank, "owner": opponent_id})
	return locks




func can_monster_be_played_from_hand(player_id: int, card_data: Dictionary) -> bool:
	## Check if a monster card can be played via an alternate play cost.
	var effect := get_effect(card_data)
	if not effect or not has_trigger(card_data, "can_play_as_monster"):
		return false
	var ctx := _build_context(player_id, card_data)
	return effect.can_play_as_monster(ctx)




# --- Modifier queries ---

func get_counter_power_modifier(player_id: int) -> int:
	## Get total counter power modifier from all active effects (monster, zones + strategies).
	var total: int = 0
	var per_zone := get_zone_cp_modifiers(player_id)
	for mod in per_zone:
		total += mod

	total += get_monster_cp_modifier(player_id)

	# Battle cards' "add … counter power to your total" (EBP05-022): the
	# total's, not the card's counter power, so it stays out of the zone
	# breakdown (doubling, "this card's counter power", not engaging).
	for mod in get_zone_total_cp_modifiers(player_id):
		total += mod

	# Strategy card flat CP modifiers (e.g. EBP02-017)
	var player := game_state.players[player_id]
	for sz_card in player.strategy_zones:
		if not sz_card.is_empty():
			var effect := get_effect(sz_card)
			if effect:
				total += effect.get_total_cp_modifier(_build_context(player_id, sz_card))

	return total




func get_monster_cp_modifier(player_id: int) -> int:
	## Get counter power modifier from the active monster card effect (e.g. EFC01-001).
	var player := game_state.players[player_id]
	var monster_effect := get_effect(player.current_monster)
	if monster_effect:
		return monster_effect.get_counter_power_modifier(_build_context(player_id, player.current_monster))
	return 0




func get_zone_total_cp_modifiers(player_id: int) -> Array[int]:
	## Per-zone "add +N counter power to your total" from the battle card on
	## top of each zone (get_total_cp_modifier, EBP05-022): 8 entries, 0 for
	## an empty zone. Added to the total even when the card does not engage
	## — it is not the card's counter power.
	var player := game_state.players[player_id]
	var modifiers: Array[int] = []
	modifiers.resize(8)
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if zone_card.is_empty() or not has_trigger(zone_card, "get_total_cp_modifier"):
			continue
		modifiers[i] = get_effect(zone_card).get_total_cp_modifier(_build_context(player_id, zone_card))
	return modifiers




func get_strategy_cp_modifiers(player_id: int) -> Array[int]:
	## Get per-strategy-slot total CP modifiers from strategy card effects.
	var player := game_state.players[player_id]
	var modifiers: Array[int] = []
	for sz_card in player.strategy_zones:
		if not sz_card.is_empty():
			var effect := get_effect(sz_card)
			if effect:
				modifiers.append(effect.get_total_cp_modifier(_build_context(player_id, sz_card)))
			else:
				modifiers.append(0)
		else:
			modifiers.append(0)
	return modifiers




func get_zone_cp_modifiers(player_id: int) -> Array[int]:
	## Get per-zone counter power modifiers from battle card effects.
	## Sum of get_zone_cp_breakdown — the per-source logic lives there.
	var breakdown := get_zone_cp_breakdown(player_id)
	var modifiers: Array[int] = []
	modifiers.resize(8)
	for i in range(8):
		modifiers[i] = ModifierBreakdown.sum(breakdown[i])
	return modifiers




func get_zone_cp_breakdown(player_id: int) -> Array:
	## Per-zone counter power modifiers with source attribution: Array of 8
	## Arrays of ModifierBreakdown entries. Entry order matters for the
	## projected 5.19.1 doubling: its amount is base CP + the running total of
	## everything before it (the value it would be first applied to).
	var player := game_state.players[player_id]
	var breakdown: Array = []
	breakdown.resize(8)
	for i in range(8):
		breakdown[i] = []

	# A card that cannot engage (5.16.1) keeps its counter power: every entry
	# stays, and a "cp_no_engage" marker flags the zone for
	# get_non_engaging_cp, which takes the whole zone out of the total.
	var max_restricted_rank: int = _opponents_engagement_restriction(player_id)

	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty():
			if _cannot_engage(player_id, zone_card, max_restricted_rank):
				ModifierBreakdown.append_base(breakdown[i], "cp_no_engage", 0, zone_card, i, player_id, BoardLocation.zone(player_id, i))
			var effect := get_effect(zone_card)
			if effect:
				var ctx := _build_context(player_id, zone_card)
				# Variable printed base ("counter power X is ..."): counted in
				# the same sum (the card dict stores 0).
				if has_trigger(zone_card, "get_variable_counter_power"):
					ModifierBreakdown.append_base(breakdown[i], "cp_var_base",
						effect.get_variable_counter_power(ctx), zone_card, i, player_id, BoardLocation.zone(player_id, i))
				ModifierBreakdown.append(breakdown[i], "cp", effect.get_counter_power_modifier(ctx), zone_card, i, player_id, BoardLocation.zone(player_id, i))

	# Field CP modifiers (bonuses a card grants to other zones): this
	# player's battle cards, monster (e.g. EBP02-021, 041, 043) and
	# strategies (e.g. EBP04-082 Xilien Mothership), then each opponent's,
	# clockwise from the player's left (hunterdurbin/godzilla-sim-issue-tracker#211
	# row 13) — whose reach this player's zones only across 4.4.5.2's zone 8
	# pair (EBP05-041 MOTHER).
	var opponents := view_opponents(player_id)
	_append_field_cp_mods(breakdown, player_id, player_id)
	for opponent in opponents:
		_append_field_cp_mods(breakdown, player_id, opponent.player_id)

	# Each opponent's monster CP modifiers that affect this player's zones.
	for opponent in opponents:
		var opp_monster: Dictionary = opponent.current_monster
		var opp_monster_effect := get_effect(opp_monster)
		if opp_monster_effect == null:
			continue
		var opp_ctx := _build_context_against(opponent.player_id, opp_monster, player_id)
		var opp_mods: Dictionary = opp_monster_effect.get_opponent_zone_cp_modifiers(opp_ctx)
		for zone_idx in opp_mods:
			if zone_idx >= 0 and zone_idx < 8:
				ModifierBreakdown.append(breakdown[zone_idx], "cp", opp_mods[zone_idx], opp_monster, zone_idx,
						opponent.player_id, BoardLocation.monster(opponent.player_id))

	# Rule 5.19.1 double, applied: the fixed increase each battle card got
	# when the doubling effect was first applied (ValueChange.
	# double_counter_power_for_turn), for the rest of that turn. A counter
	# view of another turn (a later counter) is past this turn's increases.
	if view_is_live_turn():
		for i in range(8):
			var zone_card := player.get_zone_top_card(i)
			if zone_card.is_empty():
				continue
			for inc: Dictionary in ValueChange.turn_cp_increases(zone_card, game_state.turn_number):
				ModifierBreakdown.append(breakdown[i], "cp_double", int(inc["amount"]),
						{"id": inc["source_id"], "name": inc["source_name"]}, i,
						int(inc["owner"]), BoardLocation.read(inc["src_loc"]))

	# Lasting counter-power modifiers ("+N counter power for the rest of the
	# turn", LastingModifier): live turn only, like the applied doubles.
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if zone_card.is_empty():
			continue
		for mod: Dictionary in lasting_modifier.in_effect(zone_card, LastingModifier.Stat.COUNTER_POWER):
			ModifierBreakdown.append(breakdown[i], "cp", int(mod["amount"]),
					LastingModifier.source_card(mod), i,
					int(mod["owner"]), BoardLocation.read(mod["src_loc"]))

	# Rule 5.19.1 double, projected: a counter view before that counter phase
	# has begun shows the increase EBP02-029's "at the beginning of the
	# counter phase" ability would add if it resolved now — the zone's value
	# so far (base + every entry before this one), as 5.19.1 fixes it at
	# first application. Once the counter phase begins, only the applied
	# increase above counts.
	if _projects_counter_phase_start():
		for opponent in opponents:
			var opp_monster: Dictionary = opponent.current_monster
			var opp_monster_effect := get_effect(opp_monster)
			if opp_monster_effect == null:
				continue
			var doubled_zones: Array[int] = opp_monster_effect.get_opponent_doubled_zones(
					_build_context_against(opponent.player_id, opp_monster, player_id))
			for zone_idx in doubled_zones:
				if zone_idx >= 0 and zone_idx < 8:
					var base_cp: int = player.get_zone_top_card(zone_idx).get("counter_power", 0)
					ModifierBreakdown.append(breakdown[zone_idx], "cp_double",
						ValueChange.double_increase(base_cp + ModifierBreakdown.sum(breakdown[zone_idx])),
						opp_monster, zone_idx, opponent.player_id, BoardLocation.monster(opponent.player_id))

	return breakdown




func _append_field_cp_mods(breakdown: Array, player_id: int, source_owner_id: int) -> void:
	## Add to `player_id`'s per-zone breakdown the get_field_cp_modifiers of
	## `source_owner_id`'s in-play cards (zone tops, monster, strategies).
	## A modifier key is an int (a zone of the source owner's) or a
	## Vector2i(player_id, zone_idx) (any player's zone, e.g. the
	## opponent's zone 8 adjacent to yours, CardEffect.get_adjacent_zone_refs).
	## An opponent's card is asked with `player_id` as its ctx.opponent
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	var source_owner := game_state.players[source_owner_id]
	var sources: Array = []  # [card, BoardLocation]
	for i in range(8):
		var zone_card := source_owner.get_zone_top_card(i)
		if not zone_card.is_empty():
			sources.append([zone_card, BoardLocation.zone(source_owner_id, i)])
	sources.append([source_owner.current_monster, BoardLocation.monster(source_owner_id)])
	for si in range(source_owner.strategy_zones.size()):
		var sz_card: Dictionary = source_owner.strategy_zones[si]
		if not sz_card.is_empty():
			sources.append([sz_card, BoardLocation.strategy(source_owner_id, si)])
	for source: Array in sources:
		var card: Dictionary = source[0]
		var effect := get_effect(card)
		if effect == null:
			continue
		var mods: Dictionary = effect.get_field_cp_modifiers(_build_context_against(source_owner_id, card, player_id))
		for key: Variant in mods:
			var target: Vector2i = key if key is Vector2i else Vector2i(source_owner_id, int(key))
			if target.x != player_id or target.y < 0 or target.y >= 8:
				continue
			ModifierBreakdown.append(breakdown[target.y], "cp", mods[key], card, target.y, source_owner_id, source[1])




func view_is_live_turn() -> bool:
	## Whether queries evaluate in the live turn: no counter view, or a view
	## of the turn player's own counter (a view of the other player is a
	## later turn, past this turn's "for the rest of the turn" effects).
	## See is_live_view.
	return is_live_view(game_state, _counter_view_pid)


static func is_live_view(state: GameState, view_pid: int) -> bool:
	## Whether a counter view of `view_pid` (-1 = none) evaluates in the live
	## turn: no view, or a view of the live turn player's own counter. The
	## one definition of "live" — view_is_live_turn, EffectContext.is_live and
	## through them GameState.opponent_pool's `live` read it
	## (hunterdurbin/godzilla-sim-issue-tracker#271).
	return view_pid < 0 or view_pid == state.current_player_id


func view_opponents(player_id: int) -> Array[PlayerState]:
	## `player_id`'s opponents in the turn queries evaluate in
	## (per view_is_live_turn): the live counter phase's isolated players drop
	## out only in the live turn (GameState.get_opponents); a counter view of
	## another seat is a later counter phase, which isolates no one yet
	## (GameState.every_opponent; hunterdurbin/godzilla-sim-issue-tracker#271).
	if view_is_live_turn():
		return game_state.get_opponents(player_id)
	return game_state.every_opponent(player_id)


func is_isolated_in_view(player_id: int) -> bool:
	## GameState.is_isolated in the turn queries evaluate in: only in the
	## live turn, per view_is_live_turn (see view_opponents).
	return view_is_live_turn() and game_state.is_isolated(player_id)


func _projects_counter_phase_start() -> bool:
	## Whether the CP breakdown projects the "at the beginning of the counter
	## phase" 5.19.1 doubling (get_opponent_doubled_zones): only in a counter
	## view, and only while that counter phase has not begun yet — from its
	## start the ability has resolved (or is about to), and the increase it
	## applied is what counts.
	if _counter_view_pid < 0:
		return false
	return not (game_state.current_player_id == _counter_view_pid
			and game_state.current_phase >= CardEnums.GamePhase.COUNTER)




func get_threat_level_modifier(player_id: int) -> int:
	## Get threat level modifier from all active effects (monster, zones, strategies).
	return ModifierBreakdown.sum(get_threat_level_breakdown(player_id))




func get_threat_level_breakdown(player_id: int) -> Array:
	## Threat level modifiers with source attribution (monster, zones, strategies).
	var entries: Array = []
	var player := game_state.players[player_id]

	# Monster card
	var me := get_effect(player.current_monster)
	if me:
		var monster_ctx := _build_context(player_id, player.current_monster)
		# Variable printed base ("threat level X is ..."): same sum as
		# modifiers (dict stores 0), kept even when 0.
		if has_trigger(player.current_monster, "get_variable_threat_level"):
			ModifierBreakdown.append_base(entries, "threat_var_base",
				me.get_variable_threat_level(monster_ctx),
				player.current_monster, -1, player_id, BoardLocation.monster(player_id))
		ModifierBreakdown.append(entries, "threat",
			me.get_threat_level_modifier(monster_ctx),
			player.current_monster, -1, player_id, BoardLocation.monster(player_id))

	# Battle cards in zones (e.g. Crystal tokens grant +1000 TL)
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty():
			var ze := get_effect(zone_card)
			if ze:
				ModifierBreakdown.append(entries, "threat",
					ze.get_threat_level_modifier(_build_context(player_id, zone_card)), zone_card, i, player_id, BoardLocation.zone(player_id, i))

	# Strategy cards
	for si in range(player.strategy_zones.size()):
		var sz_card: Dictionary = player.strategy_zones[si]
		if not sz_card.is_empty():
			var se := get_effect(sz_card)
			if se:
				ModifierBreakdown.append(entries, "threat",
					se.get_threat_level_modifier(_build_context(player_id, sz_card)), sz_card, -1, player_id,
					BoardLocation.strategy(player_id, si))

	return entries




func get_effective_threat_level(player_id: int) -> int:
	## Get the full effective threat level including base, rage, and all effect modifiers.
	var player := game_state.players[player_id]
	return player.get_threat_level() + get_threat_level_modifier(player_id)




func get_play_rank_modifier(player_id: int, card: Dictionary) -> int:
	## Get total play rank modifier for a card being played from hand.
	## Checks the card's own effect (self-modifier) and active strategy cards.
	return ModifierBreakdown.sum(get_play_rank_breakdown(player_id, card))


func get_own_play_rank_modifier(player_id: int, card: Dictionary) -> int:
	## The card's own self-modifier to its play rank from the hand (its
	## get_play_rank_modifier_for_card; e.g. EBP02-068) — the breakdown entry
	## whose source is the card itself, zone -1. 0 for a card that stacks on
	## play (its modifier is zone-specific: get_zone_play_rank_modifier).
	## For a card with an optional play cost it is the reduction the cost pays
	## for (EBP04-045, ESC01-001): RulesEngine.battle_rank_fits_without_own_reduction
	## and PlayActions leave it out of a declined play
	## (hunterdurbin/godzilla-sim-issue-tracker#333).
	var card_effect := get_effect(card)
	if not card_effect:
		return 0
	var ctx := _build_context(player_id, card)
	for zi in range(8):
		if card_effect.stacks_on_play(ctx, zi):
			return 0
	return card_effect.get_play_rank_modifier_for_card(ctx, card)




func get_play_rank_breakdown(player_id: int, card: Dictionary) -> Array:
	## Play rank modifiers for a card being played from hand, with source
	## attribution (the card's own effect, battle cards in zones and active
	## strategy cards).
	var entries: Array = []
	var player := game_state.players[player_id]

	# The card's own effect (self-modifier, e.g. EBP02-068).
	ModifierBreakdown.append(entries, "play_rank",
		get_own_play_rank_modifier(player_id, card), card, -1, player_id)

	# Battle cards in zones (top card only) that lower the rank of cards in
	# the hand (e.g. EBP05-023 Mothra Larva).
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if zone_card.is_empty():
			continue
		var ze := get_effect(zone_card)
		if ze:
			ModifierBreakdown.append(entries, "play_rank",
				ze.get_hand_play_rank_modifier(_build_context(player_id, zone_card), card), zone_card, i, player_id, BoardLocation.zone(player_id, i))

	# Check active strategy cards (e.g. EBP02-039)
	for si in range(player.strategy_zones.size()):
		var sz_card: Dictionary = player.strategy_zones[si]
		if not sz_card.is_empty():
			var effect := get_effect(sz_card)
			if effect:
				ModifierBreakdown.append(entries, "play_rank",
					effect.get_play_rank_modifier_for_card(_build_context(player_id, sz_card), card), sz_card, -1, player_id,
					BoardLocation.strategy(player_id, si))

	# The opponent's cards that change battle cards in this hand (EBP05-065).
	if CardUtils.is_battle(card):
		entries.append_array(get_opponent_battle_hand_rank_breakdown(player_id, card))

	return entries


func get_opponent_battle_hand_rank_breakdown(player_id: int, card: Dictionary) -> Array:
	## The rank modifiers the opponents' active cards give `card`, a battle
	## card in `player_id`'s hand (CardEffect.get_opponent_battle_hand_rank_modifier,
	## EBP05-065) — every opponent's, clockwise from the player's left
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13) — with source
	## attribution. Part of get_play_rank_breakdown.
	var entries: Array = []
	for opponent in view_opponents(player_id):
		var opponent_id: int = opponent.player_id
		for source: Dictionary in _active_cards(opponent_id):
			if not has_trigger(source, "get_opponent_battle_hand_rank_modifier"):
				continue
			ModifierBreakdown.append(entries, "play_rank",
				get_effect(source).get_opponent_battle_hand_rank_modifier(
						_build_context_against(opponent_id, source, player_id), card),
				source, -1, opponent_id, BoardLocation.of_card(game_state, opponent_id, source))
	return entries


func ignores_play_rank(player_id: int, card: Dictionary) -> bool:
	## Whether `card` in `player_id`'s hand may be played ignoring its rank
	## by its own text right now (CardEffect.can_play_ignoring_rank,
	## EBP05-060): RulesEngine skips the Play / Activate rank cost.
	if not has_trigger(card, "can_play_ignoring_rank"):
		return false
	return get_effect(card).can_play_ignoring_rank(_build_context(player_id, card))


func get_hand_play_rank_modifier_from(player_id: int, source_card: Dictionary, card: Dictionary) -> int:
	## The hand-play rank modifier `source_card` would give `card` once it is
	## on top of one of the player's zones (its get_hand_play_rank_modifier,
	## the zone term get_play_rank_breakdown sums) — the bot's look-ahead for
	## a play that makes other hand cards cheaper (EBP05-023 Mothra Larva).
	## The context is built for the card where it is now (e.g. the hand): a
	## modifier that reads its own zone finds none and should return 0.
	var effect := get_effect(source_card)
	return effect.get_hand_play_rank_modifier(_build_context(player_id, source_card), card) if effect else 0




func should_stack_on_play(player_id: int, card: Dictionary, zone_index: int) -> bool:
	## Check if the card being played should stack on top of the existing zone card
	## instead of destroying it (overload).
	var effect := get_effect(card)
	if effect:
		return effect.stacks_on_play(_build_context(player_id, card), zone_index)
	return false




func get_zone_play_rank_modifier(player_id: int, card: Dictionary, zone_index: int) -> int:
	## Get zone-specific rank modifier for a card being played into a specific zone.
	var effect := get_effect(card)
	if not effect:
		return 0
	var ctx := _build_context(player_id, card)
	var zone_mod: int = effect.get_zone_play_rank_modifier(ctx, zone_index)
	# If the card stacks at this zone but no zone-specific modifier was returned,
	# fall back to the card's global self-modifier (handles stale script caches).
	if zone_mod == 0 and effect.stacks_on_play(ctx, zone_index):
		zone_mod = effect.get_play_rank_modifier_for_card(ctx, card)
	return zone_mod




func get_zone_play_rank_breakdown(player_id: int, card: Dictionary) -> Array:
	## Zone-specific play rank modifiers for a card, one self-sourced entry
	## per zone with a nonzero modifier (covers stacks_on_play self-mods that
	## get_play_rank_breakdown intentionally skips).
	var entries: Array = []
	for zone_index in range(8):
		ModifierBreakdown.append(entries, "zone_play_rank",
			get_zone_play_rank_modifier(player_id, card, zone_index), card, zone_index, player_id)
	return entries




func is_invasion_blocked(defender_player_id: int, invader_id: int = -1) -> bool:
	## Check if any of the defender's battle cards prevent the opponent from invading.
	return not invasion_blocker(defender_player_id, invader_id).is_empty()


func invasion_blocker(defender_player_id: int, invader_id: int = -1) -> Dictionary:
	## The defender's top battle card that keeps the opponent `invader_id`
	## from invading (see is_invasion_blocked; EBP02-068), or {}. The
	## invader is the card's ctx.opponent (-1: the context's own; at All
	## Together RulesEngine asks every opponent of the invader,
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	var player := game_state.players[defender_player_id]
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty():
			var effect := get_effect(zone_card)
			if effect and effect.prevents_opponent_invasion(
					_build_context_against(defender_player_id, zone_card, invader_id)):
				return zone_card
	return {}




func get_engagement_restriction(attacker_player_id: int, against_id: int = -1) -> int:
	## Get the engagement restriction from the attacker's monster and strategy effects.
	## Returns the max rank of opponent battle cards that cannot engage (-1 = no restriction).
	## If multiple sources restrict, the highest restriction wins.
	## Restriction only applies during the counter phase — the rule text excludes the
	## restricted cards' CP "during the counter phase" only (5.16.1; see
	## cannot_engage). Under in_counter_view it is the counter phase.
	## `against_id`: the restricted player, the cards' ctx.opponent (-1: the
	## context's own).
	var max_rank: int = -1
	for entry: Dictionary in _engagement_restrictions(attacker_player_id, against_id):
		max_rank = maxi(max_rank, int(entry["rank"]))
	return max_rank


func _opponents_engagement_restriction(player_id: int) -> int:
	## The highest engagement restriction any opponent of `player_id` puts on
	## their battle cards (get_engagement_restriction): every opponent's
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13). In a counter
	## phase the counter opponent's alone: the others' cards have lost their
	## abilities (hunterdurbin/godzilla-sim-issue-tracker#211 row 16).
	var max_rank: int = -1
	for opponent in view_opponents(player_id):
		max_rank = maxi(max_rank, get_engagement_restriction(opponent.player_id, player_id))
	return max_rank


func _engagement_restrictions(attacker_player_id: int, against_id: int = -1) -> Array[Dictionary]:
	## Each engagement restriction of the attacker's monster and strategy
	## cards, {rank, card}, in that order; none outside the counter phase.
	## get_engagement_restriction takes the highest; non_engagement_source
	## names the card.
	var out: Array[Dictionary] = []
	if _view_phase() != CardEnums.GamePhase.COUNTER:
		return out
	var player := game_state.players[attacker_player_id]
	var sources: Array[Dictionary] = [player.current_monster]
	for sz_card: Dictionary in player.strategy_zones:
		sources.append(sz_card)
	for source in sources:
		if source.is_empty():
			continue
		var effect := get_effect(source)
		if effect:
			out.append({"rank": effect.get_engagement_restriction(
					_build_context_against(attacker_player_id, source, against_id)), "card": source})
	return out




func get_non_engaging_cp(player_id: int) -> int:
	## The counter power of `player_id`'s battle cards that cannot engage
	## (cannot_engage): base plus every modifier on their zones. Subtracted
	## from the total (RulesEngine.counter_numbers) — the cards keep their
	## counter power, it is just not added (5.16.1). 0 outside the counter
	## phase of `player_id`'s turn.
	var zones := _non_engaging_zones(player_id)
	if zones.is_empty():
		return 0  # every card engages: skip the breakdown
	var player := game_state.players[player_id]
	var breakdown := get_zone_cp_breakdown(player_id)
	var total: int = 0
	for i in zones:
		total += int(player.get_zone_top_card(i).get("counter_power", 0)) + ModifierBreakdown.sum(breakdown[i])
	return total


func cannot_engage(player_id: int, zone_idx: int) -> bool:
	## Whether the top battle card in `player_id`'s zone has the "cannot
	## engage" status (5.16.1): its counter power is not added to the total
	## in the counter phase of its master's turn. The one engagement query:
	## an opponent's rank restriction (get_engagement_restriction) or the
	## card's own CardEffect.can_engage. A card that cannot engage is still a
	## battle card in the zone (Q208: "Even if they cannot battle, they are
	## still considered to be in the zone."). False outside that counter
	## phase (under in_counter_view: that player's) and for an empty zone.
	var zone_card := game_state.players[player_id].get_zone_top_card(zone_idx)
	if zone_card.is_empty():
		return false
	return _cannot_engage(player_id, zone_card, _opponents_engagement_restriction(player_id))


func _cannot_engage(player_id: int, zone_card: Dictionary, max_restricted_rank: int) -> bool:
	if _view_phase() != CardEnums.GamePhase.COUNTER or _view_turn_player_id() != player_id:
		return false
	if max_restricted_rank >= 0:
		var card_rank: int = get_effective_field_rank(zone_card, player_id)
		if card_rank > 0 and card_rank <= max_restricted_rank:
			return true
	if not has_trigger(zone_card, "can_engage"):
		return false
	var effect := get_effect(zone_card)
	return effect != null and not effect.can_engage(_build_context(player_id, zone_card))


func _non_engaging_zones(player_id: int) -> Array[int]:
	## Occupied zones whose card cannot engage (one restriction lookup).
	var player := game_state.players[player_id]
	var max_restricted_rank: int = _opponents_engagement_restriction(player_id)
	var out: Array[int] = []
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty() and _cannot_engage(player_id, zone_card, max_restricted_rank):
			out.append(i)
	return out


func non_engagement_source(player_id: int, zone_idx: int) -> Dictionary:
	## Whose effect keeps the top battle card of this zone from engaging
	## (cannot_engage), as {owner, card}: the opponent's card whose
	## engagement restriction covers it, else the card itself (its own
	## can_engage) — the order _cannot_engage checks them in. {} when it
	## engages.
	var zone_card := game_state.players[player_id].get_zone_top_card(zone_idx)
	if zone_card.is_empty() or not cannot_engage(player_id, zone_idx):
		return {}
	var card_rank := get_effective_field_rank(zone_card, player_id)
	for opponent in view_opponents(player_id):
		var restrictor := _engagement_restriction_card(opponent.player_id, card_rank, player_id)
		if not restrictor.is_empty():
			return {"owner": opponent.player_id, "card": restrictor}
	return {"owner": player_id, "card": zone_card}


func _engagement_restriction_card(attacker_player_id: int, card_rank: int, against_id: int) -> Dictionary:
	## The attacker's first card whose engagement restriction on
	## `against_id` covers a battle card of `card_rank`
	## (_engagement_restrictions), or {}.
	if card_rank <= 0:
		return {}
	for entry: Dictionary in _engagement_restrictions(attacker_player_id, against_id):
		if int(entry["rank"]) >= card_rank:
			return entry["card"]
	return {}


func get_counter_passive_terms(counterer_id: int, defender_id: int) -> Array:
	## The passive terms of `counterer_id`'s counter against `defender_id`'s
	## monster, as of the counterer's counter phase (in_counter_view, like
	## RulesEngine.counter_numbers): one {owner, source, kind} term
	## (ModifierBreakdown.passive_term) per card whose CP modifier
	## (counter_power: zone, field, monster and strategy modifiers, a
	## variable base) or threat modifier (threat) is in the numbers, and per
	## battle card left out because it cannot engage (cannot_engage, named
	## by non_engagement_source; the modifiers on its zone are left out
	## with it). CounterResolver notes them (GameEvents.passive_applied).
	return in_counter_view(counterer_id,
			func() -> Array: return _counter_passive_terms(counterer_id, defender_id))


func _counter_passive_terms(counterer_id: int, defender_id: int) -> Array:
	var terms: Array = []
	var player := game_state.players[counterer_id]
	var zones := get_zone_cp_breakdown(counterer_id)
	for i in range(8):
		var zone_entries: Array = zones[i]
		if not ModifierBreakdown.has_stat(zone_entries, "cp_no_engage"):
			terms.append_array(ModifierBreakdown.passive_terms(zone_entries, GameEvents.PASSIVE_COUNTER_POWER))
			continue
		var why := non_engagement_source(counterer_id, i)
		if not why.is_empty():
			terms.append(ModifierBreakdown.passive_term(int(why["owner"]),
					CardUtils.base_id(why["card"]), GameEvents.PASSIVE_CANNOT_ENGAGE))
	if get_monster_cp_modifier(counterer_id) != 0:
		terms.append(ModifierBreakdown.passive_term(counterer_id,
				CardUtils.base_id(player.current_monster), GameEvents.PASSIVE_COUNTER_POWER))
	var zone_total_mods := get_zone_total_cp_modifiers(counterer_id)
	for i in range(8):
		if zone_total_mods[i] != 0:
			terms.append(ModifierBreakdown.passive_term(counterer_id,
					CardUtils.base_id(player.get_zone_top_card(i)), GameEvents.PASSIVE_COUNTER_POWER))
	var strategy_mods := get_strategy_cp_modifiers(counterer_id)
	for si in range(mini(strategy_mods.size(), player.strategy_zones.size())):
		if strategy_mods[si] != 0:
			terms.append(ModifierBreakdown.passive_term(counterer_id,
					CardUtils.base_id(player.strategy_zones[si]), GameEvents.PASSIVE_COUNTER_POWER))
	terms.append_array(ModifierBreakdown.passive_terms(get_threat_level_breakdown(defender_id),
			GameEvents.PASSIVE_THREAT))
	return terms


func get_play_passive_terms(player_id: int, card: Dictionary, zone_idx: int = -1) -> Array:
	## The rank modifiers a play of `card` from the hand uses, as passive
	## terms (see get_counter_passive_terms): get_play_rank_breakdown, plus
	## the card's zone-specific modifier for `zone_idx` (a battle card) or
	## get_strategy_hand_rank_breakdown (a strategy card). None for a battle
	## card its zone's card hosts (is_play_on_top_hosted: the rank is
	## ignored; EnterZone notes the host); only the card itself when its own
	## text ignores its rank (ignores_play_rank); and none when the printed rank
	## already fits (the opponent's monster zone for a battle card, the
	## player's own for a strategy card, as RulesEngine compares): then the
	## modifiers decided nothing. PlayActions notes them
	## (GameEvents.passive_applied).
	var is_battle: bool = card.get("card_type") == CardEnums.CardType.BATTLE
	if is_battle and is_play_on_top_hosted(player_id, card, zone_idx):
		return []
	var rank_limit: int = RulesEngine.battle_rank_limit(game_state, player_id) if is_battle \
			else game_state.players[player_id].monster_zone
	if int(card.get("rank", 99)) <= rank_limit:
		return []
	if ignores_play_rank(player_id, card):
		# Its own text let it ignore its rank (EBP05-060): no modifier decided.
		return [ModifierBreakdown.passive_term(player_id, CardUtils.base_id(card), GameEvents.PASSIVE_PLAY_RANK)]
	var terms := ModifierBreakdown.passive_terms(get_play_rank_breakdown(player_id, card),
			GameEvents.PASSIVE_PLAY_RANK)
	if is_battle and zone_idx >= 0:
		if get_zone_play_rank_modifier(player_id, card, zone_idx) != 0:
			terms.append(ModifierBreakdown.passive_term(player_id, CardUtils.base_id(card),
					GameEvents.PASSIVE_PLAY_RANK))
	elif card.get("card_type") == CardEnums.CardType.STRATEGY:
		terms.append_array(ModifierBreakdown.passive_terms(
				get_strategy_hand_rank_breakdown(player_id, card), GameEvents.PASSIVE_PLAY_RANK))
	return terms


func get_cards_that_can_engage(player_id: int) -> Array[int]:
	## Zone indices of `player_id`'s battle cards that engage (not cannot_engage).
	var player := game_state.players[player_id]
	var idle := _non_engaging_zones(player_id)
	var engageable: Array[int] = []
	for i in range(8):
		if not player.get_zone_top_card(i).is_empty() and not i in idle:
			engageable.append(i)
	return engageable




func get_opponent_blocked_zones(blocker_player_id: int, against_id: int = -1) -> Array[int]:
	## Collect all opponent zone indices that the blocker's cards prevent placement in.
	## Queries monster card for get_blocked_opponent_zones(). `against_id`:
	## the opponent playing, the cards' ctx.opponent (-1: the context's own;
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	var player := game_state.players[blocker_player_id]
	var blocked: Array[int] = []

	# Monster card
	var me := get_effect(player.current_monster)
	if me:
		var monster_blocked: Array[int] = me.get_blocked_opponent_zones(
				_build_context_against(blocker_player_id, player.current_monster, against_id))
		for z in monster_blocked:
			if z not in blocked:
				blocked.append(z)

	# Zone cards
	for i in range(8):
		var zone_card := player.get_zone_top_card(i)
		if not zone_card.is_empty():
			var ze := get_effect(zone_card)
			if ze:
				var zone_blocked: Array[int] = ze.get_blocked_opponent_zones(
						_build_context_against(blocker_player_id, zone_card, against_id))
				for z in zone_blocked:
					if z not in blocked:
						blocked.append(z)

	return blocked




func get_extra_end_phase_advance(player_id: int) -> int:
	## Get extra end phase advance zones from the current monster's effect.
	var player := game_state.players[player_id]
	var effect := get_effect(player.current_monster)
	if effect:
		return effect.get_extra_end_phase_advance(_build_context(player_id, player.current_monster))
	return 0




func get_invasion_advance_bonus(player_id: int, invasion_icon: int) -> int:
	## Get extra invasion advance zones from the current monster's effect.
	var player := game_state.players[player_id]
	var effect := get_effect(player.current_monster)
	if effect:
		return effect.get_invasion_advance_bonus(_build_context(player_id, player.current_monster), invasion_icon)
	return 0




func can_play_as_monster(player_id: int, card: Dictionary) -> bool:
	## Query a monster card's alternate play cost (e.g. EBP04-033/034 "play on top of Monster X").
	## Used by RulesEngine.get_rank_up_candidates to bridge non-overlapping traits when an
	## alternate play condition is satisfied.
	var effect := get_effect(card)
	if effect == null:
		return false
	return effect.can_play_as_monster(_build_context(player_id, card))




func is_monster_advance_blocked(player_id: int) -> bool:
	## Check if the player's monster cannot advance. Queries the monster card
	## itself plus all active strategy cards (any can override
	## `can_monster_advance` to return false). CAN_MONSTER_ADVANCE_ABILITIES
	## supports `own_turn` for turn-gated overrides.
	return not monster_advance_blocker(player_id).is_empty()


func monster_advance_blocker(player_id: int) -> Dictionary:
	## The card that keeps this player's monster from advancing (see
	## is_monster_advance_blocked; Biollante Rose Form, EBP04-081), or {}.
	return _own_monster_refuser(player_id, false)


func is_own_invasion_blocked(player_id: int) -> bool:
	## Check if the player's monster cannot invade. Queries the monster card
	## itself plus all active strategy cards (any can override
	## `can_monster_invade` to return false). CAN_MONSTER_INVADE_ABILITIES
	## supports `own_turn` for turn-gated overrides.
	return not own_invasion_blocker(player_id).is_empty()


func own_invasion_blocker(player_id: int) -> Dictionary:
	## The card of this player's that keeps their monster from invading (see
	## is_own_invasion_blocked), or {}.
	return _own_monster_refuser(player_id, true)


func _own_monster_refuser(player_id: int, invade: bool) -> Dictionary:
	## The first of this player's monster and strategy cards whose
	## can_monster_invade (`invade`) / can_monster_advance the gate consults
	## and that answers false, or {}.
	var player := game_state.players[player_id]
	var event := _view_event("can_monster_invade" if invade else "can_monster_advance").for_master(player_id)
	var candidates: Array[Dictionary] = [player.current_monster]
	for sz_card: Dictionary in player.strategy_zones:
		candidates.append(sz_card)
	for card in candidates:
		if not gate.applies(card, event):
			continue
		var effect := get_effect(card)
		if effect == null:
			continue
		var ctx := _build_context(player_id, card)
		var allowed := effect.can_monster_invade(ctx) if invade else effect.can_monster_advance(ctx)
		if not allowed:
			return card
	return {}




func can_replace_invasion_cost(player_id: int) -> bool:
	## Check if the current monster can replace the invasion hand-discard cost
	## with an alternative (e.g. milling from deck).
	var player := game_state.players[player_id]
	var effect := get_effect(player.current_monster)
	if effect:
		return effect.can_replace_invasion_cost(_build_context(player_id, player.current_monster))
	return false




func get_counter_immunity_threshold(player_id: int) -> int:
	## Get the counter immunity threshold from the player's monster and strategy cards.
	## If defender's CP <= this value, monster retreats without rank up.
	## Returns the highest threshold found across monster + strategy effects.
	var player := game_state.players[player_id]
	var best: int = 0
	var effect := get_effect(player.current_monster)
	if effect:
		best = effect.get_counter_immunity_threshold(_build_context(player_id, player.current_monster))
	# Strategy card counter immunity (e.g. EBP01-066)
	for sz_card in player.strategy_zones:
		if not sz_card.is_empty():
			var se := get_effect(sz_card)
			if se:
				var val: int = se.get_counter_immunity_threshold(_build_context(player_id, sz_card))
				if val > best:
					best = val
	return best




func is_counter_prevented(player_id: int, total_cp: int) -> bool:
	## Returns true if the invader (player_id) has any effect fully preventing
	## the counter — counter doesn't happen at all (no retreat, no rank up).
	## `total_cp` is the defender's effective CP so effects can gate prevention
	## on a CP threshold (e.g. EBP04-014: prevented only when CP <= 30000).
	return not counter_preventer(player_id, total_cp).is_empty()


func counter_preventer(player_id: int, total_cp: int) -> Dictionary:
	## The card that keeps the invader (player_id) from being countered by
	## `total_cp` (see is_counter_prevented), or {}: the card whose ability
	## applied a "cannot be countered by N or lower" lasting modifier
	## ({id, name} of its source; LastingModifier, EBP04-014), else the
	## monster card's or a strategy card's own prevents_counter
	## (EBP04-031/032). CounterResolver names it in its counter_prevented line.
	var player := game_state.players[player_id]
	for mod: Dictionary in lasting_modifier.in_effect(player.current_monster, LastingModifier.Stat.COUNTER_PREVENTION):
		if total_cp <= int(mod["amount"]):
			return LastingModifier.source_card(mod)
	var effect := get_effect(player.current_monster)
	if effect and effect.prevents_counter(_build_context(player_id, player.current_monster), total_cp):
		return player.current_monster
	for sz_card in player.strategy_zones:
		if sz_card.is_empty():
			continue
		var se := get_effect(sz_card)
		if se and se.prevents_counter(_build_context(player_id, sz_card), total_cp):
			return sz_card
	return {}




func are_opponent_strategy_plays_blocked(player_id: int) -> bool:
	## Check if the opponent of the given player has cards that block strategy plays.
	## player_id is the player trying to play a strategy card.
	return not opponent_strategy_plays_blocker(player_id).is_empty()


func opponent_strategy_plays_blocker(player_id: int) -> Dictionary:
	## The opponent's card that keeps this player from playing any strategy
	## card (blocks_opponent_strategy_plays, EBP02-070; see
	## are_opponent_strategy_plays_blocked), or {}: every opponent's, clockwise
	## from the player's left (hunterdurbin/godzilla-sim-issue-tracker#211
	## row 13), each's strategy zones first, then their zones.
	for opponent in view_opponents(player_id):
		var opponent_id: int = opponent.player_id
		for sz_card in opponent.strategy_zones:
			if not sz_card.is_empty():
				var effect := get_effect(sz_card)
				if effect and effect.blocks_opponent_strategy_plays(
						_build_context_against(opponent_id, sz_card, player_id)):
					return sz_card
		for i in range(8):
			var zone_card := opponent.get_zone_top_card(i)
			if not zone_card.is_empty():
				var ze := get_effect(zone_card)
				if ze and ze.blocks_opponent_strategy_plays(_build_context_against(opponent_id, zone_card, player_id)):
					return zone_card
	return {}




func get_opponent_field_rank_modifier(player_id: int, against_id: int = -1) -> int:
	## Get the field rank reduction applied to opponent's in-play battle cards.
	## Queries the player's current monster effect. `against_id`: the
	## opponent whose cards it changes, its ctx.opponent (-1: the context's
	## own; hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	var player := game_state.players[player_id]
	var effect := get_effect(player.current_monster)
	if effect:
		return effect.get_opponent_field_rank_modifier(
				_build_context_against(player_id, player.current_monster, against_id))
	return 0




func is_base_strategy(card_data: Dictionary) -> bool:
	## Check if a strategy card has the <Base> keyword (12.9).
	## Base strategies are exempt from the Start Phase discard rule (7.2.3).
	## CardEffect.is_base_strategy reads the template's `is_base` flag; a card
	## with no effect (none, or lost abilities) has no <Base>.
	var effect := get_effect(card_data)
	if effect:
		return effect.is_base_strategy(card_data)
	return false




func prevents_self_start_phase_discard(player_id: int, card_data: Dictionary) -> bool:
	## Check if a strategy card has custom anti-discard text exempting it from the
	## Start Phase discard rule (7.2.3) without being a <Base> card.
	var effect := get_effect(card_data)
	if effect:
		return effect.prevents_self_start_phase_discard(_build_context(player_id, card_data))
	return false




func can_card_be_played(player_id: int, card_data: Dictionary) -> bool:
	## Check if a card's play restriction allows it to be played.
	## Returns true if the card has no restriction or the restriction is satisfied.
	var effect := get_effect(card_data)
	if effect:
		return effect.can_be_played(_build_context(player_id, card_data))
	return true




func get_card_required_play_zones(player_id: int, card_data: Dictionary) -> Array[int]:
	## Returns the zone indices this card is restricted to, or empty if unrestricted.
	var effect := get_effect(card_data)
	if effect:
		return effect.get_required_play_zones(_build_context(player_id, card_data))
	return []




func get_effective_field_rank(card_data: Dictionary, owner_player_id: int) -> int:
	## Get the effective rank of an in-play battle card, accounting for opponent field rank modifiers
	## — every opponent's (hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	var base_rank: int = card_data.get("rank", 0)
	return maxi(0, base_rank + _opponents_field_rank_modifier(owner_player_id))


func _opponents_field_rank_modifier(owner_player_id: int) -> int:
	## The sum of every opponent's get_opponent_field_rank_modifier on
	## `owner_player_id`'s battle cards.
	var modifier: int = 0
	for opponent in view_opponents(owner_player_id):
		modifier += get_opponent_field_rank_modifier(opponent.player_id, owner_player_id)
	return modifier




func get_zones_in_rank_range(player_id: int, min_rank: int = -1, max_rank: int = -1) -> Array[int]:
	## Return occupied zone indices whose top battle card's effective field rank
	## falls within [min_rank, max_rank]. Use -1 for either bound to leave it unbounded.
	var result: Array[int] = []
	var player := game_state.players[player_id]
	for i in range(8):
		var top := player.get_zone_top_card(i)
		if top.is_empty():
			continue
		var rank: int = get_effective_field_rank(top, player_id)
		if min_rank >= 0 and rank < min_rank:
			continue
		if max_rank >= 0 and rank > max_rank:
			continue
		result.append(i)
	return result




func get_lowest_field_rank(player_id: int) -> int:
	## The lowest effective field rank among the player's battle cards in
	## their zones (the top card of each zone, get_effective_field_rank), or
	## -1 when they have none — "<Destroy> 1 of your opponent's lowest-rank
	## battle cards" (EBP03-067, EBP05-063).
	var lowest: int = -1
	var player := game_state.players[player_id]
	for zi in player.get_battle_card_zone_indices():
		var rank: int = get_effective_field_rank(player.get_zone_top_card(zi), player_id)
		if lowest < 0 or rank < lowest:
			lowest = rank
	return lowest


func get_hand_cp_preview(player_id: int, card: Dictionary) -> int:
	## Preview of a battle card's own counter power modifier while it is
	## still in hand. Only effects tagged with `const HAND_CP_PREVIEW := true`
	## (placement-independent modifiers: rage, awakening, discard counts, ...)
	## are evaluated — everything else returns 0. Deliberately ignores
	## field-CP grants from other cards and engagement gating: it previews
	## the card's OWN bonus, not the final on-board total.
	if not CardUtils.is_battle(card):
		return 0
	if not registry.has_hand_cp_preview(card):
		return 0
	var effect := get_effect(card)
	if effect == null:
		return 0
	return effect.get_counter_power_modifier(_build_context(player_id, card))




func get_hand_variable_base_cp(player_id: int, card: Dictionary) -> int:
	## Preview of a battle card's variable printed CP base ("counter power X")
	## while it is still in hand; -1 when the card has no variable base. In
	## hand find_zone_of_card() is -1, so self-excluding formulas count every
	## zone — the correct pre-placement preview.
	if not CardUtils.is_battle(card):
		return -1
	if not has_trigger(card, "get_variable_counter_power"):
		return -1
	var effect := get_effect(card)
	if effect == null:
		return -1
	return effect.get_variable_counter_power(_build_context(player_id, card))




func get_effective_zone_cp(player_id: int, zone_idx: int) -> int:
	## Get the effective counter power of the top battle card in a zone, including
	## per-zone CP modifiers from active effects. Returns 0 if the zone is empty.
	var top := game_state.players[player_id].get_zone_top_card(zone_idx)
	if top.is_empty():
		return 0
	var modifiers := get_zone_cp_modifiers(player_id)
	return top.get("counter_power", 0) + modifiers[zone_idx]




func get_counted_zone_cps(player_id: int) -> Array[int]:
	## What each of the 8 zones adds to `player_id`'s counter total: the top
	## card's effective counter power, 0 for an empty zone or a card that
	## cannot engage (cannot_engage, 5.16.1). One breakdown pass. Read it in
	## the counter view (in_counter_view) to match RulesEngine.counter_numbers.
	var player := game_state.players[player_id]
	var breakdown := get_zone_cp_breakdown(player_id)
	var out: Array[int] = []
	out.resize(8)
	for i in range(8):
		var top := player.get_zone_top_card(i)
		if top.is_empty() or ModifierBreakdown.has_stat(breakdown[i], "cp_no_engage"):
			continue
		out[i] = int(top.get("counter_power", 0)) + ModifierBreakdown.sum(breakdown[i])
	return out




func get_zones_in_cp_range(player_id: int, min_cp: int = -1, max_cp: int = -1) -> Array[int]:
	## Return occupied zone indices whose top battle card's effective CP falls within
	## [min_cp, max_cp]. Use -1 for either bound to leave it unbounded. Mirrors
	## get_zones_in_rank_range; modifiers are computed once per call.
	var result: Array[int] = []
	var player := game_state.players[player_id]
	var modifiers := get_zone_cp_modifiers(player_id)
	for i in range(8):
		var top := player.get_zone_top_card(i)
		if top.is_empty():
			continue
		var cp: int = top.get("counter_power", 0) + modifiers[i]
		if min_cp >= 0 and cp < min_cp:
			continue
		if max_cp >= 0 and cp > max_cp:
			continue
		result.append(i)
	return result




func get_zone_rank_modifiers(player_id: int) -> Array:
	## Get per-zone rank modifier for display. Returns Array of 8 ints.
	## Each value is the difference between effective rank and base rank for the zone's card.
	var breakdown := get_field_rank_breakdown(player_id)
	var modifiers: Array = []
	modifiers.resize(8)
	for i in range(8):
		modifiers[i] = ModifierBreakdown.sum(breakdown[i])
	return modifiers




func get_field_rank_breakdown(player_id: int) -> Array:
	## Per-zone field rank modifiers with source attribution: Array of 8
	## Arrays of entries. The sources are the opponents' current monsters
	## (every opponent's, clockwise from the player's left:
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 13); amounts are the
	## clamped effective-minus-base delta per occupied zone, each source's
	## taken after the ones before it.
	var breakdown: Array = []
	breakdown.resize(8)
	for i in range(8):
		breakdown[i] = []
	var player := game_state.players[player_id]
	var applied: int = 0
	for opponent in view_opponents(player_id):
		var opponent_id: int = opponent.player_id
		var rank_mod: int = get_opponent_field_rank_modifier(opponent_id, player_id)
		if rank_mod == 0:
			continue
		for i in range(8):
			var zone_card := player.get_zone_top_card(i)
			if not zone_card.is_empty():
				var base_rank: int = zone_card.get("rank", 0)
				var before: int = base_rank if applied == 0 else maxi(1, base_rank + applied)
				var effective: int = maxi(1, base_rank + applied + rank_mod)
				ModifierBreakdown.append(breakdown[i], "field_rank", effective - before,
						opponent.current_monster, i, opponent_id, BoardLocation.monster(opponent_id))
		applied += rank_mod
	return breakdown




# --- EBP04 new mechanism helpers ---

func is_opponent_end_phase_draw_blocked(drawing_player_id: int) -> bool:
	## Check if the drawing player is blocked from drawing during end phase.
	return not opponent_end_phase_draw_blocker(drawing_player_id).is_empty()


func opponent_end_phase_draw_blocker(drawing_player_id: int) -> Dictionary:
	## The opponent's card that blocks the drawing player's end-phase draw
	## (blocks_opponent_end_phase_draw, EBP04-030; see
	## is_opponent_end_phase_draw_blocked), or {}: the monster, then the zones
	## — at All Together every opponent's, clockwise from the drawing
	## player's left (hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	for opponent in view_opponents(drawing_player_id):
		var opponent_id: int = opponent.player_id
		var ctx_card := opponent.current_monster
		var effect := get_effect(ctx_card)
		if effect and effect.blocks_opponent_end_phase_draw(
				_build_context_against(opponent_id, ctx_card, drawing_player_id)):
			return ctx_card
		for i in range(8):
			var zone_card := opponent.get_zone_top_card(i)
			if not zone_card.is_empty():
				var ze := get_effect(zone_card)
				if ze and ze.blocks_opponent_end_phase_draw(
						_build_context_against(opponent_id, zone_card, drawing_player_id)):
					return zone_card
	return {}




func is_opponent_monster_move_blocked(target_player_id: int) -> bool:
	## Check if the target player's monster is protected from being moved by opponent effects.
	## Checks target player's strategy zones for prevents_opponent_monster_move.
	## Declarable keys: own_turn, caused_by_opponent.
	return not opponent_monster_move_blocker(target_player_id).is_empty()


func opponent_monster_move_blocker(target_player_id: int) -> Dictionary:
	## The target player's strategy card that keeps their monster from being
	## moved now (see is_opponent_monster_move_blocked; EBP04-076), or {}.
	var player := game_state.players[target_player_id]
	# The effect moving it is the effect controller's
	# (hunterdurbin/godzilla-sim-issue-tracker#49).
	var event := _view_event("prevents_opponent_monster_move").for_master(target_player_id) \
			.caused_by(check_timing.effect_controller_id)
	for sz_card in player.strategy_zones:
		if not gate.applies(sz_card, event):
			continue
		var effect := get_effect(sz_card)
		if effect and effect.prevents_opponent_monster_move(
				_build_context_against(target_player_id, sz_card, check_timing.effect_controller_id)):
			return sz_card
	return {}




func is_invade1_cost_blocked(invading_player_id: int) -> bool:
	## Check if the invading player is blocked from using invade1 cards as invasion cost.
	return not invade1_cost_blocker(invading_player_id).is_empty()


func invade1_cost_blocker(invading_player_id: int) -> Dictionary:
	## The opponent's card that keeps the invading player from paying the
	## invasion cost with an Invade-1 card (blocks_invade1_invasion_cost,
	## EBP04-029; see is_invade1_cost_blocked), or {}: every opponent's,
	## clockwise from the invader's left
	## (hunterdurbin/godzilla-sim-issue-tracker#211 row 13), each's monster,
	## then their zones.
	for opponent in view_opponents(invading_player_id):
		var opponent_id: int = opponent.player_id
		var effect := get_effect(opponent.current_monster)
		if effect and effect.blocks_invade1_invasion_cost(
				_build_context_against(opponent_id, opponent.current_monster, invading_player_id)):
			return opponent.current_monster
		for i in range(8):
			var zone_card := opponent.get_zone_top_card(i)
			if not zone_card.is_empty():
				var ze := get_effect(zone_card)
				if ze and ze.blocks_invade1_invasion_cost(
						_build_context_against(opponent_id, zone_card, invading_player_id)):
					return zone_card
	return {}




func get_strategy_hand_rank_modifier(player_id: int, card: Dictionary) -> int:
	## Sum rank modifiers applied to a strategy card while held in player_id's hand.
	## Queries all cards from both players so effects can target owner, opponent, or both.
	## Declarable keys: own_turn, target_is_owner.
	return ModifierBreakdown.sum(get_strategy_hand_rank_breakdown(player_id, card))




func get_strategy_hand_rank_breakdown(player_id: int, card: Dictionary) -> Array:
	## Rank modifiers applied to a strategy card while held in player_id's
	## hand, with source attribution (every player's monster + zone cards, in
	## seat order; an opponent's asked with player_id as its ctx.opponent:
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 13).
	var entries: Array = []
	for source_id in range(game_state.seat_count()):
		var source := game_state.players[source_id]
		var event := _view_event("get_strategy_hand_rank_modifier").for_master(source_id).targeting(player_id)
		if gate.applies(source.current_monster, event):
			var effect := get_effect(source.current_monster)
			if effect:
				ModifierBreakdown.append(entries, "play_rank",
					effect.get_strategy_hand_rank_modifier(
						_build_context_against(source_id, source.current_monster, player_id), card, player_id),
					source.current_monster, -1, source_id, BoardLocation.monster(source_id))
		for i in range(8):
			var zone_card := source.get_zone_top_card(i)
			if zone_card.is_empty():
				continue
			if not gate.applies(zone_card, event):
				continue
			var ze := get_effect(zone_card)
			if ze:
				ModifierBreakdown.append(entries, "play_rank",
					ze.get_strategy_hand_rank_modifier(
						_build_context_against(source_id, zone_card, player_id), card, player_id),
					zone_card, -1, source_id, BoardLocation.zone(source_id, i))
	return entries
