extends CardEffect
## EBP04-071: Kamoebas(1970) - Battle Rank 5 (White)
## <Awakening 4> If this card is in the same column as your opponent’s red monster card,
## this card gains +5000 counter power. (Active if your monster card is in zone 4 or
## beyond.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_cp", "column_dependent_monster"]


func get_counter_power_modifier(ctx: EffectContext) -> int:
	if not ctx.is_awakening(4):
		return 0
	if not CardUtils.has_color(ctx.opponent.current_monster, CardEnums.CardColor.RED):
		return 0
	if is_in_opponent_monster_column(ctx):
		return 5000
	return 0
