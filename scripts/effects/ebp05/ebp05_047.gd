extends CardEffect

## EBP05-047: Godzilla(1991) - Battle Rank 7 (Green)
## If there are 7 or more cards underneath your monster card, this card gains
## +10,000 counter power.
##
## Tested: Yes
## Known issues: None
## Edge cases: Every card under the monster counts (lower-rank monsters and
##   cards placed under it); the monster card itself does not (Q469).
## Rules: Q469 — "When counting cards for conditions like “if there are X or
##   more cards beneath this” or “for each card beneath this,” is the top
##   card itself included in that count? A: No, it is not included."
##   Official Q&A: Q775 "Q: For effects that check quantities (e.g., “if there
##   are X or more”), do they scale multiple times if you have 2× or 3× the
##   amount? A: No, it does not. For example, “if 【Rage】 is 2 or more” only
##   checks whether it is 2 or more."
## Interactions: place_cards_under_monster cards (EBP05-019, EBP05-021).
## Implementation notes: None


## CP modifier is placement-independent — safe to preview while in hand.
const HAND_CP_PREVIEW := true


func get_bot_tags() -> Array[String]:
	return ["boosts_cp"]


func bot_can_fulfill_counter_power(owner: PlayerState, _opponent: PlayerState) -> bool:
	return owner.has_monster_stack(7)


func get_counter_power_modifier(ctx: EffectContext) -> int:
	return 10000 if ctx.has_monster_stack(7) else 0
