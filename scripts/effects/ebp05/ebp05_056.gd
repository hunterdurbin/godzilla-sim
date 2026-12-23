extends CardEffect

## EBP05-056: Uranium Heat Ray - Strategy Rank 2 (Blue)
## Choose 1 battle card with <《Rodan》> in your zones. <Destroy> all of your
## opponent's battle cards in the same column as it.
##
## Tested: Yes
## Known issues: None
## Edge cases: The choice is mandatory when a Rodan battle card exists; with
##   none, nothing happens. Columns face across the board
##   (CardEffect.get_opponent_column_zones).
## Rules: 5.12.1.2 (the targets are fixed before any is destroyed).
##   Official Q&A: Q757 "Q: What does “Destroy” mean? A: “Destroy” means
##   sending a battle card in a zone to the discard pile. For example, if an
##   effect says “Destroy 1 of your opponent’s Rank 4 or lower battle cards,”
##   you choose one such card and place it into the discard pile." Q813 "Q:
##   What does “same column” mean? A: “Same column” refers to zones aligned
##   vertically. For example, your Zones 3 and 8 correspond to your opponent’s
##   Zones 8 and 3 as the same column."
## Interactions: Rodan battle cards.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	for zi in _rodan_zones(owner):
		for opp_zi in get_opponent_column_zones(zi):
			if opponent.zone_has_battle_card(opp_zi):
				return true
	return false


func get_bot_zone_target(owner: PlayerState, opponent: PlayerState, _card: Dictionary, target_player_id: int, valid_zones: Array[int], prompt: String) -> int:
	# The Rodan whose column holds the most opponent cards.
	if target_player_id != owner.player_id or prompt != tr("STR_EFF_EBP05_056_PROMPT"):
		return -1
	var best: int = -1
	var best_count: int = -1
	for zi in valid_zones:
		var count: int = 0
		for opp_zi in get_opponent_column_zones(zi):
			if opponent.zone_has_battle_card(opp_zi):
				count += 1
		if count > best_count:
			best = zi
			best_count = count
	return best


func on_enter(ctx: EffectContext) -> void:
	var rodans := _rodan_zones(ctx.owner)
	if rodans.is_empty():
		return
	var chosen: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, rodans, tr("STR_EFF_EBP05_056_PROMPT"))
	if chosen not in rodans:
		chosen = rodans[0]
	var targets := ctx.get_opponent_column_zones_with_cards(chosen)
	if not targets.is_empty():
		await ctx.effect_handler.destroy_zones(ctx.opponent, targets)


static func _rodan_zones(owner: PlayerState) -> Array[int]:
	return owner.get_battle_card_zone_indices_matching(
		func(card: Dictionary) -> bool: return CardUtils.has_trait(card, CardEnums.CardTrait.RODAN))
