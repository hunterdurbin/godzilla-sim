extends CardEffect

## EBP05-041: MOTHER - Battle Rank 1 (Green)
## <Awakening 4> All green battle cards in zones adjacent to this card gain
## +3,000 counter power. (Active if your monster card is in zone 4 or
## beyond.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Only the top card of each adjacent zone.
## Rules: None
## Interactions: None
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_field_cp_modifiers(ctx: EffectContext) -> Dictionary:
	var mods := {}
	var my_zone := find_zone_of_card(ctx)
	if my_zone < 0 or not ctx.is_awakening(4):
		return mods
	for zone_idx in get_adjacent_zones(my_zone):
		var top := ctx.owner.get_zone_top_card(zone_idx)
		if CardUtils.is_battle(top) and CardUtils.has_color(top, CardEnums.CardColor.GREEN):
			mods[zone_idx] = 3000
	return mods
