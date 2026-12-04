extends CardEffect

## EBP05-023: Mothra Larva(1964) - Battle Rank 2 (Red)
## You may play red battle cards with <《Godzilla》> and red battle cards with
## <《Rodan》> from your hand with their rank reduced by 1. (After being
## played, they return to their original rank.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Only while this card is on top of one of your zones. Two
##   copies in play reduce by 2 (each is its own modifier).
## Rules: None
## Interactions: Enables EBP05-026 / EBP05-029 (no Mothra → do not engage).
## Implementation notes: No official EBP05 rulings yet. Zone battle cards'
##   play-rank modifiers are summed by EffectQueries.get_play_rank_breakdown.


func get_bot_tags() -> Array[String]:
	return ["plays_other_cards"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


func get_play_rank_modifier_for_card(ctx: EffectContext, target_card: Dictionary) -> int:
	if find_zone_of_card(ctx) < 0:
		return 0
	if not CardUtils.is_battle(target_card) or not CardUtils.has_color(target_card, CardEnums.CardColor.RED):
		return 0
	if not CardUtils.has_any_trait(target_card, [CardEnums.CardTrait.GODZILLA, CardEnums.CardTrait.RODAN]):
		return 0
	return -1
