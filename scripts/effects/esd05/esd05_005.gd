extends CardEffect

## ESD05-005: Engineered Future - Strategy Rank 6 (White)
## <Destroy> 3 of your battle cards in your zones, starting with the lowest
## rank. If you <Destroy> 3 cards this way, play 1 battle card with the highest
## rank from your discard pile.
##
## Tested: Yes
## Known issues: None
## Edge cases:
##   - The owner always marks the cards (multi-zone prompt, picks turn red),
##     even when the choice is forced. Only the lowest-rank unpicked cards are
##     pickable (ZoneSelectConstraints.lowest_first, effective field rank); a
##     higher rank unlocks once the lower rank is fully marked.
##   - Fewer than 3 battle cards → mark them all; they're destroyed and
##     nothing is played.
##   - Cards that can't be destroyed stay IN the ordering (they can be the
##     lowest rank) — marking one spends a slot, it survives, and with fewer
##     than 3 truly destroyed the play-back doesn't happen. (As of ESD05 every
##     printed protection is "by your opponent's effects", so none stops this
##     card; the path exists for future cards.)
##   - A replacement effect (e.g. "put this on the bottom of your deck
##     instead" — ESD01-011/012, EBP03-041, ESC01-004) resolves immediately;
##     that card wasn't destroyed, so it doesn't count. Tokens (Crystals)
##     destroyed this way DO count.
##   - EC-2 (comprehensive_rules/edge-cases.md, a question for a judge): the
##     only highest-rank card can't be played: EBP04-067, which can only be
##     played in zone 8, while zone 8 is not available, or EBP01-073 with 7 or
##     fewer monster cards in the discard pile (Q215: "Q: Even when played by
##     another effect or swapped with a card in hand, must this card still meet
##     its appearance conditions? A: Yes, it does."; the monster cards this
##     effect sent there count). Assumed: nothing is played and it stays in
##     the discard pile; it is still the highest rank there, so a lower card
##     does not qualify. If another card shares that rank, only that one is
##     offered. Rests on EC-1 (ebp04_067.gd) and Q269 (EBP02-055): "Q: If there
##     is a mandatory effect to “play” a card and another effect that says it
##     “cannot be played,” what happens? A: It cannot be played. In general,
##     “cannot” takes priority." (it does not say whether another card is
##     chosen instead), and rule 1.3.2: "If anything attempts to make a player
##     do something they cannot perform, nothing happens." None of Q668–Q672,
##     Q706 and Q707 below covers it.
## Rules: Automatic abilities triggered by the batch (revenge, ally /
##   opponent zone-card-destroyed, EBP04-067's leave link) enter standby and
##   resolve at the check timing after the whole effect — i.e. after the
##   play-back (10.4.3). Replacement effects resolve mid-destruction.
##   Official Q&A: Q668 "Q: If there are four cards with the lowest rank, can
##   I choose which one to destroy? A: Yes, you can choose." Q669 "Q: For
##   example, in a situation where there are two rank 2 battle cards, along
##   with one rank 3 card and one rank 4 card, can I choose which ones to
##   destroy? A: No, you cannot choose in that situation. The two rank 2 cards
##   and one rank 3 card (3 cards total) must be destroyed." Q670: with only
##   one or two battle cards, they are simply destroyed. Q671 "Q: Does
##   【Revenge】 activate when a card is destroyed by this effect? A: Yes, it
##   activates." Q672 "Q: Which is performed first: 【Revenge】 activated by
##   destruction from this effect, or playing a battle card when 3 cards are
##   destroyed by this effect? A: Playing a battle card via this card happens
##   first." Q706 "Q: When counting the number of battle cards in a zone, do
##   cards underneath stacked cards also count? A: No, they are not included.
##   Cards stacked underneath are not considered to be in the zone." Q707 "Q:
##   You used a destroy effect on a battle card with an ability such as “When
##   this card is 【Destroy】ed, place it on the bottom of your deck instead.”
##   Is the 【Destroy】 itself considered to have been performed? A: No, the
##   【Destroy】 is not performed. Therefore, for example, effects of cards with
##   conditions such as “if you 【Destroy】,” “when you 【Destroy】,” or “whenever
##   it is 【Destroy】ed” do not activate afterward either."
## Interactions: Cards this destroys are already in the discard pile when the
##   highest-rank card is chosen, so they're eligible.
## Implementation notes: destroy_zones_reporting_destroyed reports only true
##   destructions; its triggers queue behind this active effect like any
##   destroy_zones call.

const _TriggerMap = preload("res://scripts/effects/trigger_map.gd")

const DESTROY_COUNT := 3


func get_bot_tags() -> Array[String]:
	return ["plays_from_discard"]


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## Cast only when the forced lowest-rank 3 will all really be destroyed
	## and the play-back (`_play_back_rank` of the discard pile as it will be
	## by then) beats the best of what we're giving up. Weighs the zones by
	## printed rank. A card's own play condition is read as things stand: a
	## monster card the destroyed stacks would add for EBP01-073 is not counted,
	## so the bot may hold back but never casts for a card it could not play.
	var zones := owner.get_battle_card_zone_indices()
	if zones.size() < DESTROY_COUNT:
		return false
	var cards: Array[Dictionary] = []
	for zi in zones:
		cards.append(owner.get_zone_top_card(zi))
	cards.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("rank", 0)) < int(b.get("rank", 0)))
	var cutoff: int = int(cards[DESTROY_COUNT - 1].get("rank", 0))
	var best_given_up: int = 0
	for card in cards:
		if int(card.get("rank", 0)) > cutoff:
			break
		# Anything that might not die (or protects others) can stall the 3 —
		# any card in the cutoff tier could be among the marked ones.
		if _may_resist_destruction(card):
			return false
		best_given_up = maxi(best_given_up, int(card.get("rank", 0)))
	for card in cards:
		if _protects_others(card):
			return false
	if _protects_others(owner.current_monster):
		return false
	for card in owner.strategy_zones:
		if _protects_others(card):
			return false
	# The destroyed stacks reach the discard pile before the play-back: those
	# below the cutoff rank for sure; of those at it, all or an unknown few.
	var pile: Array[Dictionary] = owner.discard_pile.duplicate()
	var at_cutoff: Array[Array] = []
	var below: int = 0
	for zi in zones:
		var stack: Array = owner.get_zone_stack(zi)
		var rank: int = int(owner.get_zone_top_card(zi).get("rank", 0))
		if rank < cutoff:
			pile.append_array(CardMover.discarded_of(stack))
			below += 1
		elif rank == cutoff:
			at_cutoff.append(CardMover.discarded_of(stack))
	if below + at_cutoff.size() == DESTROY_COUNT:
		for stack: Array in at_cutoff:
			pile.append_array(stack)
		at_cutoff.clear()
	if _play_back_rank(pile, owner.player_id, effect_handler) <= best_given_up:
		return false
	for stack: Array in at_cutoff:
		if _play_back_rank(pile + stack, owner.player_id, effect_handler) <= best_given_up:
			return false
	return true


func on_enter(ctx: EffectContext) -> void:
	var handler: EffectHandler = ctx.effect_handler
	var pid: int = ctx.owner.player_id
	var zones := ctx.owner.get_battle_card_zone_indices()
	if zones.is_empty():
		return
	var weights: Dictionary = {}
	for zi in zones:
		weights[zi] = ctx.field_rank(ctx.owner.get_zone_top_card(zi), pid)
	var constraints := ZoneSelectConstraints.lowest_first(weights)
	var count: int = mini(DESTROY_COUNT, zones.size())

	var picked: Array[int] = await handler.select_zones_target(
		pid, pid, zones, count, tr("STR_EFF_ESD05_005_DESTROY_PROMPT"), false, constraints)
	if not _is_legal_pick(picked, zones, count, constraints):
		picked = _forced_pick(zones, count, constraints)  # Defensive

	var destroyed: Array[Dictionary] = await handler.destroy_zones_reporting_destroyed(ctx.owner, picked)
	if destroyed.size() >= DESTROY_COUNT:
		await _play_highest_from_discard(ctx)


func _play_highest_from_discard(ctx: EffectContext) -> void:
	var top_rank := _highest_rank(ctx.owner.discard_pile)
	if top_rank < 0:
		return
	var found := await ctx.effect_handler.search_discard(
		ctx.owner.player_id,
		func(card: Dictionary) -> bool:
			return _can_play_back(card, top_rank, ctx.owner.player_id, ctx.effect_handler),
		tr("STR_EFF_ESD05_005_PLAY_PROMPT"),
		false)
	if found.is_empty():
		return
	await ctx.effect_handler.play_from_discard(ctx.owner.player_id, found)


func _highest_rank(pile: Array[Dictionary]) -> int:
	## The highest rank among `pile`'s battle cards, playable or not (EC-2);
	## -1 for none.
	var top_rank: int = -1
	for card in pile:
		if CardUtils.is_battle(card):
			top_rank = maxi(top_rank, int(card.get("rank", 0)))
	return top_rank


func _can_play_back(card: Dictionary, top_rank: int, player_id: int, handler: EffectHandler) -> bool:
	## Whether the play-back may choose `card`: a battle card of the pile's
	## highest rank that may be played: its own play condition met, on the
	## live discard pile, and a zone open to it (EC-2). Without a handler (a
	## bot hint asked with none) every card counts as playable.
	return CardUtils.is_battle(card) and int(card.get("rank", 0)) == top_rank \
			and (handler == null or not handler.legal_play_zones(player_id, card).is_empty())


func _play_back_rank(pile: Array[Dictionary], player_id: int, handler: EffectHandler) -> int:
	## The rank the play-back would put in play from `pile`; -1 when it would
	## play nothing.
	var top_rank := _highest_rank(pile)
	for card in pile:
		if _can_play_back(card, top_rank, player_id, handler):
			return top_rank
	return -1


func _is_legal_pick(picked: Array[int], zones: Array[int], count: int, constraints: Dictionary) -> bool:
	if picked.size() != count:
		return false
	var seen := {}
	for z in picked:
		if z not in zones or seen.has(z):
			return false
		seen[z] = true
	return ZoneSelectConstraints.is_valid(constraints, picked)


func _forced_pick(zones: Array[int], count: int, constraints: Dictionary) -> Array[int]:
	var out: Array[int] = []
	while out.size() < count:
		var added: bool = false
		for z in zones:
			if z not in out and ZoneSelectConstraints.can_add(constraints, out, z):
				out.append(z)
				added = true
				break
		if not added:
			break
	return out


func _may_resist_destruction(card: Dictionary) -> bool:
	return _hook_applies_to_own_effects(card, "can_be_destroyed") \
		or _hook_applies_to_own_effects(card, "on_would_be_destroyed")


func _protects_others(card: Dictionary) -> bool:
	return _hook_applies_to_own_effects(card, "protects_card_from_destruction")


func _hook_applies_to_own_effects(card: Dictionary, method_name: String) -> bool:
	## True when `card` implements a destroy-gate hook that isn't limited to
	## the opponent's effects ("caused_by_opponent") — i.e. it can stop or
	## replace a destruction this card causes on its own board.
	if card.is_empty():
		return false
	var path: String = str(card.get("effect_script", ""))
	var triggers: Array = _TriggerMap.TRIGGERS.get(path, [])
	if not triggers.has(method_name):
		return false
	var script_res := load(path) as GDScript
	if script_res == null:
		return true
	# A query virtual declares one ability (TriggerGate.validate).
	var abilities: Array = EffectRegistry.declared_abilities(script_res).get(method_name, [{}])
	var ability: Dictionary = abilities[0] if not abilities.is_empty() else {}
	return not bool(ability.get("caused_by_opponent", false))
