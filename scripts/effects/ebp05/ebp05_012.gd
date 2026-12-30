extends CardEffect

## EBP05-012: Destoroyah Perfect Form - Monster Rank 4 (Blue)
## This card does not advance by your opponent's effects.
## For each strategy card you have in play, this card gains +5000 threat
## level.
##
## Tested: Yes
## Known issues: None
## Edge cases: Its owner's own effects, invasions and the end-phase advance
##   still advance it; retreats are not advances.
## Rules: Engine-enforced through can_be_advanced_by_opponent
##   (MonsterMover.advance_monster_to_zone).
##   Official Q&A: Q713 "Q: Can this card be “moved” in a way that is not
##   advancing? A: Yes, you may. Effects that say “move” rather than “advance”
##   can move it."
## Interactions: EBP05-001, EBP05-067 and other "advance your opponent's
##   monster card" effects.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_threat"]


func bot_can_fulfill_threat_level(owner: PlayerState, _opponent: PlayerState) -> bool:
	return owner.has_any_strategy_in_play()


func can_be_advanced_by_opponent(_ctx: EffectContext) -> bool:
	return false


func get_threat_level_modifier(ctx: EffectContext) -> int:
	return 5000 * ctx.owner.count_strategies_in_play()
