extends CardEffect

## EBP05-052: Cocoon Threads Across the Sky - Strategy Rank 4 (Red)
## <Opponent’s Turn> If you have 2 or more battle cards in your zones, all of
## your opponent's rank 6 or lower battle cards cannot engage with your
## monster card. (Their counter power is not included in the total counter
## power during the counter phase.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Rank is the battle card's current field rank
##   (hunterdurbin/godzilla-sim-issue-tracker#65 row 5).
## Rules: 5.16.1 — the restricted cards keep their counter power; it is not
##   added (EffectQueries.cannot_engage, the attacker's strategy cards).
##   Official Q&A: Q814 "Q: When counting battle cards, are cards that “cannot
##   battle” still included? A: Yes, they are included. Even if they cannot
##   battle, they are still considered to be in the zone."
## Interactions: The board greys out the cards that do not engage.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


func get_engagement_restriction(ctx: EffectContext) -> int:
	if ctx.is_own_turn() or ctx.owner.get_battle_card_zone_indices().size() < 2:
		return -1
	return 6
