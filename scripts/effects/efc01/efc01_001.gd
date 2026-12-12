extends CardEffect

## EFC01-001: Godzilla(Gojika Festival) - Monster Rank 4 (Red)
## <Burst3> If every area adjacent to this has a Battle Card with <Fest>,
## add +10,000 counter power.
##
## Tested: Yes
## Known issues: None
## Edge cases: In zone 8 the adjacent zones are your 3 and 7 only, not your
##   opponent's zone 8.
## Rules: 4.4.5.2 makes your zone 8 adjacent to your opponent's zone 8, but
##   the Japanese text reads your zones only: 「これに隣接するあなたのエリアすべてに
##   <《フェス・ゴジラ》>を持つ交戦カードがいるなら」 (English: "If every area
##   adjacent to this has a Battle Card with <Fest>"). The Japanese settles
##   the wording (maintainer, hunterdurbin/godzilla-sim-issue-tracker#193),
##   and Q356 agrees: "Q: What exactly are “all adjacent zones”? A: For
##   example, if this card is in Zone 8, it refers to Zones 3 and 7. If it
##   is in Zone 1, it refers only to Zone 2."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_burst_rank() -> int:
	return 3


func get_counter_power_modifier(ctx: EffectContext) -> int:
	var monster_zone_idx: int = ctx.owner.monster_zone - 1
	if monster_zone_idx < 0:
		return 0
	var adjacent := get_adjacent_zones(monster_zone_idx)
	if adjacent.is_empty():
		return 0
	for zone_idx in adjacent:
		var card := ctx.owner.get_zone_top_card(zone_idx)
		if card.is_empty():
			return 0
		if not CardUtils.is_battle(card):
			return 0
		if not CardUtils.has_trait(card, CardEnums.CardTrait.FEST):
			return 0
	return 10000
