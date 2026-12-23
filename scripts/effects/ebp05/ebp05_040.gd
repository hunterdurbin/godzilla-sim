extends CardEffect

## EBP05-040: Destoroyah Perfect Form - Battle Rank 8 (Blue)
## <Awakening 6> This card cannot be <Destroy> by your opponent's monster card
## effects. (Active if your monster card is in zone 6 or beyond.)
## <Awakening 8> This card cannot be <Destroy> by your opponent's effects.
## (Active if your monster card is in zone 8.)
##
## Tested: Yes
## Known issues: Q804 (Rules) lets a destroy effect choose a card that
##   “cannot be destroyed”; DestructionEngine.destroy_zone_target(s) only offer
##   destroyable cards (a protected card is never a choice), so the two differ
##   when a choice among targets would include a protected one.
## Edge cases: Crush and Overload are not effects: never protected.
## Rules: Protection is engine-applied (DestructionEngine._can_destroy_card),
##   which names the destroying card in ctx.metadata["destroy_source_card"].
##   Official Q&A: Q803 "Q: If your monster moves due to an opponent’s effect
##   or counter into a zone with a card that “cannot be destroyed,” is it
##   destroyed? A: Yes, they will be destroyed." Q804 "Q: Can you choose a
##   card that “cannot be destroyed” as a target for a destroy effect? A: Yes,
##   you may choose."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["protects_cards"]


const CAN_BE_DESTROYED_ABILITIES := [{"caused_by_opponent": true}]
func can_be_destroyed(ctx: EffectContext) -> bool:
	if ctx.is_awakening(8):
		return false
	if ctx.is_awakening(6) and CardUtils.is_monster(ctx.metadata.get("destroy_source_card", {})):
		return false
	return true
