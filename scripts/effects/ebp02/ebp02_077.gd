extends CardEffect

## EBP02-077: Chibi Godzilla - Battle Rank 6 (White)
## At the beginning of your main phase, send the top 2 cards of your deck to your
## discard pile.
## If a <《Godzilla》> card was sent to your discard pile this way, <Destroy> this card
## and play a “Chibi Godzilla 2nd Form” token. (Tokens are prepared separately from your
## deck.)
##
## Tested: Yes
## Known issues: None
## Edge cases: No legal zone: this card is still destroyed, no token is played.
## Rules: Q279 "Q: Is this effect mandatory? A: Yes, it is mandatory. However,
##   if the discarded card is not 《Godzilla》, nothing happens." Q280 "Q: Must it
##   be played into the same zone it was previously in? A: No. You may play it
##   in a different zone." A zone the opponent blocks is not offered: Q269
##   (EBP02-055) "In general, “cannot” takes priority."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["mill_self", "plays_other_cards"]


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.MAIN, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return

	var milled_cards := await ctx.mill(2)
	var found_godzilla: bool = false
	for card in milled_cards:
		if CardUtils.has_trait(card, CardEnums.CardTrait.GODZILLA):
			found_godzilla = true
			break

	if not found_godzilla:
		return

	# <Destroy> this card.
	await ctx.effect_handler.destroy_zones(ctx.owner, [zone_idx])

	# Player picks any legal zone for the token (defaults to the now-empty
	# zone if no UI is wired up).
	var valid_zones: Array[int] = ctx.effect_handler.legal_play_zones(ctx.owner.player_id, {})
	if valid_zones.is_empty():
		return
	var target_zone: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, valid_zones,
		tr("STR_EFF_EBP02_T04_PROMPT"), false, "EBP02-T04")
	if target_zone < 0:
		target_zone = zone_idx
	ctx.effect_handler.create_token_in_zone(ctx.owner, "EBP02-T04", target_zone)
