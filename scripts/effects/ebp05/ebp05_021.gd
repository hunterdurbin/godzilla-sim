extends CardEffect

## EBP05-021: King Ghidorah(1972) - Monster Rank 3 (Green)
## Each time this card's <Rage> increases, you may place 1 monster card with
## <《King Ghidorah》> from your discard pile underneath this card.
##
## Tested: Yes
## Known issues: None
## Edge cases: A Rage increase of N is N increases, each resolved on its own;
##   the engine submits one standby entry per point.
## Rules: Q381 — "Q: For an ability that triggers “each time 【Rage】
##   increases,” if Rage increases by 3 at once, can you resolve the effect
##   three times together? A: No, you may not. In general, effects are
##   resolved one at a time. If the effect can be shortcut, it may be, but if
##   each resolution changes the outcome (such as discarding cards from the
##   top of the deck), you must resolve them one at a time." Each placement
##   changes the discard pile, so each resolves on its own. Only the topmost
##   card's ability is active (3.2.3.1), so a buried copy does not trigger.
##   Official Q&A: Q716 "Q: Can the card you discarded to gain 【Rage】 itself
##   be placed under this card? A: Yes, you may." Q737 "Q: If 【Rage】 increases
##   by more than 1, does it activate the same number of times? A: Yes, it
##   does."
## Interactions: The placed cards stay in the invading monster's stack when a
##   monster is played on top (3.3.2, 3.2.4).
## Implementation notes: No bot tag: the
##   placement changes no score the bot reads.


func bot_can_fulfill_on_rage_changed(owner: PlayerState, _opponent: PlayerState) -> bool:
	for card in owner.discard_pile:
		if _is_king_ghidorah_monster(card):
			return true
	return false


const ON_RAGE_CHANGED_ABILITIES := [{"direction": "increase"}]
func on_rage_changed(ctx: EffectContext, _old_rage: int, _new_rage: int) -> void:
	if not bot_can_fulfill_on_rage_changed(ctx.owner, ctx.opponent):
		return
	var chosen: Dictionary = await ctx.effect_handler.search_discard(
		ctx.owner.player_id, _is_king_ghidorah_monster, tr("STR_EFF_EBP05_021_PROMPT"), true)
	if chosen.is_empty():
		return
	var placed: Array[Dictionary] = [chosen]
	ctx.effect_handler.place_cards_under_monster(ctx.owner.player_id, placed)


func _is_king_ghidorah_monster(card: Dictionary) -> bool:
	return CardUtils.is_monster(card) and CardUtils.has_trait(card, CardEnums.CardTrait.KING_GHIDORAH)
