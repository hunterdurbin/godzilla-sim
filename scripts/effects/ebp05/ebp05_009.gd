extends CardEffect

## EBP05-009: Godzilla(1995) - Monster Rank 3 (Blue)
## If this card is in an odd-numbered zone, this card gains +5000 threat
## level.
## If this card is in an even-numbered zone, increase your total counter
## power by +5000.
## <Enter> If this card is in zones 1-5, reduce your opponent's <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: Q781 "Q: Do multiple abilities that increase the total Counter Power
##   stack? A: Yes." Q782 "Q: If battle cards in a zone have 0 Counter Power,
##   does the “total Counter Power” still increase? A: Yes, it increases."
##   Q783 "Q: If there are no battle cards in a zone, can this effect’s
##   Counter Power still counter the opponent’s monster? A: Yes, you may."
##   Q784 "Q: Can Rage become a negative value when reduced? A: No, it does
##   not. If 【Rage】 is 0, reducing it has no effect."
## Interactions: None
## Implementation notes: The total counter
##   power bonus is the monster's get_counter_power_modifier (the monster's
##   share of the total, as EFC01-001).


func get_bot_tags() -> Array[String]:
	return ["boosts_threat", "boosts_cp", "weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	return owner.monster_zone <= 5 and opponent_rage_reducible_now(owner, opponent, effect_handler)


func get_threat_level_modifier(ctx: EffectContext) -> int:
	return 5000 if ctx.owner.monster_zone % 2 == 1 else 0


func get_counter_power_modifier(ctx: EffectContext) -> int:
	return 5000 if ctx.owner.monster_zone % 2 == 0 else 0


func on_enter(ctx: EffectContext) -> void:
	if ctx.owner.monster_zone > 5:
		return
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
