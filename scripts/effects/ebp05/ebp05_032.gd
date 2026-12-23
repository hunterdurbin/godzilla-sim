extends CardEffect

## EBP05-032: Rodan(1993) - Battle Rank 3 (Blue)
## <Enter> If there is a battle card with <《Baby Godzilla》>, <《Little
## Godzilla》> or <《Godzilla Jr.》> in your zones, decrease your opponent's
## <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: Only the top card of each zone is a battle card in the zone.
## Rules: None
## Interactions: None
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## The reduction resolves on our turn (<Enter>): what it can take now.
	return opponent_rage_reducible_now(owner, opponent, effect_handler) and owner.has_battle_card_matching(_is_offspring)


func on_enter(ctx: EffectContext) -> void:
	if not ctx.owner.has_battle_card_matching(_is_offspring):
		return
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)


static func _is_offspring(card: Dictionary) -> bool:
	return CardUtils.has_any_trait(card, CardUtils.GODZILLA_OFFSPRING_TRAITS)
