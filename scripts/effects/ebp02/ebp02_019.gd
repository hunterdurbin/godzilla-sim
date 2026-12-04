extends CardEffect

## EBP02-019: There is no danger of the creature coming ashore. - Strategy Rank 4 (Red)
## Move 1 battle card in your zones to an unoccupied zone.
## If your monster card invaded this turn, advance your monster card by 1 zone.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["advances_self"]


func on_enter(ctx: EffectContext) -> void:
	# Move 1 battle card to empty zone
	var occupied: Array[int] = ctx.owner.get_battle_card_zone_indices()
	# A card that cannot be moved (EBP05-044) is no choice.
	occupied = ctx.effect_handler.movable_zones(ctx.owner.player_id, occupied)

	if not occupied.is_empty():
		var source: int = await ctx.effect_handler.select_zone_target(
			ctx.owner.player_id, ctx.owner.player_id, occupied,
			tr("STR_EFF_MOVE_BATTLE"), true)
		if source >= 0:
			var empty := ctx.owner.get_empty_zone_indices()
			if not empty.is_empty():
				var dest: int = await ctx.effect_handler.select_zone_target(
					ctx.owner.player_id, ctx.owner.player_id, empty,
					tr("STR_EFF_MOVE_UNOCCUPIED"))
				if dest >= 0:
					ctx.effect_handler.move_zone_stack(ctx.owner, source, dest)

	# If invaded this turn, advance monster by 1
	if ctx.owner.has_invaded_this_turn and ctx.owner.monster_zone < 8:
		ctx.effect_handler.advance_monster_to_zone(ctx.owner.player_id, ctx.owner.monster_zone + 1)
