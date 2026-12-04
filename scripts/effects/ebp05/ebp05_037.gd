extends CardEffect

## EBP05-037: Destoroyah Flying Form - Battle Rank 6 (Blue)
## If there is another battle card with <《Destoroyah》> in your zones, this
## card gains +3,000 counter power.
##
## Tested: Yes
## Known issues: None
## Edge cases: Only the top card of each zone counts; any other Destoroyah
##   (another copy included) qualifies.
## Rules: None
## Interactions: None
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_counter_power_modifier(ctx: EffectContext) -> int:
	var my_zone := find_zone_of_card(ctx)
	for zone_idx in ctx.owner.get_battle_card_zone_indices():
		if zone_idx != my_zone and CardUtils.has_trait(
				ctx.owner.get_zone_top_card(zone_idx), CardEnums.CardTrait.DESTOROYAH):
			return 3000
	return 0
