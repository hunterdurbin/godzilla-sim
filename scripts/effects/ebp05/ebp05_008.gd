extends CardEffect

## EBP05-008: Godzilla(1994) - Monster Rank 2 (Blue)
## <Enter> If this card is in an odd-numbered zone, play 1 battle card with
## <Evolution> and <《Baby Godzilla》> or <《Little Godzilla》> from your discard
## pile. (Zones 1, 3, 5 and 7 are odd-numbered.)
##
## Tested: Yes
## Known issues: None
## Edge cases: The play is mandatory while a matching card and a legal zone
##   exist; the player picks the zone (any legal zone).
## Rules: Q780 "Q: When playing a battle card via a card effect, can it be
##   played regardless of the zone where the opponent’s monster is? A: Yes,
##   you may play it. For example, when playing a card via a strategy card, as
##   long as the conditions written on that strategy card (such as traits or
##   card name) are met, you may play it regardless of the zone of the monster
##   card."
## Interactions: EBP05-033 Little Godzilla, EBP04 Baby Godzilla cards.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["plays_from_discard"]


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.monster_zone % 2 == 1 and owner.discard_pile.any(_is_target)


func on_enter(ctx: EffectContext) -> void:
	if ctx.owner.monster_zone % 2 != 1 or not ctx.owner.discard_pile.any(_is_target):
		return
	if ctx.effect_handler.legal_play_zones(ctx.owner.player_id, {}).is_empty():
		return
	var selected := await ctx.effect_handler.search_discard(
		ctx.owner.player_id, _is_target, tr("STR_EFF_EBP05_008_PROMPT"), false)
	if selected.is_empty():
		return
	await ctx.effect_handler.play_from_discard(ctx.owner.player_id, selected)


static func _is_target(card: Dictionary) -> bool:
	return CardUtils.is_battle(card) and card.has("evolution_rank") \
			and CardUtils.has_any_trait(card, [CardEnums.CardTrait.BABY_GODZILLA, CardEnums.CardTrait.LITTLE_GODZILLA])
