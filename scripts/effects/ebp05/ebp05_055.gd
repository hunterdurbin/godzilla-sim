extends CardEffect

## EBP05-055: Final Battle - Strategy Rank 8 (Red)
## <Destroy> all of your opponent's battle cards in zones with numbers equal
## to or lower than the zone your monster card occupies.
## <Dominate> You can play this card from your hand with its rank reduced by
## 2. (Active if your monster card is in the same zone as or a zone ahead of
## your opponent's monster card.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Zone numbers are each player's own (your monster in zone 5 →
##   the opponent's zones 1–5). The targets are fixed before any is
##   destroyed (5.12.1.2).
## Rules: <Dominate> (12.10).
##   Official Q&A: Q727 "Q: Specifically, how is the destruction performed? A:
##   For example, if your monster card is in Zone 8, you can destroy all
##   battle cards in your opponent's zones. If it is in Zone 6, you destroy
##   the battle cards in your opponent's Zones 1–6."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT, CardEnums.EffectCategory.CONTINUOUS]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return not _targets(owner, opponent).is_empty()


func get_play_rank_modifier_for_card(ctx: EffectContext, target_card: Dictionary) -> int:
	if target_card.get("id") != ctx.card_data.get("id"):
		return 0
	return -2 if ctx.is_dominate() else 0


func on_enter(ctx: EffectContext) -> void:
	var targets := _targets(ctx.owner, ctx.opponent)
	if not targets.is_empty():
		await ctx.effect_handler.destroy_zones(ctx.opponent, targets)


static func _targets(owner: PlayerState, opponent: PlayerState) -> Array[int]:
	var out: Array[int] = []
	for zi in range(mini(owner.monster_zone, 8)):
		if opponent.zone_has_battle_card(zi):
			out.append(zi)
	return out
