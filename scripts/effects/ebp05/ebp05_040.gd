extends CardEffect

## EBP05-040: Destoroyah Perfect Form - Battle Rank 8 (Blue)
## <Awakening 6> This card cannot be <Destroy> by your opponent's monster card
## effects. (Active if your monster card is in zone 6 or beyond.)
## <Awakening 8> This card cannot be <Destroy> by your opponent's effects.
## (Active if your monster card is in zone 8.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Crush and Overload are not effects: never protected.
## Rules: Protection is engine-applied (DestructionEngine._can_destroy_card),
##   which names the destroying card in ctx.metadata["destroy_source_card"].
## Interactions: None
## Implementation notes: No official EBP05 rulings yet.


const TRIGGER_FILTERS = {
	"can_be_destroyed": {"caused_by_opponent": true},
}


func get_bot_tags() -> Array[String]:
	return ["protects_cards"]


func can_be_destroyed(ctx: EffectContext) -> bool:
	if ctx.is_awakening(8):
		return false
	if ctx.is_awakening(6) and CardUtils.is_monster(ctx.metadata.get("destroy_source_card", {})):
		return false
	return true
