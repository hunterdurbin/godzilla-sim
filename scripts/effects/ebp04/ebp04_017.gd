extends CardEffect
## EBP04-017: Godzilla(Fest GodzillaⅡ) - Monster Rank 2 (Blue)
## If the number of the zone this card is in is equal to or greater than the number of
## the zone the opponent’s monster card is in, increase your total counter power by
## +5000.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: At an All Together table "the opponent's monster card" is the most
##   advanced one of the opponent pool, as for <Dominate>
##   (hunterdurbin/godzilla-sim-issue-tracker#211 row 14).
## Interactions: None
## Implementation notes: None


## CP modifier is placement-independent — safe to preview while in hand.
const HAND_CP_PREVIEW := true


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_counter_power_modifier(ctx: EffectContext) -> int:
	if ctx.owner.monster_zone >= ctx.game_state.most_advanced_zone(ctx.opponents):
		return 5000
	return 0
