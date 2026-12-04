extends CardEffect

## EBP05-028: Godzilla & Rodan(1965) - Battle Rank 5 (Red)
## <Awakening 6> This card gains +3,000 counter power. (Active if your monster
## card is in zone 6 or beyond.)
## <Dominate> This card gains +3,000 counter power. (Active if your monster
## card is in the same zone as or ahead of your opponent's monster card.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Both apply together (+6,000).
## Rules: None
## Interactions: None
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func get_counter_power_modifier(ctx: EffectContext) -> int:
	var bonus: int = 0
	if ctx.is_awakening(6):
		bonus += 3000
	if ctx.is_dominate():
		bonus += 3000
	return bonus
