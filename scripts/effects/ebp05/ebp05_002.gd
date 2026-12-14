extends CardEffect

## EBP05-002: Godzilla(2026) - Monster Rank 2 (Red)
## <When Invading> If this card advanced into zone 6, reveal the top 5 cards
## of your deck. Add 1 card with <《MINUS ZERO》> from among them to your hand,
## then return the rest to your deck and shuffle it. (Also activates if this
## card passes through zone 6.)
##
## Tested: Yes
## Known issues: None
## Edge cases: <When Invading> resolves once per zone advanced, so passing
##   through zone 6 on an invade 2 (5→7) is its step into zone 6. No MINUS
##   ZERO card revealed → nothing is added; the rest is still shuffled back.
## Rules: None
## Interactions: None
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["searches_deck"]


func bot_can_fulfill_on_when_invading(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	# Only an invasion that steps into zone 6 fires it: from zone 5 any
	# invade card does, from zone 4 an invade 2 card.
	if owner.main_deck.is_empty():
		return false
	if owner.monster_zone == 5:
		return true
	return owner.monster_zone == 4 \
			and owner.hand.any(func(card: Dictionary) -> bool: return int(card.get("invasion_icon", 0)) >= 2)


func when_invading_copy_variant(_ctx: EffectContext, _from_zone: int, to_zone: int) -> String:
	# Only the step into zone 6 does anything.
	return tr("STR_EFF_EBP05_002_COPY_VARIANT") if to_zone == 6 else ""


func on_when_invading(ctx: EffectContext, _from_zone: int, to_zone: int) -> void:
	if to_zone != 6:
		return
	await ctx.effect_handler.reveal_deck_top_add_to_hand(
		ctx.owner.player_id, 5,
		func(card: Dictionary) -> bool: return CardUtils.has_trait(card, CardEnums.CardTrait.MINUS_ZERO),
		tr("STR_EFF_EBP05_002_SELECT"))
