extends CardEffect
# Multi-purpose Fighting System-3 R4
# <Burst3> (You can play this card from rank III. If you do, send this card to your
# discard pile at the beginning of your next end phase.)
# <Enter> Reveal from the top of your deck a number of cards equal to the rank of your
# opponent’s monster card. Add up to 1 red battle card and up to 1 blue battle card
# among them to your hand, then send the rest to your discard pile.
#
# Tested: Yes
# Known issues: None
# Edge cases: EC-4 (comprehensive_rules/edge-cases.md, a question for a judge):
#   a red/blue battle card among the revealed cards. Assumed: it is added as
#   either the red card or the blue one, so it can be added beside another red,
#   blue or red/blue card, but never more than 2 cards. No multi-color battle
#   card exists yet.
# Rules: Q395 (Q396, linked to this card, is the same): "Q: How are cards with
#   multiple colors treated in terms of color? A: It has both colors. For
#   example, a “Red/Blue” card is treated as both Red and Blue." (it does not
#   say which of the two picks such a card is)
# Interactions: None
# Implementation notes: None

## Up to 1 red and up to 1 blue (PickLimits); a red/blue card is taken as either (EC-4).
const PICK_COLOR_LIMITS := {CardEnums.CardColor.RED: 1, CardEnums.CardColor.BLUE: 1}


func get_bot_tags() -> Array[String]:
	return ["draws_cards", "mill_self"]


func get_burst_rank() -> int:
	return 3


func on_enter(ctx: EffectContext) -> void:
	var n: int = ctx.opponent.get_monster_rank()
	if n <= 0:
		return

	var revealed: Array[Dictionary] = ctx.effect_handler.take_deck_top(ctx.owner.player_id, n)

	if revealed.is_empty():
		return

	# Collect all red or blue battle cards from revealed
	var valid: Array[Dictionary] = []
	for card in revealed:
		if CardUtils.is_battle(card):
			if CardUtils.has_color(card, CardEnums.CardColor.RED) or CardUtils.has_color(card, CardEnums.CardColor.BLUE):
				valid.append(card)

	var chosen: Array[Dictionary] = await ctx.effect_handler.select_cards_from_pool(
		ctx.owner.player_id, valid, revealed,
		tr("STR_EFF_EBP03_011_SELECT"), 0, 2)

	var chosen_ids: Array[String] = []
	for card in chosen:
		chosen_ids.append(card.get("id", ""))

	# Add chosen to hand, discard rest
	var to_hand: Array[Dictionary] = []
	var rest: Array[Dictionary] = []
	for card in revealed:
		if card.get("id", "") in chosen_ids:
			to_hand.append(card)
		else:
			rest.append(card)

	ctx.effect_handler.add_cards_to_hand(ctx.owner.player_id, to_hand)
	ctx.effect_handler.discard_cards(ctx.owner.player_id, rest)
