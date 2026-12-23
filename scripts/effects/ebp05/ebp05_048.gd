extends CardEffect

## EBP05-048: G Ghidorah - Battle Rank 8 (Green)
## If you play this card on top of your battle card with <《Godzilla》> or
## <《MINUS ZERO》>, you may play it from your hand with its rank reduced by 2.
## (After being played, this card is rank 8.)
## If there is a battle card with <《Godzilla》> underneath this card, this
## card gains +5,000 counter power.
##
## Tested: Yes
## Known issues: None
## Edge cases: Played into a zone whose top card is your Godzilla or MINUS
##   ZERO battle card, it always stacks (as EBP03-051 Godzilla Jr.); the −2
##   applies to the play from hand only. Any card in the stack under it counts
##   for the +5,000.
## Rules: Q790 "Q: If multiple referenced cards exist, does the effect apply
##   multiple times (e.g., double or triple)? A: No, it does not. It only
##   checks whether the condition is met or not."
## Interactions: Same model as EBP03-051 (stacks_on_play +
##   get_zone_play_rank_modifier).
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func stacks_on_play(ctx: EffectContext, zone_index: int) -> bool:
	return _zone_hosts_it(ctx, zone_index)


func get_zone_play_rank_modifier(ctx: EffectContext, zone_index: int) -> int:
	return -2 if _zone_hosts_it(ctx, zone_index) else 0


func get_counter_power_modifier(ctx: EffectContext) -> int:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return 0
	for card in ctx.effect_handler.get_cards_under_top(ctx.owner, zone_idx):
		if CardUtils.is_battle(card) and CardUtils.has_trait(card, CardEnums.CardTrait.GODZILLA):
			return 5000
	return 0


func _zone_hosts_it(ctx: EffectContext, zone_index: int) -> bool:
	if zone_index < 0 or zone_index >= 8:
		return false
	var top := ctx.owner.get_zone_top_card(zone_index)
	return CardUtils.is_battle(top) and (CardUtils.has_trait(top, CardEnums.CardTrait.GODZILLA)
			or CardUtils.has_trait(top, CardEnums.CardTrait.MINUS_ZERO))
