extends RefCounted
## Bot battle-zone and zone-target picking — method bodies moved verbatim from bot_player.gd
## (Phase 7 split); BotPlayer state/methods are reached via `_bot`.
## Weak back-reference: BotPlayer owns this helper strongly, so a strong
## ref back would form an uncollectable RefCounted cycle.

var _bot_ref: WeakRef
var _bot: BotPlayer:
	get:
		return _bot_ref.get_ref()


func _init(bot) -> void:
	_bot_ref = weakref(bot)


func _pick_battle_zone(valid_zones: Array[int], player: PlayerState, opponent: PlayerState, card: Dictionary = {}) -> int:
	# What each zone's existing card adds to the counter (base CP + effect
	# contributions, 0 if it cannot engage), as of the bot's coming counter
	# (RulesEngine.counter_numbers' view).
	var q: EffectQueries = _bot.effect_handler.queries
	var counted: Array[int] = q.in_counter_view(player.player_id,
			func() -> Array[int]: return TotalBreakdown.zone_cps(q.totals.cp(player.player_id)))
	var card_cp: int = card.get("counter_power", 0) if not card.is_empty() else 0

	# Never overwrite a zone card with higher effective CP — would reduce net counter power
	var no_loss_zones: Array[int] = []
	for z in valid_zones:
		var zone_card := player.get_zone_top_card(z)
		if zone_card.is_empty():
			no_loss_zones.append(z)
		else:
			var effective_cp: int = counted[z]
			if effective_cp <= card_cp:
				no_loss_zones.append(z)
	if not no_loss_zones.is_empty():
		valid_zones = no_loss_zones

	# A zone whose battle card hosts a card still to come (hosts_play_on_top,
	# EBP05-031 Baby Godzilla for a Little Godzilla in the hand or deck) is
	# kept for it: no other card overwrites it while another zone will do.
	var unkept: Array[int] = []
	for z in valid_zones:
		if not _is_zone_kept_for_hosted(player, z, card):
			unkept.append(z)
	if not unkept.is_empty():
		valid_zones = unkept

	# Crush zone awareness: avoid zones the monster will advance through in the next 2 turns.
	# Exceptions: zone 8 (won't be crushed), or card nets >= 2000 effective CP over existing.
	var crush_zones := _bot._get_crush_zone_indices(2)
	if not crush_zones.is_empty():
		var safe_zones: Array[int] = []
		for z in valid_zones:
			if z not in crush_zones:
				safe_zones.append(z)
			elif z == 7:
				# Zone 8 (0-indexed 7) — assume it won't be crushed
				safe_zones.append(z)
			elif card_cp >= 2000:
				var existing := player.get_zone_top_card(z)
				var existing_effective: int = 0
				if not existing.is_empty():
					existing_effective = counted[z]
				if card_cp - existing_effective >= 2000:
					safe_zones.append(z)
		if not safe_zones.is_empty():
			valid_zones = safe_zones
		elif _bot.is_ahead_on_cp():
			# All non-crush zones are occupied — crush zones are expendable since bot is ahead on CP.
			# Prefer furthest crush zone (highest index = closest to zone 8).
			crush_zones.sort()
			for i in range(crush_zones.size() - 1, -1, -1):
				var z: int = crush_zones[i]
				if z in valid_zones and not player.zone_has_cards(z):
					return z

	# Combo zone avoidance: avoid zones the combo will crush during execution
	var combo_avoid := _bot._get_combo_battle_zone_avoidance()
	if not combo_avoid.is_empty():
		var combo_safe: Array[int] = []
		for z in valid_zones:
			if z not in combo_avoid:
				combo_safe.append(z)
		if not combo_safe.is_empty():
			valid_zones = combo_safe

	# Zone 8 needs its proactive blocker (opponent at zone 5+): that rule
	# beats the zone hints below.
	var z8_blocker_needed: bool = _bot.config.use_zone_priority_table and opponent.monster_zone >= 5 \
			and 7 in valid_zones and not player.zone_has_battle_card(7)

	# An own in-play card that destroys on a battle-card play (CardEffect.
	# get_bot_battle_play_destroys, EBP02-073 Bloody Chainsaw: the opponent's
	# rank <= 6 cards in the played card's column, 4.4.5.4): only the zones
	# where it destroys most stay; the rules below pick among them.
	if not z8_blocker_needed:
		var destroy_zones := _best_battle_play_destroy_zones(valid_zones, player, opponent)
		if not destroy_zones.is_empty():
			valid_zones = destroy_zones

	# Check card effect tags for zone preferences
	var effect := _bot.effect_handler.get_effect(card) if not card.is_empty() else null
	var tags: Array[String] = []
	if effect:
		tags = effect.get_bot_tags()

	# Zone counter-power bonus the card declares (CardEffect.get_bot_zone_cp_bonus,
	# e.g. EBP05-044 Godzilla Tower's column bonuses): the zone where it gains
	# most, empty zones first; failing that, a zone its effect prefers for
	# another reason (CardEffect.bot_prefers_zone, e.g. EBP05-045 Gigan's
	# strategy lock) — unless zone 8 needs its proactive blocker (the rule
	# below), which beats either for a card that may never move.
	if effect and _bot.config.consider_column_tags:
		var bonus_zone := _best_zone_cp_bonus_zone(effect, valid_zones, player, opponent)
		if bonus_zone < 0:
			bonus_zone = _preferred_effect_zone(effect, valid_zones, player, opponent)
		if bonus_zone >= 0:
			return 7 if z8_blocker_needed else bonus_zone

	# Zone-dependent: prefer the card's preferred zones
	if "zone_dependent" in tags and effect:
		var preferred: Array[int] = effect.get_bot_preferred_zones()
		# Try preferred empty zones first
		for z in preferred:
			if z in valid_zones and not player.zone_has_cards(z):
				return z
		# Then preferred occupied zones
		for z in preferred:
			if z in valid_zones:
				return z

	# Column-dependent tags — guarded by config
	if _bot.config.consider_column_tags:
		# Column-dependent on opponent's monster: must be in same column as opponent's monster.
		# 4.4.5.4's column relation is symmetric, so own zones facing the opponent's
		# monster zone are get_opponent_column_zones of its index.
		if "column_dependent_monster" in tags:
			var opp_monster_idx: int = opponent.monster_zone - 1
			if opp_monster_idx >= 0:
				var opp_column_zones := CardEffect.get_opponent_column_zones(opp_monster_idx)
				# Strongly prefer empty zones in the column
				for z in opp_column_zones:
					if z in valid_zones and not player.zone_has_cards(z):
						return z
				# Accept occupied zones in the column over non-column zones
				for z in opp_column_zones:
					if z in valid_zones:
						return z

		# Avoid own adjacent: prefer zones with fewest own adjacent cards
		if "avoid_own_adjacent" in tags:
			var best_z: int = valid_zones[0]
			var best_adj_count: int = 9
			for z in valid_zones:
				var adj_count: int = 0
				for adj_z in CardEffect.get_adjacent_zones(z):
					if player.zone_has_battle_card(adj_z):
						adj_count += 1
				if adj_count < best_adj_count:
					best_adj_count = adj_count
					best_z = z
			return best_z

		# Column-dependent on opponent's battle cards: prefer an empty zone
		# whose column (4.4.5.4) holds an opponent's battle card
		if "column_dependent_battle" in tags:
			for z in valid_zones:
				if not player.zone_has_cards(z) and _faces_opponent_battle_card(opponent, z):
					return z

	# Early game: when opponent is in zones 1-4, prioritize placing behind the bot's monster
	# Cards behind the monster are safe from crush and provide defensive CP for counters
	if opponent.monster_zone <= 4 and player.monster_zone > 1:
		var behind_zones: Array[int] = []
		for z in valid_zones:
			if z < player.monster_zone - 1 and not player.zone_has_cards(z):
				behind_zones.append(z)
		if not behind_zones.is_empty():
			# Pick the furthest back zone (lowest index) to spread out defense
			behind_zones.sort()
			return behind_zones[0]

	# No zone priority table — pick random valid zone (prefer empty)
	if not _bot.config.use_zone_priority_table:
		var empty_zones: Array[int] = []
		for z in valid_zones:
			if not player.zone_has_cards(z):
				empty_zones.append(z)
		if not empty_zones.is_empty():
			return empty_zones[randi() % empty_zones.size()]
		return valid_zones[randi() % valid_zones.size()]

	# Proactive z8 defense: start placing cards in z8 when opponent is approaching
	# z7 (at z5+), not just when they've already arrived. Gives 2-3 extra turns.
	if z8_blocker_needed:
		return 7

	# Build priority considering current zone AND zone+1 (monster advances at end of turn)
	var priority := _bot._get_zone_priority(player.monster_zone)
	var next_zone := mini(player.monster_zone + 1, 8)
	if next_zone != player.monster_zone:
		var next_priority := _bot._get_zone_priority(next_zone)
		# Merge: zones from next_priority that aren't already in priority get appended
		for z in next_priority:
			if z not in priority:
				priority.append(z)

	# Prefer empty zones in priority order
	for z in priority:
		if z in valid_zones and not player.zone_has_cards(z):
			return z

	# Fallback: occupied zones
	if _bot.config.overwrite_lowest_cp_when_full:
		# Pick the one with lowest CP card to overwrite
		var lowest_cp: int = 999999
		var lowest_cp_zone: int = valid_zones[0]
		for z in valid_zones:
			var zone_card := player.get_zone_top_card(z)
			var cp: int = zone_card.get("counter_power", 0) if not zone_card.is_empty() else 0
			if cp < lowest_cp:
				lowest_cp = cp
				lowest_cp_zone = z
		return lowest_cp_zone
	else:
		return valid_zones[randi() % valid_zones.size()]


func _faces_opponent_battle_card(opponent: PlayerState, zone_idx: int) -> bool:
	## True when one of the opponent's zones in the same column as own zone
	## `zone_idx` (4.4.5.4: the facing column — not the opponent's zone with
	## the same number) holds a battle card.
	return not CardEffect.get_opponent_column_zones_with_cards(opponent, zone_idx).is_empty()


func _best_zone_cp_bonus_zone(effect: CardEffect, valid_zones: Array[int], player: PlayerState, opponent: PlayerState) -> int:
	## The valid zone where the card's declared CP bonus is largest (an empty
	## zone over an occupied one; ties keep valid_zones order), or -1 when it
	## gains nothing anywhere. Read as of the bot's coming counter.
	var q: EffectQueries = _bot.effect_handler.queries
	var bonuses: Array = q.in_counter_view(player.player_id, func() -> Array:
		var out: Array = []
		for z in valid_zones:
			out.append(effect.get_bot_zone_cp_bonus(player, opponent, z, _bot.effect_handler))
		return out)
	var best_zone: int = -1
	var best_key: int = 0
	for i in range(valid_zones.size()):
		var bonus: int = bonuses[i]
		if bonus <= 0:
			continue
		var key: int = bonus + (1000000 if not player.zone_has_cards(valid_zones[i]) else 0)
		if key > best_key:
			best_key = key
			best_zone = valid_zones[i]
	return best_zone


func _best_battle_play_destroy_zones(valid_zones: Array[int], player: PlayerState, opponent: PlayerState) -> Array[int]:
	## The valid zones where own in-play cards' abilities destroy the most of
	## the opponent's battle cards when a battle card is played there
	## (CardEffect.get_bot_battle_play_destroys), in valid_zones order; empty
	## when none destroys anything or column tags are off. Only cards whose
	## battle-card-played ability would trigger count (TriggerGate: abilities
	## not lost, keys and condition keywords met) for a battle card the bot
	## plays from its hand in its own main phase, where a <Your Turn> watcher
	## holds.
	if not _bot.config.consider_column_tags:
		return []
	var handler: EffectHandler = _bot.effect_handler
	var effects: Array[CardEffect] = []
	var sources: Array[Dictionary] = [player.current_monster]
	sources.append_array(player.strategy_zones)
	for z in range(8):
		sources.append(player.get_zone_top_card(z))
	# Through EffectQueries: a planning query must not note lose-abilities
	# passives (GameEvents.passive_applied). The played card is not known
	# here: a "subject_trait" watcher does not count.
	var event := TriggerEvent.new("on_battle_card_played").for_master(player.player_id) \
			.in_turn(player.player_id, CardEnums.GamePhase.MAIN).by_player(player.player_id) \
			.about({}).from_deck(false)
	for src in sources:
		if handler.queries.ability_triggers(src, event):
			effects.append(handler.get_effect(src))
	var best: Array[int] = []
	if effects.is_empty():
		return best
	var best_destroys: int = 0
	for z in valid_zones:
		var destroys: int = 0
		for e in effects:
			destroys += e.get_bot_battle_play_destroys(player, opponent, z, handler)
		if destroys <= 0 or destroys < best_destroys:
			continue
		if destroys > best_destroys:
			best_destroys = destroys
			best.clear()
		best.append(z)
	return best


func _preferred_effect_zone(effect: CardEffect, valid_zones: Array[int], player: PlayerState, opponent: PlayerState) -> int:
	## The first valid zone the card's effect prefers (bot_prefers_zone), an
	## empty one over an occupied one, or -1.
	var occupied_pick: int = -1
	for z in valid_zones:
		if not effect.bot_prefers_zone(player, opponent, z):
			continue
		if not player.zone_has_cards(z):
			return z
		if occupied_pick < 0:
			occupied_pick = z
	return occupied_pick


func _is_zone_kept_for_hosted(player: PlayerState, zone_idx: int, card: Dictionary) -> bool:
	## True when the battle card on top of own zone `zone_idx` hosts a card
	## played on top of it (CardEffect.hosts_play_on_top, EBP05-031) that is
	## still in the hand or the deck (own deck contents are fair knowledge),
	## and `card` is not one it hosts: the zone is kept for what it hosts.
	var top := player.get_zone_top_card(zone_idx)
	if top.is_empty():
		return false
	var triggers: Array = _bot._TriggerMap.TRIGGERS.get(top.get("effect_script", ""), [])
	if not "hosts_play_on_top" in triggers:
		return false
	var q: EffectQueries = _bot.effect_handler.queries
	var pid: int = player.player_id
	if not card.is_empty() and q.is_play_on_top_hosted(pid, card, zone_idx):
		return false
	for pool: Array in [player.hand, player.main_deck]:
		for other: Dictionary in pool:
			if q.is_play_on_top_hosted(pid, other, zone_idx):
				return true
	return false


func _get_zone_priority(monster_zone: int) -> Array[int]:
	# Randomly pick one of the listed priority orders per monster zone.
	# Brackets mean "any order" — those sub-arrays get shuffled.
	# Values use 1-based zone numbers, converted to 0-indexed at the end.
	var priority: Array = []
	var shuffled_group: Array = []
	var shuffled_group2: Array = []
	match monster_zone:
		1:
			# z1 => 8,7,6,5,4,3,2 or 7,8,6,5,4,3,2
			if randi() % 2 == 0:
				priority = [8, 7, 6, 5, 4, 3, 2]
			else:
				priority = [7, 8, 6, 5, 4, 3, 2]
		2:
			# z2 => 8,7,6,5,4,3,1 or 7,8,6,5,4,3,1 or 1,8,7,6,5,4,3
			if randi() % 3 == 0:
				priority = [8, 7, 6, 5, 4, 3, 1]
			elif randi() % 2 == 0:
				priority = [7, 8, 6, 5, 4, 3, 1]
			else:
				priority = [1, 8, 7, 6, 5, 4, 3]
		3:
			# z3 => 8,7,6,5,4,[2,1] or 7,8,6,5,4,[2,1]
			shuffled_group = _bot._shuffled([2, 1])
			if randi() % 2 == 0:
				priority = [8, 7, 6, 5, 4] + shuffled_group
			else:
				priority = [7, 8, 6, 5, 4] + shuffled_group
		4:
			# z4 => 8,7,6,5,[3,2,1] or [1,2,3],8,7,6,5
			shuffled_group = _bot._shuffled([3, 2, 1])
			if randi() % 2 == 0:
				priority = [8, 7, 6, 5] + shuffled_group
			else:
				priority = shuffled_group + [8, 7, 6, 5]
		5:
			# z5 => 8,[1,2,3],4,7,6 or [1,2,3],8,4,7,6
			shuffled_group = _bot._shuffled([1, 2, 3])
			if randi() % 2 == 0:
				priority = [8] + shuffled_group + [4, 7, 6]
			else:
				priority = shuffled_group + [8, 4, 7, 6]
		6:
			# z6 => 8,[1,2,3,5],4,7 or [1,2,3],[8,4,5],7
			if randi() % 2 == 0:
				shuffled_group = _bot._shuffled([1, 2, 3, 5])
				priority = [8] + shuffled_group + [4, 7]
			else:
				shuffled_group = _bot._shuffled([1, 2, 3])
				shuffled_group2 = _bot._shuffled([8, 4, 5])
				priority = shuffled_group + shuffled_group2 + [7]
		7:
			# z7 => [1,2,3],6,5,4,8
			shuffled_group = _bot._shuffled([1, 2, 3])
			priority = shuffled_group + [6, 5, 4, 8]
		8:
			# z8 => [1,2,3],7,6,5,4
			shuffled_group = _bot._shuffled([1, 2, 3])
			priority = shuffled_group + [7, 6, 5, 4]
		_:
			priority = _bot._shuffled([1, 2, 3, 4, 5, 6, 7, 8])

	# Convert from 1-based zone numbers to 0-indexed
	var result: Array[int] = []
	for z in priority:
		result.append(z - 1)
	return result


func _get_crush_zone_indices(turns: int = 1) -> Array[int]:
	## Returns 0-indexed zone indices the bot's monster will advance through.
	## turns=1: this end of turn only. turns=2: this turn + next turn.
	var player := _bot.game_state.players[_bot.bot_player_id]
	var mz := player.monster_zone  # 1-indexed (1-8)
	if mz >= 8:
		return []
	var extra: int = 0
	if _bot.effect_handler:
		extra = _bot.effect_handler.queries.get_extra_end_phase_advance(_bot.bot_player_id)
	var advance_per_turn: int = 1 + extra
	var total_advance: int = advance_per_turn * turns
	var crush_zones: Array[int] = []
	for i in range(1, total_advance + 1):
		var zone_num: int = mz + i
		if zone_num > 8:
			break
		crush_zones.append(zone_num - 1)  # Convert to 0-indexed
	return crush_zones


func _pick_evolve_choice(facts: Array[Dictionary], opponent: PlayerState) -> int:
	## Which of its zones the bot evolves next ("evolves_zone" of each
	## option's facts): the one whose number holds the opponent's battle card
	## with the highest counter power.
	var best_idx: int = 0
	var best_cp: int = -1
	for i in range(facts.size()):
		var zone_card := opponent.get_zone_top_card(facts[i]["evolves_zone"])
		var cp: int = zone_card.get("counter_power", 0)
		if cp > best_cp:
			best_cp = cp
			best_idx = i
	return best_idx


# --- Hand discard ---


func _pick_opponent_zone_target(valid_zones: Array[int], player: PlayerState, opponent: PlayerState, max_rank: int = -1, whose: CardEnums.Whose = CardEnums.Whose.OPPONENTS) -> int:
	## Pick the best opponent zone to destroy/target. `max_rank` (> 0): the
	## prompt's rank cap — only cards at or below it count toward a zone's CP.
	## `whose`: the battle cards a destroy around the zone reaches
	## (DestructionEngine.zone_and_adjacent_refs). The bot's own cards it
	## reaches (its zone 8, from the opponent's zone 8: 4.4.5.2; EBP01-064)
	## are lost: their CP comes off the zone's score. A destroy's target
	## prompt's cards that cannot be destroyed are picked last
	## (prefer_destroyable).
	valid_zones = prefer_destroyable(opponent.player_id, valid_zones)
	var mz := player.monster_zone
	var can_win := mz == 8 or (mz == 7 and _bot.find_invade_card_with_steps(player, 2) >= 0)

	# Near win: clear the invasion path first (z8, then z7). An own zone-8
	# card a destroy also reaches is crushed by the coming advance anyway.
	if can_win:
		for z in _bot.config.destroy_zone_priority_near_win:
			if z in valid_zones:
				return z

	# Priority 1: zone 8 if it's blocking invasion and bot is in z6+
	if mz >= 6 and 7 in valid_zones and opponent.zone_has_battle_card(7):
		return 7

	# Priority 2: destroy the zone with highest CP, less the CP of the bot's
	# own cards the destroy also reaches. Adjacent opponent CP acts as
	# tiebreaker — maximizes value for effects that also hit neighbors.
	# The counted zone CP as of each player's coming counter
	# (counter_numbers' view; a card that cannot engage adds 0).
	var q: EffectQueries = _bot.effect_handler.queries
	var counted: Array[int] = q.in_counter_view(opponent.player_id,
			func() -> Array[int]: return TotalBreakdown.zone_cps(q.totals.cp(opponent.player_id)))
	var own_counted: Array[int] = []
	if whose != CardEnums.Whose.OPPONENTS:
		own_counted = q.in_counter_view(player.player_id,
				func() -> Array[int]: return TotalBreakdown.zone_cps(q.totals.cp(player.player_id)))
	var found := false
	var best_zone: int = valid_zones[0]
	var best_cp: int = 0
	var best_adj_cp: int = 0
	for z in valid_zones:
		var zone_card := opponent.get_zone_top_card(z)
		if zone_card.is_empty():
			continue
		if max_rank > 0 and zone_card.get("rank", 0) > max_rank:
			continue
		# Score only the zones the destroy reaches (the chosen zone is not
		# one of them for YOURS): the chosen zone's opponent CP, less every
		# own card lost; the other opponent zones' CP is the tiebreaker.
		var cp: int = 0
		var adj_cp: int = 0
		for ref in DestructionEngine.zone_and_adjacent_refs(player.player_id, opponent.player_id, z, whose):
			var own := ref.x == player.player_id
			var card := (player if own else opponent).get_zone_top_card(ref.y)
			if card.is_empty():
				continue
			if own:
				# The engine's cap reads field rank (destroy_zone_and_adjacent).
				if max_rank > 0 and q.get_effective_field_rank(card, ref.x) > max_rank:
					continue
				cp -= own_counted[ref.y]
			elif max_rank > 0 and card.get("rank", 0) > max_rank:
				continue
			elif ref.y == z:
				cp += counted[z]
			else:
				adj_cp += counted[ref.y]
		if not found or cp > best_cp or (cp == best_cp and adj_cp > best_adj_cp):
			found = true
			best_cp = cp
			best_adj_cp = adj_cp
			best_zone = z

	# If all valid zones are empty, pick one in the bot's invasion path
	if not found:
		for z_num in range(mz + 1, 9):
			if (z_num - 1) in valid_zones:
				return z_num - 1
		return valid_zones[0]

	return best_zone


func _declared_zone_target(target_player_id: int, valid_zones: Array[int], prompt: String, player: PlayerState, opponent: PlayerState) -> int:
	## The zone the bot's own resolving ability wants (CheckTiming's active
	## card, CardEffect.get_bot_zone_target), or -1: no ability of the bot's
	## is resolving, or its card has no opinion (or names an invalid zone).
	var card: Dictionary = _bot._own_resolving_card()
	var effect := _bot.effect_handler.get_effect(card) if not card.is_empty() else null
	if effect == null:
		return -1
	var pick: int = effect.get_bot_zone_target(player, opponent, card, target_player_id, valid_zones, prompt)
	return pick if pick in valid_zones else -1


func _pick_own_zone_target(valid_zones: Array[int], player: PlayerState) -> int:
	## Pick one of the bot's own zones (for placement, movement, etc.). A
	## destroy's target prompt's cards that cannot be destroyed are picked
	## last (prefer_destroyable); a card that plays itself takes an empty
	## zone when there is one (prefer_empty_for_self_play).
	valid_zones = prefer_destroyable(player.player_id, valid_zones)
	valid_zones = prefer_empty_for_self_play(valid_zones, player)
	var mz := player.monster_zone
	var priority := _bot._get_zone_priority(mz)
	for z in priority:
		if z in valid_zones:
			return z
	return valid_zones[0]


func prefer_empty_for_self_play(valid_zones: Array[int], player: PlayerState) -> Array[int]:
	## While the bot's resolving card asks for the zone to play itself into
	## (CardMover.card_asking_zone, e.g. EBP03-067 Monster X discarded from
	## hand), the empty zones of `valid_zones`, so it overloads none of the
	## bot's cards; every zone when none is empty, or for any other prompt.
	var card: Dictionary = _bot._own_resolving_card()
	if card.is_empty() or _bot.effect_handler.mover.card_asking_zone().get("id", "") != card.get("id"):
		return valid_zones
	var empty: Array[int] = valid_zones.filter(player.is_zone_empty)
	return empty if not empty.is_empty() else valid_zones


func destroyable_zones(target_player_id: int, valid_zones: Array[int]) -> Array[int]:
	## While a destroy's target prompt is open
	## (DestructionEngine.is_destroy_target_prompt_open), the zones of
	## `valid_zones` whose card the destroy can destroy
	## (DestructionEngine.can_destroy_card); every zone otherwise.
	var handler: EffectHandler = _bot.effect_handler
	if handler == null or handler.destruction == null \
			or not handler.destruction.is_destroy_target_prompt_open():
		return valid_zones
	var target: PlayerState = _bot.game_state.players[target_player_id]
	var out: Array[int] = []
	for z in valid_zones:
		if handler.destruction.can_destroy_card(target, target.get_zone_top_card(z)):
			out.append(z)
	return out


func prefer_destroyable(target_player_id: int, valid_zones: Array[int]) -> Array[int]:
	## destroyable_zones, or every zone when none is destroyable. A destroy
	## may target a card that cannot be destroyed (Q804;
	## hunterdurbin/godzilla-sim-issue-tracker#322): the bot does so only
	## when forced (an exact count with nothing else left) or when its own
	## resolving card declares the pick (CardEffect.get_bot_zone_target).
	var destroyable := destroyable_zones(target_player_id, valid_zones)
	return destroyable if not destroyable.is_empty() else valid_zones


func skips_protected_only(target_player_id: int, valid_zones: Array[int], allow_skip: bool) -> bool:
	## A skippable destroy target prompt offering only cards the destroy
	## cannot destroy: the bot declines it, as it picks none of them in a
	## multi-zone up-to prompt.
	return allow_skip and destroyable_zones(target_player_id, valid_zones).is_empty()


# --- Strategy target ---


func _is_valid_destroy_target(opp: PlayerState, zone: int, max_rank: int) -> bool:
	var top := opp.get_zone_top_card(zone)
	if top.is_empty():
		return false
	if max_rank > 0 and top.get("rank", 0) > max_rank:
		return false
	return true
