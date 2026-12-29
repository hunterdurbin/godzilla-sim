extends CardEffect

## EBP05-032: Rodan(1993) - Battle Rank 3 (Blue)
## <Enter> If there is a battle card with <《Baby Godzilla》>, <《Little
## Godzilla》> or <《Godzilla Jr.》> in your zones, decrease your opponent's
## <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: Only the top card of each zone is a battle card in the zone.
## Rules: Q784 "Q: Can Rage become a negative value when reduced? A: No, it
##   does not. If 【Rage】 is 0, reducing it has no effect." Q790 "Q: If
##   multiple referenced cards exist, does the effect apply multiple times
##   (e.g., double or triple)? A: No, it does not. It only checks whether the
##   condition is met or not."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	return opponent_rage_reducible_now(owner, opponent, effect_handler) \
			and owner.has_battle_card_matching(_is_offspring)


func on_enter(ctx: EffectContext) -> void:
	if not ctx.owner.has_battle_card_matching(_is_offspring):
		return
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)


static func _is_offspring(card: Dictionary) -> bool:
	return CardUtils.has_any_trait(card, CardUtils.GODZILLA_OFFSPRING_TRAITS)
