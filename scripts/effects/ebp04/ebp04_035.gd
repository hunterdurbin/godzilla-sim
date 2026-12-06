extends CardEffect
## EBP04-035: Kaizer Ghidorah - Monster Rank 4 (Red, Blue, Green)
## <Enter> Starting with the battle card in your opponent’s zone with the lowest number,
## <Destroy> battle cards one by one up to the number of different colors among battle
## cards in your discard pile.
##
## Tested: Yes
## Known issues: None
## Edge cases: No opponent battle card or no colors in the discard → no prompt.
## Rules: 5.12.1.2 (destroy one by one: targets first). 1.3.6 — "If a number is specified for the upper limit in a form such
##   as “up to X”, unless a number is specified for the lower limit, you can
##   choose 0." The controller chooses how many (0..X); no ruling addresses
##   choosing fewer (Q520, Q522, Q523, Q526, Q553–Q555, Q588, Q589, Q593).
##   Q522: a stack counts as 1 card (only its top battle card is in the zone).
##   Q523 (see on_enter) and Q526 (see on_enter).
## Interactions: None
## Implementation notes: the count is asked up front (choose_up_to_count), then
##   the chosen lowest-numbered zones are destroyed in one destroy_zones batch.


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func on_enter(ctx: EffectContext) -> void:
	var color_count: int = _count_discard_colors(ctx)
	var occupied: Array[int] = ctx.opponent.get_battle_card_zone_indices()
	var max_count: int = mini(color_count, occupied.size())
	if max_count == 0:
		return

	# Q523: "With this effect, you first determine the target zones, then
	# destroy the cards in them. For example, if there are battle cards in
	# Zones 1, 2, 3, and 6, and the card in Zone 2 cannot be destroyed, the
	# other three are still destroyed." The targets are the lowest-numbered
	# occupied zones, fixed before any destroy; an indestructible one is
	# skipped, not replaced.
	var candidates: Array[int] = occupied.slice(0, max_count)
	var zone_labels: Array[String] = []
	for zone_idx in candidates:
		zone_labels.append(str(zone_idx + 1))
	var chosen: int = await ctx.effect_handler.choose_up_to_count(
		ctx.owner.player_id, max_count,
		tr("STR_EFF_EBP04_035_OPTION_FMT"),
		tr("STR_EFF_EBP04_035_PROMPT_FMT") % ", ".join(zone_labels))
	if chosen == 0:
		return

	# Q526: "No, it does not. Although this effect destroys battle cards one
	# by one, it is resolved as a single continuous effect, so other effects
	# generally cannot interrupt during its resolution." One batch: the
	# destroyed cards' abilities enter standby and resolve afterwards.
	await ctx.effect_handler.destroy_zones(ctx.opponent, candidates.slice(0, chosen))


func _count_discard_colors(ctx: EffectContext) -> int:
	var colors: Array[int] = []
	for card in ctx.owner.discard_pile:
		if CardUtils.is_battle(card):
			for c: int in card.get("colors", []):
				if c not in colors:
					colors.append(c)
	return colors.size()
