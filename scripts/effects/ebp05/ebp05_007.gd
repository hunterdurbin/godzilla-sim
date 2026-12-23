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
## Rules: Q735 "Q: This card invaded 2 zones from an even-numbered zone. Since
##   it “invaded 2 zones and advanced to an even-numbered zone,” does the
##   effect activate twice? A: No, it does not." Q777 "Q: For an effect like
##   “draw X cards, then discard Y cards,” can you choose the cards to discard
##   from your entire hand, including the cards you just drew? A: Yes, you
##   may." Q778: when the deck cannot supply the draw, draw what remains, form
##   a new deck from the discard pile, then draw the rest. Q779 "Q: Do
##   abilities such as "When this card advances" and "When this card reaches"
##   activate during the End Phase or movement due to an ability? A: Yes, they
##   do."
## Interactions: None
## Implementation notes: <Your Turn> is the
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
