extends CardEffect

## EBP05-014: King Ghidorah(2026) - Monster Rank 2 (Green)
## <Enter> Search your deck for 1 card with <《King Ghidorah》>, send it to
## your discard pile, then shuffle your deck.
##
## Tested: Yes
## Known issues: None
## Edge cases: No King Ghidorah card in the deck → nothing is sent, but the
##   deck is still shuffled (Q799).
## Rules: None
## Interactions: Fuels EBP05-019 / EBP05-021 / EBP05-049 (discard counts).
## Implementation notes: No card-specific rulings (only the generic <Enter>
##   rulings Q755/Q756/Q758 apply).


func get_bot_tags() -> Array[String]:
	return ["searches_deck", "mill_self"]


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.main_deck.any(_is_king_ghidorah)


func on_enter(ctx: EffectContext) -> void:
	# Q799: the search shuffles the deck even when nothing matches.
	var selected := await ctx.effect_handler.search_deck(
		ctx.owner.player_id, _is_king_ghidorah, tr("STR_EFF_EBP05_014_PROMPT"), false)
	if selected.is_empty():
		return
	var sent: Array[Dictionary] = [selected]
	ctx.effect_handler.discard_cards(ctx.owner.player_id, sent)


static func _is_king_ghidorah(card: Dictionary) -> bool:
	return CardUtils.has_trait(card, CardEnums.CardTrait.KING_GHIDORAH)
