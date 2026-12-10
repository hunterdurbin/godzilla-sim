extends CardEffect
# All-Weapon Attack (Strategy R4)
# Reveal the top 3 cards of your deck and send them to your discard pile; <Destroy> all
# of your opponent’s battle cards in zones whose numbers match the ranks of the
# revealed cards, if your opponent's monster card occupies 1 of those zones, your
# opponent’s monster card retreats backward by 1 zone.
#
# Tested: Yes
# Known issues: None
# Edge cases: A card that "cannot be <Destroy>" in the zone the monster retreats
#   into survives the <Destroy>, then the retreat crushes it. Q227 "Q: If your
#   monster moves due to an opponent’s effect or counter into a zone with a card
#   that “cannot be destroyed,” is it destroyed? A: Yes, they will be destroyed."
# Rules: Written order (hunterdurbin/godzilla-sim-issue-tracker#151): the
#   <Destroy> resolves first, then the retreat; the text gives no choice of
#   order (JA: 「<破壊>し、…後退させる」).
#   Q492 "Q: When destroying battle cards with this effect, are they destroyed
#   one at a time in sequence? A: No, they are destroyed simultaneously."
#   Q493 "Q: When making monster cards retreat with this effect, do they retreat
#   one at a time in sequence? A: No. It retreats at most 1 zone. For example,
#   even if Rank 5, 4, and 3 are revealed while the monster is in Zone 5, it
#   retreats only once."
# Interactions: None
# Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["mill_self", "destroys_zone", "retreats_opponent"]


func on_enter(ctx: EffectContext) -> void:
	var revealed := await ctx.mill(3)
	if revealed.is_empty():
		return

	var matching_ranks: Array[int] = []
	for card in revealed:
		var rank: int = card.get("rank", 0)
		if rank >= 1 and rank <= 8 and rank not in matching_ranks:
			matching_ranks.append(rank)

	# Destroy opponent battle cards in zones matching revealed ranks
	# rank N = zone N = index N-1
	var zones_to_destroy: Array[int] = []
	for rank in matching_ranks:
		var zone_idx: int = rank - 1
		if ctx.opponent.zone_has_battle_card(zone_idx):
			zones_to_destroy.append(zone_idx)

	var can_retreat: bool = (
		ctx.opponent.monster_zone in matching_ranks and ctx.opponent.monster_zone > 1
	)

	if not zones_to_destroy.is_empty():
		await ctx.effect_handler.destroy_zones(ctx.opponent, zones_to_destroy)
	if can_retreat and ctx.opponent.monster_zone > 1:
		ctx.effect_handler.retreat_monster_to_zone(
			ctx.opponent.player_id, ctx.opponent.monster_zone - 1)
