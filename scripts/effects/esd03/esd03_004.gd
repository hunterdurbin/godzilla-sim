extends CardEffect

## ESD03-004: Godzilla(2026) - Monster Rank 4 (Red)
## <Enter> Reveal from the top of your deck a number of cards equal to the
## number of the zone this card occupies. Add up to 1 red 《Godzilla》 monster
## card from among them to your hand, then return the rest to your deck and
## shuffle.
##
## Tested: Yes
## Known issues: None
## Edge cases: Deck smaller than the zone number → reveal what's there. No
##   red Godzilla monster revealed → the reveal is still shown, nothing is
##   added, and the deck is still shuffled.
## Rules: Q684 "Q: If an effect requires looking at or revealing the top X
##   cards of the deck but there are not enough cards, do you reshuffle the
##   discard pile into a new deck? A: No. Look at as many cards as you can
##   from your deck and the ability is resolved."
## Interactions: None
## Implementation notes: The pick can't be skipped while a valid card is
##   revealed. The English text says "Add up to 1 red 《Godzilla》 monster
##   card"; the Japanese one, which decides, has no 「まで」:
##   「その中から<《ゴジラ》>を持つ赤の怪獣カードを１枚手札に加え」.


func get_bot_tags() -> Array[String]:
	return ["searches_deck"]


func on_enter(ctx: EffectContext) -> void:
	var count: int = ctx.owner.monster_zone
	if count <= 0:
		return
	await ctx.effect_handler.reveal_deck_top_add_to_hand(
		ctx.owner.player_id, count, _is_red_godzilla_monster, "STR_EFF_ESD03_004_SELECT")


func _is_red_godzilla_monster(card: Dictionary) -> bool:
	return CardUtils.is_monster(card) \
			and CardUtils.has_color(card, CardEnums.CardColor.RED) \
			and CardUtils.has_trait(card, CardEnums.CardTrait.GODZILLA)
