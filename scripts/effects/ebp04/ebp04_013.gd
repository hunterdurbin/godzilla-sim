extends CardEffect
## EBP04-013: Godzilla(2000) - Monster Rank 3 (Blue)
## <Enter> If you have 5 or more monster cards in your discard pile, reveal the top 3
## cards of your deck and send them to your discard pile. <Destroy> all battle cards in
## your opponent’s zones with numbers matching the ranks of the revealed cards, and
## retreat your opponent’s monster card in those zones backward by 1 zone.
##
## Tested: Yes
## Known issues: None
## Edge cases: A card that "cannot be <Destroy>" in the zone the monster retreats
##   into survives the <Destroy>, then the retreat crushes it. Q227 "Q: If your
##   monster moves due to an opponent’s effect or counter into a zone with a card
##   that “cannot be destroyed,” is it destroyed? A: Yes, they will be destroyed."
##   Only a matching zone whose top card is a battle card is destroyed: a lone
##   strategy or monster card on top is no battle card (Q163 "Cards stacked
##   underneath are not considered to be in the zone.").
## Rules: Written order (hunterdurbin/godzilla-sim-issue-tracker#151): the
##   <Destroy> resolves first, then the retreat; the text gives no choice of
##   order (JA: 「<破壊>し、…後退させる」). Retreat fires at most once even if
##   multiple revealed ranks match the opponent's monster zone.
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["destroys_zone", "retreats_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	var monster_count: int = 0
	for card in owner.discard_pile:
		if CardUtils.is_monster(card):
			monster_count += 1
	return monster_count >= 5


func on_enter(ctx: EffectContext) -> void:
	var monster_count: int = 0
	for card in ctx.owner.discard_pile:
		if CardUtils.is_monster(card):
			monster_count += 1
	if monster_count < 5:
		return

	var revealed := await ctx.mill(3)
	if revealed.is_empty():
		return

	# Collect unique ranks from revealed cards
	var ranks: Array[int] = []
	for card in revealed:
		var r: int = card.get("rank", 0)
		if r > 0 and r not in ranks:
			ranks.append(r)

	# Battle-card zones to destroy: opp zones (rank-1) holding a battle card.
	var destroy_zones: Array[int] = []
	for rank in ranks:
		var zone_idx: int = rank - 1
		if zone_idx < 0 or zone_idx > 7:
			continue
		if ctx.opponent.zone_has_battle_card(zone_idx):
			destroy_zones.append(zone_idx)

	var can_retreat: bool = (
		ctx.opponent.monster_zone in ranks and ctx.opponent.monster_zone > 1
	)

	if not destroy_zones.is_empty():
		await ctx.effect_handler.destroy_zones(ctx.opponent, destroy_zones)
	if can_retreat and ctx.opponent.monster_zone > 1:
		ctx.effect_handler.retreat_monster_to_zone(
			ctx.opponent.player_id, ctx.opponent.monster_zone - 1)
