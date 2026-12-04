extends CardEffect

## EBP02-010: King Caesar(2004) - Battle Rank 2 (Red)
## <Enter> Move 1 of your other battle cards in your zones to an unoccupied zone.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func on_enter(ctx: EffectContext) -> void:
	var card_id: String = ctx.card_data.get("id", "")
	var occupied: Array[int] = ctx.owner.get_battle_card_zone_indices_matching(
		func(c: Dictionary) -> bool: return c.get("id", "") != card_id)
	# A card that cannot be moved (EBP05-044) is no choice.
	occupied = ctx.effect_handler.movable_zones(ctx.owner.player_id, occupied)

	if occupied.is_empty():
		return

	var source: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, occupied,
		tr("STR_EFF_MOVE_BATTLE"), true)
	if source < 0:
		return

	var empty := ctx.owner.get_empty_zone_indices()
	if empty.is_empty():
		return

	var dest: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, empty,
		tr("STR_EFF_MOVE_UNOCCUPIED"))
	if dest < 0:
		return

	ctx.effect_handler.move_zone_stack(ctx.owner, source, dest)
