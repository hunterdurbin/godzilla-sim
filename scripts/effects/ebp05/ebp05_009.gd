extends CardEffect

## EBP05-009: Godzilla(1995) - Monster Rank 3 (Blue)
## If this card is in an odd-numbered zone, add +5,000 threat.
## If this card is in an even-numbered zone, add +5,000 counter power to your
## total.
## <Enter> If this card is in zones 1–5, decrease your opponent's <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: No official EBP05 rulings yet. The total counter
##   power bonus is the monster's get_counter_power_modifier (the monster's
##   share of the total, as EFC01-001).


func get_bot_tags() -> Array[String]:
	return ["boosts_threat", "boosts_cp", "weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The reduction resolves on our turn (<Enter>): what it can take now.
	return owner.monster_zone <= 5 and opponent_rage_reducible_now(owner, opponent, effect_handler)


func get_threat_level_modifier(ctx: EffectContext) -> int:
	return 5000 if ctx.owner.monster_zone % 2 == 1 else 0


func get_counter_power_modifier(ctx: EffectContext) -> int:
	return 5000 if ctx.owner.monster_zone % 2 == 0 else 0


func on_enter(ctx: EffectContext) -> void:
	if ctx.owner.monster_zone > 5:
		return
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
