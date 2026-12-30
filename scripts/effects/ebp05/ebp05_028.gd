extends CardEffect

## EBP05-028: Godzilla & Rodan(1965) - Battle Rank 5 (Red)
## <Awakening 6> This card gains +3000 counter power. (Active if your monster
## card is in zone 6 or beyond.)
## <Dominate> This card gains +3000 counter power. (Active if your monster
## card is in the same zone as or a zone ahead of your opponent's monster
## card.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Both apply together (+6,000).
## Rules: Q742 "Q: What is the 【Dominate】 icon? A: This icon indicates an
##   ability that becomes active when your monster card is in the same zone as
##   or beyond the zone of your opponent's monster card. For example, if your
##   opponent's monster is in Zone 6, 【Dominate】 is active if your monster is
##   in Zone 6, 7, or 8." Q759 "Q: What is the 【Awakening】 icon? A: This icon
##   indicates an ability that becomes active when your monster card is in or
##   beyond a specified zone. For example, with 【Awakening 6】, it is active if
##   your monster is in Zone 6, 7, or 8."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_counter_power_modifier(ctx: EffectContext) -> int:
	var bonus: int = 0
	if ctx.is_awakening(6):
		bonus += 3000
	if ctx.is_dominate():
		bonus += 3000
	return bonus
