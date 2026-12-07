extends CardEffect

## EBP03-015: Godzilla(2002) - Monster Rank 2 (Blue)
## Whenever you discard a battle card from your hand, reduce your opponent’s <Rage> by
## 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


const ON_HAND_CARD_DISCARDED_ABILITIES := [{"card_type": "battle"}]
func on_hand_card_discarded(ctx: EffectContext, _discarded_card: Dictionary) -> void:
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1, ctx.owner.player_id)
