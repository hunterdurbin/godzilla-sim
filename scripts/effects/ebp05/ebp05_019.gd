extends CardEffect

## EBP05-019: King Ghidorah(2026) - Monster Rank 4 (Green)
## <Overlord> (This card can only be included in your monster deck. No monster
## card can be played on top of this card.)
## <When Invading> You may place 3 cards with <《MINUS ZERO》> from your
## discard pile underneath this card. If you do, <Destroy> 3 of your
## opponent's battle cards, discard the top 3 cards of your deck, then play up
## to 3 battle cards with <《King Ghidorah》> from your discard pile.
##
## Tested: Yes
## Known issues: None
## Edge cases: Exactly 3 MINUS ZERO cards (any card type) or nothing happens.
##   The destroy is not "up to": the player destroys 3, or all when the
##   opponent has fewer. The mill comes before the play, so a milled King
##   Ghidorah battle card can be played. Each played card takes a different
##   zone (5.11.1.3).
## Rules: <Overlord> is engine-enforced (EnterZone.can_play_monster_on_top,
##   hunterdurbin/godzilla-sim-issue-tracker#54), not by this script.
## Interactions: A MINUS ZERO monster placed underneath (e.g. EBP05-005, also
##   an <Overlord>) does not block plays: only the topmost card counts.
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["destroys_zone", "mill_self", "plays_from_discard"]


func bot_can_fulfill_on_when_invading(owner: PlayerState, _opponent: PlayerState) -> bool:
	# The MINUS ZERO card discarded for this invasion's cost is already in the
	# discard pile when this resolves.
	var in_discard := _discard_matching(owner, _is_minus_zero).size()
	return in_discard >= 3 or (in_discard == 2 and owner.hand.any(_is_minus_zero_cost))


func bot_prefers_invasion_cost(owner: PlayerState, _opponent: PlayerState, cost_card: Dictionary) -> bool:
	return _discard_matching(owner, _is_minus_zero).size() == 2 and _is_minus_zero_cost(cost_card)


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	var minus_zero := _discard_matching(ctx.owner, _is_minus_zero)
	if minus_zero.size() < 3:
		return
	var placed: Array[Dictionary] = await ctx.effect_handler.select_cards_from_pool(
		ctx.owner.player_id, minus_zero, ctx.owner.discard_pile.duplicate(),
		tr("STR_EFF_EBP05_019_PLACE"), 3)
	if placed.size() != 3:
		return
	ctx.effect_handler.place_cards_under_monster(ctx.owner.player_id, placed)

	await ctx.effect_handler.destroy_zone_targets(
		ctx.owner.player_id, ctx.opponent,
		func(_card: Dictionary) -> bool: return true,
		3, tr("STR_EFF_EBP05_019_DESTROY"))

	await ctx.mill(3)

	var king_ghidorah := _discard_matching(ctx.owner, _is_king_ghidorah_battle)
	if king_ghidorah.is_empty():
		return
	var to_play: Array[Dictionary] = await ctx.effect_handler.select_cards_from_pool(
		ctx.owner.player_id, king_ghidorah, ctx.owner.discard_pile.duplicate(),
		tr("STR_EFF_EBP05_019_PLAY"), 0, 3)
	if to_play.is_empty():
		return
	await ctx.effect_handler.play_battle_cards_in_zones(
		ctx.owner, to_play, tr("STR_EFF_EBP05_019_PLAY_PICK"), [], true)


func _discard_matching(owner: PlayerState, filter: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for card in owner.discard_pile:
		if filter.call(card):
			out.append(card)
	return out


func _is_minus_zero(card: Dictionary) -> bool:
	return CardUtils.has_trait(card, CardEnums.CardTrait.MINUS_ZERO)


func _is_minus_zero_cost(card: Dictionary) -> bool:
	return int(card.get("invasion_icon", 0)) > 0 and _is_minus_zero(card)


func _is_king_ghidorah_battle(card: Dictionary) -> bool:
	return CardUtils.is_battle(card) and CardUtils.has_trait(card, CardEnums.CardTrait.KING_GHIDORAH)
