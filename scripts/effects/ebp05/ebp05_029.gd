extends CardEffect

## EBP05-029: Godzilla(1964) - Battle Rank 6 (Red)
## If you do not have a 《Mothra》 battle card in your zones, this card cannot
## engage with your opponent's monster card. (This card's counter power is
## not included in the total counter power during the counter phase.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Only the top card of each zone is a battle card in the zone;
##   a Mothra under a stack or in the discard pile does not count.
## Rules: 5.16.1 — the "cannot engage" status is engine-enforced
##   (EffectQueries.cannot_engage, counter phase of the master's turn only;
##   hunterdurbin/godzilla-sim-issue-tracker#56). Q208: "When counting battle
##   cards, are cards that “cannot battle” still included? A: Yes, they are
##   included. Even if they cannot battle, they are still considered to be in
##   the zone."
##   Official Q&A: Q718 "Q: Are battle cards that “cannot engage” still in the
##   zone? A: Yes, they are."
## Interactions: Same text as EBP05-026.
## Implementation notes: None


func can_engage(ctx: EffectContext) -> bool:
	return ctx.owner.has_battle_card_matching(
			func(card: Dictionary) -> bool: return CardUtils.has_trait(card, CardEnums.CardTrait.MOTHRA))
