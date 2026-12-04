extends CardEffect

## EBP02-069: Godzilla vs. SpaceGodzilla - Strategy Rank 1 (Green)
## Choose 2 of your opponent's battle cards in their zones and swap their positions.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func on_enter(ctx: EffectContext) -> void:
	var occupied: Array[int] = ctx.opponent.get_battle_card_zone_indices()
	# A card that cannot be moved (EBP05-044) is no choice.
	occupied = ctx.effect_handler.movable_zones(ctx.opponent.player_id, occupied)

	if occupied.size() < 2:
		return

	var first: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.opponent.player_id, occupied,
		tr("STR_EFF_EBP02_069_PROMPT_FIRST"))
	if first < 0:
		return

	var second_choices: Array[int] = []
	for zi in occupied:
		if zi != first:
			second_choices.append(zi)

	var second: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.opponent.player_id, second_choices,
		tr("STR_EFF_EBP02_069_PROMPT_SECOND"))
	if second < 0:
		return

	ctx.effect_handler.swap_zones(ctx.opponent, first, second)
