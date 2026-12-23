extends CardEffect

## EBP05-061: King Ghidorah Appears - Strategy Rank 3 (Green)
## Play 1 battle card with <《King Ghidorah》> from your discard pile whose
## rank is less than or equal to the number of the zone your monster card is
## in.
##
## Tested: Yes
## Known issues: None
## Edge cases: The play is mandatory while an eligible card exists; the
##   owner picks the card, then a legal zone. The rank is the printed rank
##   (the card is in the discard pile), so rank 23 cards never qualify.
## Rules: Q780 "Q: When playing a battle card via a card effect, can it be
##   played regardless of the zone where the opponent’s monster is? A: Yes,
##   you may play it. For example, when playing a card via a strategy card, as
##   long as the conditions written on that strategy card (such as traits or
##   card name) are met, you may play it regardless of the zone of the monster
##   card."
## Interactions: King Ghidorah battle cards (EBP05-048 G Ghidorah needs zone 8).
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["plays_from_discard"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return not _eligible(owner).is_empty()


func on_enter(ctx: EffectContext) -> void:
	var eligible := _eligible(ctx.owner)
	if eligible.is_empty():
		return
	var chosen: Dictionary = await ctx.effect_handler.select_from_cards(
		ctx.owner.player_id, eligible, ctx.owner.discard_pile.duplicate(),
		tr("STR_EFF_EBP05_061_PROMPT"), false)
	if chosen.is_empty():
		chosen = eligible[0]
	await ctx.effect_handler.play_from_discard(ctx.owner.player_id, chosen)


static func _eligible(owner: PlayerState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for card: Dictionary in owner.discard_pile:
		if CardUtils.is_battle(card) and CardUtils.has_trait(card, CardEnums.CardTrait.KING_GHIDORAH) \
				and int(card.get("rank", 0)) <= owner.monster_zone:
			out.append(card)
	return out
