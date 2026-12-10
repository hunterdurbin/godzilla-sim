extends CardEffect

## EBP01-034: Godzilla(1989) - Monster Rank 2 (Blue)
## <Enter> Select 1 rank 4 or lower battle card with <Evolution> from your discard pile
## and play it in a zone adjacent to this card.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: Q189 "Q: Is this effect mandatory? A: Yes." — the discard pick offers no skip.
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["plays_from_discard"]


func on_enter(ctx: EffectContext) -> void:
	var monster_zone_idx: int = ctx.owner.monster_zone - 1
	var valid_adjacent: Array[int] = ctx.effect_handler.legal_play_zones(ctx.owner.player_id, {}, monster_zone_idx)
	if valid_adjacent.is_empty():
		return

	# Search discard for rank 4 or lower battle card with Evolution
	var selected := await ctx.effect_handler.search_discard(
		ctx.owner.player_id,
		func(card: Dictionary) -> bool:
			if not CardUtils.is_battle(card):
				return false
			if card.get("rank", 0) > 4:
				return false
			return card.has("evolution_rank"),
		tr("STR_EFF_EBP01_034_PROMPT"),
		false  # Q189: mandatory
	)
	if selected.is_empty():
		return

	var target_zone: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, valid_adjacent,
		tr("STR_EFF_PLAY_ADJ_ZONE"), false, CardUtils.base_id(selected))
	if target_zone < 0:
		return

	# The engine overloads an occupied zone (11.5) and fires <Enter>.
	await ctx.effect_handler.play_from_discard(ctx.owner.player_id, selected, target_zone)
