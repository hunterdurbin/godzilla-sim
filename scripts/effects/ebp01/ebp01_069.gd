extends CardEffect

## EBP01-069: Varan - Battle Rank 4 (White)
## <Awakening6> <Enter> Draw 2 cards, then discard 2 cards. (Active if your monster card
## is in zone 6 or beyond.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


const TRIGGER_FILTERS = {
	"on_enter": {"awakening": 6},
}


func get_bot_tags() -> Array[String]:
	return ["draws_cards"]


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.is_awakening(6)


func on_enter(ctx: EffectContext) -> void:
	ctx.effect_handler.draw_cards(ctx.owner.player_id, 2)
	await ctx.effect_handler.discard_hand_to(ctx.owner.player_id, ctx.owner.hand.size() - 2)
