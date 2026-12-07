extends CardEffect

## EBP03-019: Mothra(larva)(1996) - Monster Rank 2 (Blue)
## When you successfully counter your opponent’s monster card, if you have a card with
## <Base> in play, increase this card’s <Rage> by 2.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_threat"]


func on_counter_success(ctx: EffectContext) -> void:
	if not ctx.owner.has_strategy_in_play_matching(CardUtils.is_base):
		return
	ctx.effect_handler.gain_rage(ctx.owner.player_id, 2, ctx.card_data.get("id", ""))
