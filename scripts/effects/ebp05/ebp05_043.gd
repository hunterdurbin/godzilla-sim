extends CardEffect

## EBP05-043: Ghidorah - Battle Rank 3 (Green)
## <Revenge> You may discard 1 card from your hand. If you do, return 1 other
## green card with <《MINUS ZERO》> from your discard pile to your hand.
## (Activates when destroyed by a card effect or monster card movement. This
## card cannot be returned.)
##
## Tested: Yes
## Known issues: None
## Edge cases: The discard is offered whenever the hand has a card; the card
##   just discarded can be the one returned if it is a green MINUS ZERO card
##   (it is in the discard pile by then). Any card type is returnable.
## Rules: <Revenge> (12.7) is engine-dispatched.
## Interactions: EBP05-016 plays <Revenge> battle cards from the discard pile.
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["heals_deck"]


func bot_can_fulfill_on_revenge(owner: PlayerState, _opponent: PlayerState) -> bool:
	return not owner.hand.is_empty()


func on_revenge(ctx: EffectContext) -> void:
	if ctx.owner.hand.is_empty():
		return
	var discarded: Dictionary = await ctx.effect_handler.select_hand_card(
		ctx.owner.player_id, func(_card: Dictionary) -> bool: return true,
		tr("STR_EFF_EBP05_043_DISCARD"), true)
	if discarded.is_empty():
		return
	var self_id: String = ctx.card_data.get("id", "")
	var is_target := func(card: Dictionary) -> bool:
		return card.get("id", "") != self_id \
				and CardEnums.CardColor.GREEN in card.get("colors", []) \
				and CardUtils.has_trait(card, CardEnums.CardTrait.MINUS_ZERO)
	if not ctx.owner.discard_pile.any(is_target):
		return
	var selected := await ctx.effect_handler.search_discard(
		ctx.owner.player_id, is_target, tr("STR_EFF_EBP05_043_PROMPT"), false)
	if not selected.is_empty():
		ctx.effect_handler.return_discard_to_hand(ctx.owner.player_id, selected)
