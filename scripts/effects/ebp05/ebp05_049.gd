extends CardEffect

## EBP05-049: Mecha-King Ghidorah - Battle Rank 23 (Green)
## You may play this card from your hand with its rank reduced by 2 for each
## card with <《King Ghidorah》> in your discard pile that is not rank 23.
## (After being played, this card is rank 23.)
## <Awakening 6> This card gains +5,000 counter power. (Active if your monster
## card is in zone 6 or beyond.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Any card type counts (monster, battle, strategy).
## Rules: Q759 "Q: What is the 【Awakening】 icon? A: This icon indicates an
##   ability that becomes active when your monster card is in or beyond a
##   specified zone. For example, with 【Awakening 6】, it is active if your
##   monster is in Zone 6, 7, or 8."
## Interactions: Same reduction as EBP02-068.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_play_rank_modifier_for_card(ctx: EffectContext, target_card: Dictionary) -> int:
	if target_card.get("id") != ctx.card_data.get("id"):
		return 0
	var count: int = 0
	for card in ctx.owner.discard_pile:
		if int(card.get("rank", 0)) != 23 and CardUtils.has_trait(card, CardEnums.CardTrait.KING_GHIDORAH):
			count += 1
	return -2 * count


func get_counter_power_modifier(ctx: EffectContext) -> int:
	return 5000 if ctx.is_awakening(6) else 0
