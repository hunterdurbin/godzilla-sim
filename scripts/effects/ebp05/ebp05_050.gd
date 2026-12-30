extends CardEffect

## EBP05-050: Godzilla(2026) - Battle Rank 8 (White)
## For each card named “Heat Ray” you have in play, this card gains +5000
## counter power.
## <Dominate> If you have 5 or more cards with 《MINUS ZERO》 in your discard
## pile, you can play this card from your hand with its rank reduced by 2.
## (Active if your monster card is in the same zone as or a zone ahead of
## your opponent's monster card. After being played, this card is rank 8.)
##
## Tested: Yes
## Known issues: None
## Edge cases: 「Heat Ray」 (EBP05-066) is a strategy card: your strategy
##   zones count, by name (as EBP01-074).
## Rules: <Dominate> (12.10).
##   Official Q&A: Q723 "Q: Do you also count “Heat Ray” cards that are
##   outside the strategy zones? A: No, you do not."
## Interactions: EBP05-066 Heat Ray.
## Implementation notes: None


const HEAT_RAY := "Heat Ray"


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func bot_can_fulfill_counter_power(owner: PlayerState, _opponent: PlayerState) -> bool:
	return _heat_rays(owner) > 0


func get_counter_power_modifier(ctx: EffectContext) -> int:
	return 5000 * _heat_rays(ctx.owner)


func get_play_rank_modifier_for_card(ctx: EffectContext, target_card: Dictionary) -> int:
	if target_card.get("id") != ctx.card_data.get("id") or not ctx.is_dominate():
		return 0
	var minus_zero := CardUtils.count(ctx.owner.discard_pile,
			func(card: Dictionary) -> bool: return CardUtils.has_trait(card, CardEnums.CardTrait.MINUS_ZERO))
	return -2 if minus_zero >= 5 else 0


static func _heat_rays(owner: PlayerState) -> int:
	return CardUtils.count(owner.strategy_zones,
			func(sz_card: Variant) -> bool: return sz_card is Dictionary and sz_card.get("name", "") == HEAT_RAY)
