extends CardEffect

## EBP05-065: M Space Hunter Nebula Aliens' Trap - Strategy Rank 7 (Green)
## <Opponent’s Turn> All battle cards in your opponent's hand gain +1 rank.
## (They return to their original rank after being played.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Only the hand's rank changes: the Play action's rank cost
##   (and anything else reading a hand card's play rank); a card in a zone
##   has its printed rank. Effect plays ignore rank anyway.
## Rules: Q717 "Q: Do these effects stack? A: Yes."
## Interactions: Stacks with other hand rank modifiers.
## Implementation notes:
##   CardEffect.get_opponent_battle_hand_rank_modifier; the turn manager
##   notes it for each card it keeps out of the action prompt.


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


func get_opponent_battle_hand_rank_modifier(ctx: EffectContext, _card: Dictionary) -> int:
	return 0 if ctx.is_own_turn() else 1
