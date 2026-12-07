extends CardEffect

## EBP05-013: Ghidorah - Monster Rank 1 (Green)
## When this card's <Rage> increases, send the top 2 cards of your deck to
## your discard pile. This ability can only activate once per turn. (If
## <Rage> increases by 2 or more at once, you still only send 2 cards.)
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
## Interactions: None
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["mill_self"]


const ON_RAGE_CHANGED_ABILITIES := [{"direction": "increase", "once_per_turn": true}]
func on_rage_changed(ctx: EffectContext, _old_rage: int, _new_rage: int) -> void:
	await ctx.mill(2)
