extends CardEffect
# Godzilla(2001) - Monster Rank 4 (Red)
# When this card invades, you may send the top card of your deck to your discard pile
# instead of discarding a card from your hand.
# <Opponent’s Turn> <Awakening4> This card’s <Rage> cannot be reduced by your
# opponent’s effects. (Active if this is in zone 4 or beyond.)
#
# Tested: Yes
# Known issues: None
# Edge cases: None
# Rules: None
# Interactions: None
# Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["advances_self"]


func can_replace_invasion_cost(_ctx: EffectContext) -> bool:
	return true


# <Opponent's Turn>, and only the opponent's effects
# (hunterdurbin/godzilla-sim-issue-tracker#35 row 20): its owner's own
# effects, and a rule (the start-phase reset), still reduce. Who reduces is
# the effect controller (docs/adr/0008).
const PREVENTS_RAGE_REDUCTION_ABILITIES := [{"own_turn": false, "caused_by_opponent": true}]
func prevents_rage_reduction(ctx: EffectContext) -> bool:
	return ctx.is_awakening(4)
