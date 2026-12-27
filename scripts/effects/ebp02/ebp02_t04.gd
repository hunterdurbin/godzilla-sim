extends CardEffect

## EBP02-T04: Chibi Godzilla 2nd Form - Token Battle Rank 8 (White)
## At the beginning of your end phase, <Destroy> this card and play 1 battle card
## named "Chibi Godzilla" from your discard pile.
## (Tokens cannot be added to the deck. They are banished when removed from zones.)
##
## Tested: Yes
## Known issues: None
## Edge cases: No legal zone, or no Chibi Godzilla battle card in the discard
##   pile: this card is still destroyed, nothing is played. A monster card
##   named "Chibi Godzilla" does not count.
## Rules: Q333 "Q: Is this effect mandatory? A: Yes." Q280 "Q: Must it be
##   played into the same zone it was previously in? A: No. You may play it in
##   a different zone." A zone the opponent blocks is not offered: Q269
##   (EBP02-055) "Q: If there is a mandatory effect to “play” a card and another
##   effect that says it “cannot be played,” what happens? A: It cannot be
##   played. In general, “cannot” takes priority."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["plays_other_cards"]


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.END, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return

	# <Destroy> this card (a token is banished, not discarded).
	await ctx.effect_handler.destroy_zones(ctx.owner, [zone_idx])

	# Search discard for a battle card named "Chibi Godzilla"
	var selected := await ctx.effect_handler.search_discard(
		ctx.owner.player_id,
		func(card: Dictionary) -> bool:
			return CardUtils.is_battle(card) and card.get("name", "") == "Chibi Godzilla" \
				and ctx.effect_handler.can_card_be_played(ctx.owner.player_id, card),
		tr("STR_EFF_EBP02_T04_DISCARD_PROMPT"),
		false)

	if selected.is_empty():
		return

	# The player picks a legal zone; an occupied one is overloaded (11.5).
	await ctx.effect_handler.play_from_discard(ctx.owner.player_id, selected)
