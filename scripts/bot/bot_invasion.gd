extends RefCounted
## Bot invasion decision-making — method bodies moved verbatim from bot_player.gd
## (Phase 7 split); BotPlayer state/methods are reached via `_bot`.
## Weak back-reference: BotPlayer owns this helper strongly, so a strong
## ref back would form an uncollectable RefCounted cycle.

var _bot_ref: WeakRef
var _bot: BotPlayer:
	get:
		return _bot_ref.get_ref()


func _init(bot) -> void:
	_bot_ref = weakref(bot)


## payoff_only: the playstyle would hold this turn (COUNTER; BALANCED below
## its zone gate) — invade only for the invading monster's own payoff
## (has_invasion_payoff), skipping the combo-target and zone schedules.
func _decide_invade(player: PlayerState, opponent: PlayerState, payoff_only: bool = false) -> Array:
	var invade_cards := _bot.rules_engine.get_discardable_cards_for_invade(player, opponent)
	if invade_cards.is_empty():
		return []

	# Skip the discard-only cycle invade — bot shouldn't burn its invade just to
	# cycle a card when no zones can be crossed. The rules engine does allow it
	# (a legal hand-cycle: cost paid, no advancement, no movement triggers), so
	# this could become an opportunistic play — e.g. dumping a dead invade card
	# when the bot would otherwise PASS — but is deliberately skipped for now.
	if player.monster_zone >= 8 and opponent.zone_has_battle_card(7):
		return []

	var mz := player.monster_zone
	var exclude := _bot._get_combo_invasion_excludes()

	# If opponent is in z7/z8 and bot can't win this turn, don't invade — focus on defense.
	# Exception: counter-bait — if combo has counter-retreat path, invade to GET countered.
	if opponent.monster_zone >= 7:
		var combo_cr: bool = _bot._active_combo_plan.get("counter_retreat_path", false)
		if not combo_cr:
			if mz < 7:
				return []
			if mz == 7 and opponent.zone_has_battle_card(7):
				return []

	# Don't advance to z7/z8 unless bot can expect to gain rage >= 2
	# (rage gain ≈ number of monster cards in hand)
	var monsters_in_hand := _bot._count_monster_cards_in_hand(player)

	# Combo invasion preference — target specific zones for combo setup
	var combo_pref := _bot._get_combo_invasion_preference()
	var combo_target: int = combo_pref.get("target_zone", -1)
	var combo_max: int = combo_pref.get("max_zone", -1)
	var combo_steps: int = combo_pref.get("preferred_steps", 0)

	# If combo has a target zone, try to reach it
	if not payoff_only and combo_target > 0 and mz < combo_target:
		var steps_needed: int = combo_target - mz
		if combo_steps > 0:
			var idx := _bot.find_invade_card_with_steps(player, combo_steps, exclude)
			if idx >= 0 and mz + player.hand[idx].get("invasion_icon", 0) <= (combo_max if combo_max > 0 else 99):
				if not _bot._invasion_blocked_by_rage(player, idx, monsters_in_hand):
					return [CardEnums.ActionType.INVADE, {"hand_index": idx}]
		# Try exact steps to reach target
		if steps_needed <= 2:
			var idx := _bot.find_invade_card_with_steps(player, steps_needed, exclude)
			if idx >= 0:
				if not _bot._invasion_blocked_by_rage(player, idx, monsters_in_hand):
					return [CardEnums.ActionType.INVADE, {"hand_index": idx}]

	var inv_idx: int = -1

	if _bot.playstyle == _bot.Playstyle.INVASION:
		# Aggressive: invade at any zone, prefer 2-step then any
		inv_idx = _bot.find_invade_card_with_steps(player, 2, exclude)
		if inv_idx < 0:
			inv_idx = _bot._find_best_invade_card(player, exclude)
		# Respect combo max_zone: don't overshoot
		if inv_idx >= 0 and combo_max > 0:
			var would_reach: int = mz + player.hand[inv_idx].get("invasion_icon", 0)
			if would_reach > combo_max:
				inv_idx = -1
		if inv_idx >= 0:
			if not _bot._invasion_blocked_by_rage(player, inv_idx, monsters_in_hand):
				return [CardEnums.ActionType.INVADE, {"hand_index": inv_idx}]
	elif not payoff_only:
		# Balanced: conservative invade path
		# Zone 6 → z7 for win setup
		if mz == 6:
			inv_idx = _bot.find_invade_card_with_steps(player, 1, exclude)
			if inv_idx >= 0 and not _bot._invasion_blocked_by_rage(player, inv_idx, monsters_in_hand):
				return [CardEnums.ActionType.INVADE, {"hand_index": inv_idx}]
		# z1→z3 (2-step), z3→z4 (1 or 2-step), z4→z6 (2-step)
		if mz == 1 or mz == 4:
			inv_idx = _bot.find_invade_card_with_steps(player, 2, exclude)
		elif mz == 3:
			inv_idx = _bot.find_invade_card_with_steps(player, 1, exclude)
			if inv_idx < 0:
				inv_idx = _bot.find_invade_card_with_steps(player, 2, exclude)
		# z7+: invade aggressively
		elif mz >= 7:
			inv_idx = _bot._find_best_invade_card(player, exclude)
		# Respect combo max_zone: don't overshoot
		if inv_idx >= 0 and combo_max > 0:
			var would_reach: int = mz + player.hand[inv_idx].get("invasion_icon", 0)
			if would_reach > combo_max:
				inv_idx = -1
		if inv_idx >= 0:
			if not _bot._invasion_blocked_by_rage(player, inv_idx, monsters_in_hand):
				return [CardEnums.ActionType.INVADE, {"hand_index": inv_idx}]

	# Off schedule, invade when the invasion itself fires the invading
	# monster's ability (hunterdurbin/godzilla-sim-issue-tracker#61).
	# A <Base> strategy in play holds it, as it holds BALANCED's schedule.
	if _bot.playstyle != _bot.Playstyle.INVASION and _bot.config.invade_for_payoff \
			and not player.has_strategy_in_play_matching(CardUtils.is_base) \
			and has_invasion_payoff(player, opponent):
		inv_idx = _find_payoff_invade_card(player, exclude, monsters_in_hand)
		if inv_idx >= 0 and not _payoff_fires_with(player, opponent, inv_idx):
			inv_idx = -1
		if inv_idx >= 0 and combo_max > 0 \
				and mz + int(player.hand[inv_idx].get("invasion_icon", 0)) > combo_max:
			inv_idx = -1
		if inv_idx >= 0:
			return [CardEnums.ActionType.INVADE, {"hand_index": inv_idx}]

	return []


func has_invasion_payoff(player: PlayerState, opponent: PlayerState) -> bool:
	## True when invading now fires an ability of the invading monster: a
	## <When Invading> one it can fulfil (bot_can_fulfill_on_when_invading),
	## or one that needs this turn's invasion (bot_wants_invasion, e.g.
	## EBP05-001). Only the invading monster's own <When Invading> ability
	## triggers on an invasion (TriggerDispatcher).
	if _bot.effect_handler == null:
		return false
	var effect := _bot.effect_handler.get_effect(player.current_monster)
	if effect == null:
		return false
	if effect.bot_wants_invasion(player, opponent):
		return true
	var triggers: Array = _bot._TriggerMap.TRIGGERS.get(player.current_monster.get("effect_script", ""), [])
	return "on_when_invading" in triggers \
			and effect.bot_can_fulfill_on_when_invading(player, opponent, _bot.effect_handler)


func _payoff_fires_with(player: PlayerState, opponent: PlayerState, inv_idx: int) -> bool:
	## Whether has_invasion_payoff's payoff still fires when hand card
	## `inv_idx` is the cost: the hint was asked before a cost was picked.
	var effect := _bot.effect_handler.get_effect(player.current_monster)
	return effect.bot_wants_invasion(player, opponent) \
			or effect.bot_can_fulfill_with_invasion_cost(player, opponent, player.hand[inv_idx])


func _find_payoff_invade_card(player: PlayerState, exclude: Array, monsters_in_hand: int) -> int:
	## The cost for a payoff invasion: the biggest-icon cost the invading
	## monster prefers (its effect may need it, e.g. EBP05-015), else the
	## biggest icon (_find_best_invade_card). When the rage guard refuses
	## that card (_invasion_blocked_by_rage), an Invade 1 card from the same
	## pool (preferred costs only, when one was preferred); -1 if none fits.
	var block1 := _is_invade1_cost_blocked(player)
	var prefers := invasion_cost_preference(player)
	var preferred: int = -1
	for i in range(player.hand.size()):
		if i in exclude or _is_cancelled_cost(i) or not prefers.is_valid() or not prefers.call(i):
			continue
		var icon: int = player.hand[i].get("invasion_icon", 0)
		if icon <= 0 or (block1 and icon == 1):
			continue
		if preferred < 0 or icon > int(player.hand[preferred].get("invasion_icon", 0)):
			preferred = i
	var idx := preferred if preferred >= 0 else _find_best_invade_card(player, exclude)
	if idx < 0 or not _invasion_blocked_by_rage(player, idx, monsters_in_hand):
		return idx
	if block1:
		return -1
	for i in range(player.hand.size()):
		if i in exclude or _is_cancelled_cost(i) or player.hand[i].get("invasion_icon", 0) != 1:
			continue
		if preferred >= 0 and not prefers.call(i):
			continue
		if not _invasion_blocked_by_rage(player, i, monsters_in_hand):
			return i
	return -1


func _invasion_blocked_by_rage(player: PlayerState, inv_idx: int, monsters_in_hand: int) -> bool:
	# Don't advance to z7/z8 unless bot has enough rage potential (>= 2 monster cards)
	# If already at z7+, always allow (trying to win)
	if player.monster_zone >= 7:
		return false
	# A monster card paid as the invasion cost (a 《MINUS ZERO》 one for
	# EBP05-015 / -017 / -019) leaves the hand: it gains no Rage later.
	var rage_potential := monsters_in_hand
	if CardUtils.is_monster(player.hand[inv_idx]):
		rage_potential -= 1
	var steps: int = player.hand[inv_idx].get("invasion_icon", 1)
	if player.monster_zone + steps >= 7 and rage_potential < 2:
		return true
	return false


func _count_invade_cards_with_steps(player: PlayerState, steps: int) -> int:
	var count: int = 0
	for card in player.hand:
		if card.get("invasion_icon", 0) == steps:
			count += 1
	return count


func _find_worst_invade_card(indices: Array, player: PlayerState) -> int:
	# Find the card with the lowest invasion icon (worst for invading)
	var worst_idx: int = indices[0]
	var worst_icon: int = player.hand[worst_idx].get("invasion_icon", 0)
	for i in indices:
		var icon: int = player.hand[i].get("invasion_icon", 0)
		if icon < worst_icon:
			worst_icon = icon
			worst_idx = i
	return worst_idx


func _find_best_invade_card(player: PlayerState, exclude: Array = []) -> int:
	# Prefer 2-step invasion cards, then 1-step
	var block1 := _bot._is_invade1_cost_blocked(player)
	var best_idx: int = -1
	var best_icon: int = 0
	for i in range(player.hand.size()):
		if i in exclude or _is_cancelled_cost(i):
			continue
		var icon: int = player.hand[i].get("invasion_icon", 0)
		# Invade 1 cards are unusable while the opponent blocks them as cost
		# (e.g. EBP04-029 Gigan R3) — picking one would just cancel and re-loop.
		if block1 and icon == 1:
			continue
		if icon > best_icon:
			best_icon = icon
			best_idx = i
	# Same icon, but this cost fires the invading monster's effect (EBP05-015).
	return _swap_to_preferred_cost(player, best_idx, exclude)


func _is_cancelled_cost(hand_idx: int) -> bool:
	## An invasion with this cost was cancelled this main phase.
	return _bot.is_play_cancelled(CardEnums.ActionType.INVADE, {"hand_index": hand_idx})


func _is_invade1_cost_blocked(player: PlayerState) -> bool:
	## True when the opponent prevents this player from spending Invade 1 cards as
	## invasion cost (EBP04-029 Gigan R3). The bot must treat invasion_icon == 1
	## cards as non-invadable, or it loops forever trying a move ActionHandler
	## immediately cancels.
	return _bot.effect_handler != null and _bot.effect_handler.queries.is_invade1_cost_blocked(player.player_id)


func _is_last_two_step_card(player: PlayerState, hand_idx: int) -> bool:
	## Returns true if this is the only 2-step invasion card in hand.
	if not _bot._combos.is_empty() and player.hand[hand_idx].get("invasion_icon", 0) >= 2:
		var count: int = 0
		for card in player.hand:
			if card.get("invasion_icon", 0) >= 2:
				count += 1
		return count <= 1
	return false


# --- Zone target ---


func find_invade_card_with_steps(player: PlayerState, steps: int, exclude: Array = []) -> int:
	## The first hand card with at least `steps` invasion icons — or, with the
	## same icon count as that card, the first one the invading monster
	## prefers as the cost (_swap_to_preferred_cost).
	var block1 := _bot._is_invade1_cost_blocked(player)
	var first: int = -1
	for i in range(player.hand.size()):
		if i in exclude or _is_cancelled_cost(i):
			continue
		var icon: int = player.hand[i].get("invasion_icon", 0)
		# Skip Invade 1 cards when the opponent blocks them as invasion cost — they
		# can't actually be played, so returning one just loops (EBP04-029 Gigan R3).
		if block1 and icon == 1:
			continue
		if icon >= steps:
			first = i
			break
	return _swap_to_preferred_cost(player, first, exclude)


func _swap_to_preferred_cost(player: PlayerState, picked: int, exclude: Array) -> int:
	## `picked`, or the first later hand card with its icon count that the
	## invading monster prefers as the cost (invasion_cost_preference) —
	## unless the rage guard passes `picked` and refuses that card (a monster
	## card paid as the cost no longer counts, _invasion_blocked_by_rage).
	if picked < 0:
		return picked
	var prefers := invasion_cost_preference(player)
	if not prefers.is_valid() or prefers.call(picked):
		return picked
	var icon: int = player.hand[picked].get("invasion_icon", 0)
	var monsters := _bot._count_monster_cards_in_hand(player)
	var picked_blocked := _invasion_blocked_by_rage(player, picked, monsters)
	for i in range(picked + 1, player.hand.size()):
		if i in exclude or _is_cancelled_cost(i) \
				or player.hand[i].get("invasion_icon", 0) != icon or not prefers.call(i):
			continue
		if picked_blocked or not _invasion_blocked_by_rage(player, i, monsters):
			return i
	return picked


func invasion_cost_preference(player: PlayerState) -> Callable:
	## A predicate (hand_idx: int) -> bool: discarding that hand card as the
	## invasion cost makes the invading monster's own effect fire
	## (CardEffect.bot_prefers_invasion_cost, e.g. EBP05-015/-017 want a
	## 《MINUS ZERO》 card). One effect lookup per call, the hint asked only
	## for the cards the caller weighs; an invalid Callable when the
	## monster has no effect.
	if _bot.effect_handler == null:
		return Callable()
	var effect := _bot.effect_handler.get_effect(player.current_monster)
	if effect == null:
		return Callable()
	var opponent := _bot.primary_opponent(player.player_id)
	var handler := _bot.effect_handler
	return func(hand_idx: int) -> bool:
		return effect.bot_prefers_invasion_cost(player, opponent, player.hand[hand_idx], handler)


# --- Confirmation ---
