extends CardEffect

## EBP02-019: There is no danger of the creature coming ashore. - Strategy Rank 4 (Red)
## Move 1 battle card in your zones to an unoccupied zone.
## If your monster card invaded this turn, advance your monster card by 1 zone.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: "Move 1 battle card" (JA 「移動させる」) has no optional wording, so neither
##   prompt offers a skip; with no battle card or no unoccupied zone the move does
##   nothing and the advance still resolves — as Q257 rules for EBP02-010's identical
##   move: "Q: What happens if there are no empty zones or no other battle cards?
##   A: Nothing happens."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["advances_self"]


func on_enter(ctx: EffectContext) -> void:
	# Move 1 battle card to empty zone
	var occupied: Array[int] = ctx.owner.get_battle_card_zone_indices()
	# A card that cannot be moved (EBP05-044) is no choice.
	occupied = ctx.effect_handler.movable_zones(ctx.owner.player_id, occupied)

	var empty := ctx.owner.get_empty_zone_indices()

	# Mandatory: no skip on either prompt; no legal move → no prompt.
	if not occupied.is_empty() and not empty.is_empty():
		var source: int = await ctx.effect_handler.select_zone_target(
			ctx.owner.player_id, ctx.owner.player_id, occupied,
			tr("STR_EFF_MOVE_BATTLE"))
		if source >= 0:
			var dest: int = await ctx.effect_handler.select_zone_target(
				ctx.owner.player_id, ctx.owner.player_id, empty,
				tr("STR_EFF_MOVE_UNOCCUPIED"))
			if dest >= 0:
				ctx.effect_handler.move_zone_stack(ctx.owner, source, dest)

	# If invaded this turn, advance monster by 1
	if ctx.owner.has_invaded_this_turn and ctx.owner.monster_zone < 8:
		ctx.effect_handler.advance_monster_to_zone(ctx.owner.player_id, ctx.owner.monster_zone + 1)
