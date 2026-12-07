extends CardEffect
## EBP04-034: Kaizer Ghidorah - Monster Rank 3 (Red, Blue, Green)
## This card can be played by placing it on top of a monster card with 《Monster X》 in
## your zones.
## <Enter> If there are 3 or more different colors among battle cards in your discard
## pile, <Destroy> 1 of your opponent’s rank 5 or lower battle cards.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


## Predecessor traits this card accepts as an alt rank-up bridge. Used by
## DeckValidator to suppress the no-shared-traits warning.
const RANKUP_ALT_PREDECESSOR_TRAITS := [CardEnums.CardTrait.MONSTER_X]


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_bot_destroy_max_rank(_owner: PlayerState, _opponent: PlayerState) -> int:
	return 5


func can_play_as_monster(ctx: EffectContext) -> bool:
	if ctx.card_data.get("played_from_effect", false):
		return false
	return CardUtils.has_trait(ctx.owner.current_monster, CardEnums.CardTrait.MONSTER_X)


func bot_can_fulfill_on_enter(_owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return not opponent.get_battle_card_zone_indices().is_empty()


func on_enter(ctx: EffectContext) -> void:
	if _count_discard_colors(ctx) < 3:
		return
	await ctx.effect_handler.destroy_zone_target(
		ctx.owner.player_id, ctx.opponent,
		func(card: Dictionary) -> bool: return ctx.field_rank(card, ctx.opponent.player_id) <= 5,
		tr("STR_EFF_DESTROY_OPP_RANK_LOWER_FMT") % 5)


func _count_discard_colors(ctx: EffectContext) -> int:
	var colors: Array[int] = []
	for card in ctx.owner.discard_pile:
		if CardUtils.is_battle(card):
			for c: int in card.get("colors", []):
				if c not in colors:
					colors.append(c)
	return colors.size()
