extends CardEffect

## EBP05-003: Godzilla(2026) - Monster Rank 3 (Red)
## <Enter> You may reveal cards from the top of your deck equal to the number
## of the zone this card is in. If you do, add 1 card with <Step 2> from among
## them to your hand, return the rest to your deck and shuffle it, then
## <Destroy> all battle cards in your zones.
## <Awakening 6> This card gains +5,000 threat.
##
## Tested: Yes
## Known issues: None
## Edge cases: An empty deck cannot be revealed, so nothing happens. The
##   destroy follows the reveal even when no <Step 2> card was revealed.
## Rules: <Step 2> is an invasion icon of 2 (2.8).
##   Official Q&A: Q734 "Q: None of the revealed cards had an Invade value of
##   2. Can you still destroy your battle cards in this case? A: Yes. Since
##   the condition is “if you do” reveal, you can destroy the battle cards
##   even if you could not add a card to your hand." Q752: with fewer cards in
##   the deck than the reveal needs, look at as many as you can and resolve.
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["searches_deck", "boosts_threat"]


func bot_can_fulfill_threat_level(owner: PlayerState, _opponent: PlayerState) -> bool:
	return owner.is_awakening(6)


func get_threat_level_modifier(ctx: EffectContext) -> int:
	return 5000 if ctx.is_awakening(6) else 0


func on_enter(ctx: EffectContext) -> void:
	var count: int = ctx.owner.monster_zone
	if count <= 0 or ctx.owner.main_deck.is_empty():
		return
	var choice: int = await ctx.effect_handler.select_choice(
		ctx.owner.player_id, [tr("STR_EFF_BTN_YES"), tr("STR_EFF_BTN_NO")],
		tr("STR_EFF_EBP05_003_CONFIRM"))
	if choice != 0:
		return
	await ctx.effect_handler.reveal_deck_top_add_to_hand(
		ctx.owner.player_id, count,
		func(card: Dictionary) -> bool: return int(card.get("invasion_icon", 0)) == 2,
		tr("STR_EFF_EBP05_003_SELECT"))
	await ctx.effect_handler.destroy_zones(ctx.owner, ctx.owner.get_battle_card_zone_indices())
