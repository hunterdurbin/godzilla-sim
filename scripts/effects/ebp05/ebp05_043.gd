extends CardEffect

## EBP05-043: Ghidorah - Battle Rank 3 (Green)
## <Revenge> You may discard 1 card from your hand. If you do, return 1 other
## green card with <《MINUS ZERO》> from your discard pile to your hand.
## (Activates when destroyed by a card effect or monster card movement. This
## card cannot be returned.)
##
## Tested: Yes
## Known issues: None
## Edge cases: The discard is offered only when it can pay off: another green
##   MINUS ZERO card is in the discard pile, or one in hand could be discarded
##   and returned (it is in the discard pile by then). Otherwise the prompt
##   offers only Skip. Any card type is returnable.
## Rules: <Revenge> (12.7) is engine-dispatched.
##   Official Q&A: Q806 "Q: What is 【Revenge】? A: This is an ability that
##   triggers when the card is destroyed by a card effect or by a monster’s
##   movement. It can activate during either player’s turn, but it must be
##   destroyed by an effect or movement. It does not activate if destroyed by
##   replacing a battle card." Q807 "Q: If a card with 【Revenge】 is stacked
##   underneath another card, and the top card is destroyed by an effect or by
##   a monster’s movement, does the 【Revenge】 of the card underneath activate?
##   A: No, it does not." Q808 "Q: If a monster advances multiple zones due to
##   a card effect or invading, which resolves first: 【Revenge】 triggered by
##   destroyed cards, or the monster’s advancement? A: The monster’s remaining
##   advancement is resolved first. After all advancement is complete, resolve
##   【Revenge】." Q809 "Q: If a monster advances by invading and destroys a
##   battle card with 【Revenge】, and the monster has a 【When Invading】
##   ability, which resolves first: 【Revenge】 or 【When Invading】? A: If both
##   are your cards, you may resolve them in any order you choose." Q810 "Q:
##   If multiple battle cards with 【Revenge】 are destroyed at the same time
##   due to a card effect or invading, in what order are those 【Revenge】
##   effects resolved? A: If both 【Revenge】 abilities belong to the same
##   player, that player chooses the order in which to resolve them." Q811 "Q:
##   If a monster is countered and moves, destroying a battle card with
##   【Revenge】, and the newly appeared monster has an 【Enter】 ability, which
##   resolves first: 【Revenge】 or 【Enter】? A: If both the monster and the
##   battle card with 【Revenge】 belong to the same player, that player chooses
##   the order in which to resolve them." Q812 "Q: If a battle card is played
##   into a zone containing a card with 【Revenge】 and the original card is
##   destroyed, does 【Revenge】 activate? A: No, it does not activate. The
##   appearance of that battle card is caused by a card effect, but the
##   destruction of the original battle card is not caused by that effect. It
##   is destroyed as part of rule-based processing due to overlapping battle
##   cards."
## Interactions: EBP05-016 plays <Revenge> battle cards from the discard pile.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["heals_deck"]


func bot_can_fulfill_on_revenge(owner: PlayerState, _opponent: PlayerState) -> bool:
	return not owner.hand.is_empty() and (owner.discard_pile.any(_is_green_minus_zero)
			or owner.hand.any(_is_green_minus_zero))


func on_revenge(ctx: EffectContext) -> void:
	var self_id: String = ctx.card_data.get("id", "")
	var is_target := func(card: Dictionary) -> bool:
		return card.get("id", "") != self_id and _is_green_minus_zero(card)
	var pays_off: bool = ctx.owner.discard_pile.any(is_target) or ctx.owner.hand.any(is_target)
	var discarded: Dictionary = await ctx.effect_handler.select_hand_card(
		ctx.owner.player_id, func(_card: Dictionary) -> bool: return pays_off,
		"STR_EFF_EBP05_043_DISCARD", true)
	if discarded.is_empty():
		return
	if not ctx.owner.discard_pile.any(is_target):
		return
	var selected := await ctx.effect_handler.search_discard(
		ctx.owner.player_id, is_target, "STR_EFF_EBP05_043_PROMPT", false)
	if not selected.is_empty():
		ctx.effect_handler.return_discard_to_hand(ctx.owner.player_id, selected)


static func _is_green_minus_zero(card: Dictionary) -> bool:
	return CardUtils.has_color(card, CardEnums.CardColor.GREEN) \
			and CardUtils.has_trait(card, CardEnums.CardTrait.MINUS_ZERO)
