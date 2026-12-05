extends CardEffect

## EBP02-037: Destoroyah Perfect Form - Battle Rank 8 (Blue)
## <Enter> Draw 2 cards, then discard 2 cards.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["draws_cards"]


func on_enter(ctx: EffectContext) -> void:
	ctx.effect_handler.draw_cards(ctx.owner.player_id, 2)
	await ctx.effect_handler.discard_hand_to(ctx.owner.player_id, ctx.owner.hand.size() - 2)
