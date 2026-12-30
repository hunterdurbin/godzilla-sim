extends CardEffect

## EBP05-051: Investigate the Anomaly! - Strategy Rank 1 (Red)
## Send the top card of your deck to your discard pile. If it is a battle
## card with a rank equal to or lower than the number of the zone your
## monster card occupies, play it.
##
## Tested: Yes
## Known issues: None
## Edge cases: The play is mandatory; the owner picks a legal zone. The rank
##   is the card's printed rank (it is in the discard pile). An empty deck
##   sends nothing. No legal zone → the card stays in the discard pile; so
##   does EBP01-073 with 7 or fewer monster cards there. Q215 (EBP01-073): "Q:
##   Even when played by another effect or swapped with a card in hand, must
##   this card still meet its appearance conditions? A: Yes, it does."
## Rules: Q780 "Q: When playing a battle card via a card effect, can it be
##   played regardless of the zone where the opponent’s monster is? A: Yes,
##   you may play it. For example, when playing a card via a strategy card, as
##   long as the conditions written on that strategy card (such as traits or
##   card name) are met, you may play it regardless of the zone of the monster
##   card." Q786 "Q: An ability requires me to discard the top X cards of my
##   deck, but there are not enough cards to fulfill this condition. In this
##   situation, is a new deck formed from the discard pile? A: No. Discard as
##   many cards as you can from your deck and the ability is resolved."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["mill_self", "plays_from_discard"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func on_enter(ctx: EffectContext) -> void:
	var milled := await ctx.mill_one()
	if milled.is_empty() or not CardUtils.is_battle(milled) \
			or int(milled.get("rank", 0)) > ctx.owner.monster_zone:
		return
	await ctx.effect_handler.play_from_discard(ctx.owner.player_id, milled)
