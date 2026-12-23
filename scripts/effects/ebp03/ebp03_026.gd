extends CardEffect

## EBP03-026: Mothra(imago)(2001) - Monster Rank 3 (Green)
## <Your Turn> If there are 3 or more cards under this card, reduce the rank of all
## battle cards in your opponent’s zones by 2.
## <Enter> You may place 2 monster cards from your discard pile under this card. If you
## do, reduce your opponent’s <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	if not opponent_rage_reducible_now(owner, opponent, effect_handler):
		return false
	var monster_count := 0
	for card in owner.discard_pile:
		if CardUtils.is_monster(card):
			monster_count += 1
			if monster_count >= 2:
				return true
	return false


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS, CardEnums.EffectCategory.ACTIVATED]


func get_opponent_field_rank_modifier(ctx: EffectContext) -> int:
	if ctx.is_opponent_turn():
		return 0
	if not ctx.has_monster_stack(3):
		return 0
	return -2


func on_enter(ctx: EffectContext) -> void:
	# Place exactly 2 monster cards from discard under this card (or skip entirely)
	var monsters: Array[Dictionary] = []
	for card in ctx.owner.discard_pile:
		if CardUtils.is_monster(card):
			monsters.append(card)

	if monsters.size() < 2:
		return

	var selected: Array[Dictionary] = await ctx.effect_handler.select_cards_from_pool(
		ctx.owner.player_id, monsters, ctx.owner.discard_pile.duplicate(),
		tr("STR_EFF_EBP03_026_SELECT"), 2)

	if selected.is_empty():
		return

	# select_cards_from_pool maps picks to the canonical discard dicts.
	ctx.effect_handler.place_cards_under_monster(ctx.owner.player_id, selected)

	# Reduce opponent rage by 1
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
