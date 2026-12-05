extends CardEffect

## EBP05-051: Find the Anomaly! - Strategy Rank 1 (Red)
## Send the top card of your deck to your discard pile. If it is a battle
## card whose rank is less than or equal to the number of the zone your
## monster card is in, play it.
##
## Tested: Yes
## Known issues: None
## Edge cases: The play is mandatory; the owner picks a legal zone. The rank
##   is the card's printed rank (it is in the discard pile). An empty deck
##   sends nothing. No legal zone → the card stays in the discard pile.
## Rules: None
## Interactions: None
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["mill_self", "plays_from_discard"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func on_enter(ctx: EffectContext) -> void:
	var milled := await ctx.mill_one()
	if milled.is_empty() or not CardUtils.is_battle(milled) \
			or int(milled.get("rank", 0)) > ctx.owner.monster_zone:
		return
	await ctx.effect_handler.play_from_discard(ctx.owner.player_id, milled)
