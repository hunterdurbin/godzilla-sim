extends CardEffect

## ESD05-003: Dorat - Battle Rank 3 (Green)
## <Dominate> <Enter> Send the top 3 cards of your deck to your discard pile.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: <Dominate> = TRIGGER_FILTERS "dominate", checked
##   when the card enters, not at resolution (12.10.1, 10.6.7; ADR 0004).


const TRIGGER_FILTERS = {
	"on_enter": {"dominate": true},
}


func get_bot_tags() -> Array[String]:
	return ["mill_self"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.monster_zone >= opponent.monster_zone


func on_enter(ctx: EffectContext) -> void:
	await ctx.mill(3)
