extends CardEffect

## ESD05-002: King Ghidorah(1991) - Monster Rank 4 (Green)
## <Enter> Send the top card of your main deck to your discard pile. When you
## do so, <Destroy> any number of your opponent's battle cards that add up to
## the discarded card's rank or less.
##
## Tested: Yes
## Known issues: None
## Edge cases: Empty deck → nothing milled, nothing destroyed.
## Rules: Q666 "Q: Specifically, how can I choose and destroy cards for an
##   effect that says, "Choose any number of cards in your opponent's zones
##   whose total rank is less than or equal to the rank of the discarded card,
##   and destroy them"? A: You choose battle cards to destroy so that their
##   total rank is equal to or less than the rank of the card discarded from
##   your deck, and then destroy them. For example, if the card discarded from
##   your deck is rank 7, any combination is valid as long as the total is 7
##   or less—so you can choose options such as "destroy one rank 6 card," or
##   "destroy one rank 3 card and one rank 4 card (2 cards total)," or
##   "destroy five rank 1 cards and one rank 2 card (6 cards total)."" Q667
##   "Q: Can you choose not to destroy? A: Yes. Since it specifies “any
##   number,” you may choose freely."
## Interactions: None
## Implementation notes: Budget = the milled card's printed rank; the pick
##   loop is EffectHandler.destroy_zones_within_rank_budget.


func get_bot_tags() -> Array[String]:
	return ["destroys_zone", "mill_self"]


func bot_can_fulfill_on_enter(_owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return not opponent.get_battle_card_zone_indices().is_empty()


func on_enter(ctx: EffectContext) -> void:
	var milled := await ctx.mill_one()
	if milled.is_empty():
		return
	await ctx.effect_handler.destroy_zones_within_rank_budget(
		ctx.owner.player_id, ctx.opponent, int(milled.get("rank", 0)))
