extends CardEffect

## EBP05-010: Godzilla(1995) - Monster Rank 4 (Blue)
## If this card is in zones 6–8, this card gets -30,000 threat.
## If this card is in an odd-numbered zone, all of your battle cards with
## <《Baby Godzilla》>, <《Little Godzilla》> or <《Godzilla Jr.》> in zones
## adjacent to this card gain +5,000 counter power.
## <Enter> If this card is in an even-numbered zone, decrease your opponent's
## <Rage> by 1 for each blue battle card in your zones.
##
## Tested: Yes
## Known issues: None
## Edge cases: Only the top card of each zone is a battle card in the zone.
## Rules: Q785 "Q: When counting the number of battle cards in a zone, do
##   cards underneath stacked cards also count? A: No, they are not included.
##   Cards stacked underneath are not considered to be in the zone."
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_cp", "weakens_opponent"]


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	return owner.monster_zone % 2 == 0 and opponent_rage_reducible_now(owner, opponent, effect_handler) \
			and owner.has_battle_card_matching(_is_blue)


func get_threat_level_modifier(ctx: EffectContext) -> int:
	return -30000 if ctx.owner.monster_zone >= 6 else 0


func get_field_cp_modifiers(ctx: EffectContext) -> Dictionary:
	var mods := {}
	if ctx.owner.monster_zone % 2 != 1:
		return mods
	for zone_idx in get_adjacent_zones(ctx.owner.monster_zone - 1):
		var top := ctx.owner.get_zone_top_card(zone_idx)
		if CardUtils.is_battle(top) and CardUtils.has_any_trait(top, CardUtils.GODZILLA_OFFSPRING_TRAITS):
			mods[zone_idx] = 5000
	return mods


func on_enter(ctx: EffectContext) -> void:
	if ctx.owner.monster_zone % 2 != 0:
		return
	var blue: int = ctx.owner.count_battle_cards_matching(_is_blue)
	if blue > 0:
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, blue)


static func _is_blue(card: Dictionary) -> bool:
	return CardUtils.is_battle(card) and CardUtils.has_color(card, CardEnums.CardColor.BLUE)
