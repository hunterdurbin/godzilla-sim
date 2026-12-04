extends CardEffect

## EBP05-012: Destoroyah Perfect Form - Monster Rank 4 (Blue)
## This card cannot be advanced by your opponent's effects.
## This card gains +5,000 threat for each strategy card you have in play.
##
## Tested: Yes
## Known issues: None
## Edge cases: Its owner's own effects, invasions and the end-phase advance
##   still advance it; retreats are not advances.
## Rules: Engine-enforced through can_be_advanced_by_opponent
##   (MonsterMover.advance_monster_to_zone).
## Interactions: EBP05-001, EBP05-067 and other "advance your opponent's
##   monster card" effects.
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["boosts_threat"]


func bot_can_fulfill_threat_level(owner: PlayerState, _opponent: PlayerState) -> bool:
	return owner.has_any_strategy_in_play()


func can_be_advanced_by_opponent(_ctx: EffectContext) -> bool:
	return false


func get_threat_level_modifier(ctx: EffectContext) -> int:
	return 5000 * ctx.owner.count_strategies_in_play()
