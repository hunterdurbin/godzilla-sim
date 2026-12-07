extends CardEffect

## EBP05-007: Godzilla(1993) - Monster Rank 1 (Blue)
## <Your Turn> When this card advances into an even-numbered zone, draw 2
## cards, then discard 2 cards from your hand. (Zones 2, 4, 6 and 8 are
## even-numbered.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Every advance counts — an invasion, an effect, the end-phase
##   advance — one zone at a time, so 1→4 triggers in zones 2 and 4.
## Rules: None
## Interactions: None
## Implementation notes: No official EBP05 rulings yet. <Your Turn> is the
##   "own_turn" key in ON_MONSTER_ADVANCE_ABILITIES (checked when the ability
##   triggers); the even-zone test stays in the body.


func get_bot_tags() -> Array[String]:
	return ["draws_cards"]


const ON_MONSTER_ADVANCE_ABILITIES := [{"own_turn": true}]
func on_monster_advance(ctx: EffectContext, _from_zone: int, to_zone: int) -> void:
	if to_zone % 2 != 0 or to_zone > 8:
		return
	ctx.effect_handler.draw_cards(ctx.owner.player_id, 2)
	await ctx.effect_handler.discard_hand_to(ctx.owner.player_id, maxi(0, ctx.owner.hand.size() - 2))
