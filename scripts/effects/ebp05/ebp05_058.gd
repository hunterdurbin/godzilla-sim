extends CardEffect

## EBP05-058: Crystal Prison - Strategy Rank 5 (Blue)
## <Your Turn> At the beginning of the end phase, place all of your rank 4 or
## lower battle cards in your zones under this card, keeping their stacked
## cards as they are.
## When this card leaves the strategy zone, play each battle card under this
## card, keeping their stacked cards as they are. (Evolutions, etc. move
## while stacked. You can choose which zones to play them in.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Rank is the current field rank (as EBP05-052,
##   hunterdurbin/godzilla-sim-issue-tracker#65 row 5).
##   Tokens are placed too. It normally leaves at your next start phase
##   (7.2.3), so the stacks come back then; a destroy, an EBP02-012
##   intercept or a move under a battle card releases them too.
##   EC-3 (comprehensive_rules/edge-cases.md, a question for a judge): a
##   released stack is topped by EBP04-067, which can only be played in zone 8,
##   or by EBP01-073, which cannot be played with 7 or fewer monster cards in
##   the discard pile. Assumed: the first can only go to zone 8; either goes to
##   the discard pile with its stack while it can't be played. Rests on Q215
##   (EBP01-073) "Q: Even when played by another effect or swapped with a card
##   in hand, must this card still meet its appearance conditions? A: Yes, it
##   does." and, for EBP04-067, EC-1 (ebp04_067.gd); Q269 (EBP02-055) "In
##   general, “cannot” takes priority."; Q270 and Q728, quoted below: a "cannot
##   be played" effect stops plays by effects, and the release is a play. No
##   ruling says where a stored card goes when it can't be played.
## Rules: Placing under a strategy card is neither a Move nor a Leave
##   (GLOSSARY: Place under a strategy card; hunterdurbin/godzilla-sim-issue-tracker#65
##   rows 2–4, 13, provisional): no leave / move ability triggers. The
##   release plays each stack still stacked, with no rank restriction, in
##   zones its top card may enter (its own play condition and zone limit
##   included, hunterdurbin/godzilla-sim-issue-tracker#387,
##   hunterdurbin/godzilla-sim-issue-tracker#393); <Enter> fires; the owner
##   chooses the zones, different ones if possible (5.11.1.3: a zone that is
##   the only one a waiting stack can enter is kept for it). A stack that
##   cannot be played goes to the discard pile — an opponent's lock stops
##   effect plays too, Q270 (EBP02-055): "Q: Does this effect also prevent
##   cards from being played via effects such as 【Evolution】? A: Yes, it
##   does."
##   Official Q&A: Q728 "Q: When this card leaves the strategy zone and the
##   battle cards are played again, can you switch the top and bottom order of
##   the stacked cards? A: No, you may not." Q747: "at the beginning of the
##   end phase" is after the Counter Phase ends and before the monster's
##   advancement in the End Phase.
## Interactions: Both players see the stacks (board badge, stack view).
## Implementation notes: None


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.END, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var zones: Array[int] = ctx.effect_handler.get_zones_in_rank_range(ctx.owner.player_id, -1, 4)
	ctx.effect_handler.place_battle_cards_under_strategy(ctx.owner.player_id, zones, ctx.card_data)


func on_strategy_area_left(ctx: EffectContext) -> void:
	await ctx.effect_handler.play_stacks_under_strategy(ctx.owner.player_id, ctx.card_data)
