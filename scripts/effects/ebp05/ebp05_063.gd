extends CardEffect

## EBP05-063: Destruction Beam - Strategy Rank 4 (Green)
## <Destroy> 1 of your opponent's lowest-rank battle cards.
##
## Tested: Yes
## Known issues: None
## Edge cases: The lowest rank is the lowest current field rank among all
##   of the opponent's battle cards; the owner picks one of those. A
##   lowest-rank card that cannot be destroyed is no choice, and a higher
##   one is not offered instead (as EBP03-067). Mandatory, not "up to".
## Rules: None
## Interactions: Destroy protection (EBP05-040, EBP01-080, …).
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func bot_can_fulfill_on_enter(_owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return not opponent.get_battle_card_zone_indices().is_empty()


func on_enter(ctx: EffectContext) -> void:
	var opp_id: int = ctx.opponent.player_id
	var lowest: int = -1
	for zi in ctx.opponent.get_battle_card_zone_indices():
		var rank: int = ctx.field_rank(ctx.opponent.get_zone_top_card(zi), opp_id)
		if lowest < 0 or rank < lowest:
			lowest = rank
	if lowest < 0:
		return
	await ctx.effect_handler.destroy_zone_target(
		ctx.owner.player_id, ctx.opponent,
		func(card: Dictionary) -> bool: return ctx.field_rank(card, opp_id) == lowest,
		tr("STR_EFF_EBP05_063_PROMPT"))
