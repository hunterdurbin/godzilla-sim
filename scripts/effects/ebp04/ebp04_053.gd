extends CardEffect
## EBP04-053: M.O.G.U.E.R.A. - Battle Rank 7 (Blue)
## <Enter> Choose 2 battle cards in your zones: you may swap their positions.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: Q596 "Q: Is this effect mandatory? A: Yes." — the ability always
##   resolves; the swap itself stays optional ("入れ替えてよい", "you may swap"). Choosing
##   2 cards and not swapping changes nothing, so one skippable first prompt covers both.
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["zone_dependent"]


func on_enter(ctx: EffectContext) -> void:
	var occupied: Array[int] = ctx.owner.get_battle_card_zone_indices()
	# A card that cannot be moved (EBP05-044) is no choice.
	occupied = ctx.effect_handler.movable_zones(ctx.owner.player_id, occupied)
	if occupied.size() < 2:
		return

	var zone_a: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, occupied,
		tr("STR_EFF_SWAP_FIRST_OR_SKIP"), true)
	if zone_a < 0:
		return

	var remaining: Array[int] = occupied.filter(func(z): return z != zone_a)
	if remaining.is_empty():
		return

	var zone_b: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, remaining,
		tr("STR_EFF_SWAP_SECOND"))
	if zone_b < 0:
		return

	ctx.effect_handler.swap_zones(ctx.owner, zone_a, zone_b)
