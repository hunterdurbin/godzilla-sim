extends CardEffect

## EBP05-004: Godzilla(2026) - Monster Rank 4 (Red)
## <Enter> If there is a card with <《MINUS ZERO》> in your discard pile,
## advance this card to zone 5.
##
## Tested: Yes
## Known issues: None
## Edge cases: Already in zone 5 or beyond → it does not move.
## Rules: None
## Interactions: None
## Implementation notes: No official EBP05 rulings yet.


func get_bot_tags() -> Array[String]:
	return ["advances_self"]


func get_bot_max_advance_zone(_owner: PlayerState, _opponent: PlayerState) -> int:
	return 5


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.monster_zone < 5 and owner.discard_pile.any(_is_minus_zero)


func on_enter(ctx: EffectContext) -> void:
	if not ctx.owner.discard_pile.any(_is_minus_zero) or ctx.owner.monster_zone >= 5:
		return
	ctx.effect_handler.advance_monster_to_zone(ctx.owner.player_id, 5)


static func _is_minus_zero(card: Dictionary) -> bool:
	return CardUtils.has_trait(card, CardEnums.CardTrait.MINUS_ZERO)
