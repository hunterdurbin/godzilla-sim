extends CardEffect

## EBP05-066: Heat Ray - Strategy Rank 2 (White)
## <Destroy> all of your opponent's battle cards in the same column as your
## monster card. If you <Destroy> 2 cards this way, increase your monster
## card's <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: A column holds at most 2 of the opponent's zones, so "2" is
##   both. A card a replacement effect moves elsewhere (EBP05-030) was not
##   destroyed and does not count (destroy_zones_reporting_destroyed, as
##   ESD05-005). Columns face across the board
##   (EffectContext.get_opponent_column_zones_with_cards).
## Rules: 5.12.1.2 (the targets are fixed before any is destroyed).
##   Official Q&A: Q757 "Q: What does “Destroy” mean? A: “Destroy” means
##   sending a battle card in a zone to the discard pile. For example, if an
##   effect says “Destroy 1 of your opponent’s Rank 4 or lower battle cards,”
##   you choose one such card and place it into the discard pile." Q813 "Q:
##   What does “same column” mean? A: “Same column” refers to zones aligned
##   vertically. For example, your Zones 3 and 8 correspond to your opponent’s
##   Zones 8 and 3 as the same column."
## Interactions: EBP05-050 Godzilla(2026) counts Heat Rays in play;
##   EBP05-022.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["destroys_zone", "column_dependent_monster_self"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	for opp_zi in get_opponent_column_zones(owner.monster_zone - 1):
		if opponent.zone_has_battle_card(opp_zi):
			return true
	return false


func on_enter(ctx: EffectContext) -> void:
	var targets := ctx.get_opponent_column_zones_with_cards(ctx.owner.monster_zone - 1)
	if targets.is_empty():
		return
	var destroyed := await ctx.effect_handler.destroy_zones_reporting_destroyed(ctx.opponent, targets)
	if destroyed.size() == 2:
		ctx.effect_handler.gain_rage(ctx.owner.player_id, 1, ctx.card_data.get("id", ""))
