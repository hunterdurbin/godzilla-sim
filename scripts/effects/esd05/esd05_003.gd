extends CardEffect

## ESD05-003: Dorat - Battle Rank 3 (Green)
## <Dominate> <Enter> Send the top 3 cards of your deck to your discard pile.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: Q705 "Q: Does this trigger when a monster card appears? A: No. It
##   refers specifically to when this card is played."
## Interactions: None
## Implementation notes: <Dominate> = "dominate" in ON_ENTER_ABILITIES, checked
##   when the card enters, not at resolution (12.10.1, 10.6.7; ADR 0004).


func get_bot_tags() -> Array[String]:
	return ["mill_self"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.monster_zone >= opponent.monster_zone


const ON_ENTER_ABILITIES := [{"dominate": true}]
func on_enter(ctx: EffectContext) -> void:
	await ctx.mill(3)
