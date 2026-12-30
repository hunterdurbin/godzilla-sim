extends CardEffect

## EBP05-013: Ghidorah - Monster Rank 1 (Green)
## When this card's <Rage> is increased, send the top 2 cards of your deck to
## your discard pile. This ability activates only once per turn. (Even if
## <Rage> is increased by 2 or more at the same time, you still send 2
## cards.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Once in each turn, either player's
##   (hunterdurbin/godzilla-sim-issue-tracker#65 row 7). A later increase in
##   the same turn, or a second increase already in standby, does nothing.
## Rules: "Once per turn" is the engine's ("once_per_turn" in
##   ON_RAGE_CHANGED_ABILITIES): one standby entry per increase, none after
##   it activated this turn (10.6.3.2). Unlike the Q381 "each time"
##   watchers, +N Rage is one activation, as the card's reminder text says.
##   Official Q&A: Q733 "Q: You discarded a monster card from your hand to
##   increase 【Rage】 and resolved this card's effect, then played a copy of
##   this card from your hand. With the 【Rage】 gained from that play, can you
##   resolve this effect again? A: Yes, you may. Although the newly played
##   monster card is the same card, under the rules it is treated as a card
##   whose ability has not yet activated."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["mill_self"]


const ON_RAGE_CHANGED_ABILITIES := [{"direction": "increase", "once_per_turn": true}]
func on_rage_changed(ctx: EffectContext, _old_rage: int, _new_rage: int) -> void:
	await ctx.mill(2)
