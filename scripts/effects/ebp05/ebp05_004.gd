extends CardEffect

## EBP05-004: Godzilla(2026) - Monster Rank 4 (Red)
## <Enter> If there is a card with <《MINUS ZERO》> in your discard pile,
## advance this card to zone 5.
##
## Tested: Yes
## Known issues: None
## Edge cases: Already in zone 5 or beyond → it does not move.
## Rules: Q760: mandatory (no prompt). Q762 "Q: If an effect says “advance to
##   zone X,” and that zone is behind the current zone, does the monster card
##   retreat? A: No, it does not. For example, if a monster in Zone 8 is
##   instructed to “advance to Zone 6,” nothing happens." Q763 "Q: If an
##   effect says “advance to zone X,” and that zone is the same as the current
##   zone, is the monster considered to have advanced? A: No, it does not."
##   Q761: a monster that advances through several zones destroys the battle
##   cards in each of them (Crush, per step).
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["advances_self"]


func get_bot_max_advance_zone(_owner: PlayerState, _opponent: PlayerState) -> int:
	return 5


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.monster_zone < 5 and owner.discard_pile.any(CardUtils.is_minus_zero)


func on_enter(ctx: EffectContext) -> void:
	if not ctx.owner.discard_pile.any(CardUtils.is_minus_zero) or ctx.owner.monster_zone >= 5:
		return
	ctx.effect_handler.advance_monster_to_zone(ctx.owner.player_id, 5)
