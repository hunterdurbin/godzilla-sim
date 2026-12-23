extends CardEffect

## EBP05-020: King Ghidorah(1965) - Monster Rank 2 (Green)
## Your discard pile cannot be returned to your deck by your opponent's battle
## card effects. (For example, if an effect would return your discard pile to
## your deck and shuffle it, only shuffle your deck.)
##
## Tested: Yes
## Known issues: None
## Edge cases: The opponent's strategy and monster card effects, and its
##   owner's own effects, still return the pile.
## Rules: Engine-enforced through prevents_discard_return
##   (CardMover.shuffle_discard_into_deck).
##   Official Q&A: Q715 "Q: If it is your opponent's effect, are cards in your
##   discard pile also not placed on the top or bottom of your deck? A: No,
##   they are not placed there either."
## Interactions: EBP02-035 Biollante Plant Beast Form.
## Implementation notes: None


func prevents_discard_return(ctx: EffectContext, source_card: Dictionary, source_player_id: int) -> bool:
	return source_player_id == ctx.opponent.player_id and CardUtils.is_battle(source_card)
