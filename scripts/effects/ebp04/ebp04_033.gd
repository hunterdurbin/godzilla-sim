extends CardEffect
## EBP04-033: Kaizer Ghidorah - Monster Rank 3 (Red, Blue, Green)
## This card can be played by placing it on top of a monster card with 《Monster X》 in
## your zones.
## <Enter> If there are 3 or more different colors among battle cards in your discard
## pile, reduce your opponent’s <Rage> by 1.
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
	return ["weakens_opponent"]


func can_play_as_monster(ctx: EffectContext) -> bool:
	if ctx.card_data.get("played_from_effect", false):
		return false
	return CardUtils.has_trait(ctx.owner.current_monster, CardEnums.CardTrait.MONSTER_X)


func bot_can_fulfill_on_enter(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	return _has_three_colors(owner) and opponent_rage_reducible_now(owner, opponent, effect_handler)


static func _has_three_colors(owner: PlayerState) -> bool:
	return CardUtils.count_distinct_colors(owner.discard_pile, CardUtils.is_battle) >= 3


func on_enter(ctx: EffectContext) -> void:
	if not _has_three_colors(ctx.owner):
		return
	ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 1)
