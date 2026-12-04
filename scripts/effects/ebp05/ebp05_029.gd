extends CardEffect

## EBP05-029: Godzilla(1964) - Battle Rank 6 (Red)
## If there is no battle card with <《Mothra》> in your zones, this card does
## not engage your opponent's monster card. (Its counter power is not added
## to your total in the counter phase.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Only the top card of each zone is a battle card in the zone;
##   a Mothra under a stack or in the discard pile does not count.
## Rules: 5.16.1 — the "cannot engage" status is engine-enforced
##   (EffectQueries.cannot_engage, counter phase of the master's turn only;
##   hunterdurbin/godzilla-sim-issue-tracker#56). The card still counts as a
##   battle card in the zone (Q208).
## Interactions: Same text as EBP05-026.
## Implementation notes: No official EBP05 rulings yet.


func can_engage(ctx: EffectContext) -> bool:
	return ctx.owner.count_battle_cards_matching(
			func(card: Dictionary) -> bool: return CardUtils.has_trait(card, CardEnums.CardTrait.MOTHRA)) > 0
