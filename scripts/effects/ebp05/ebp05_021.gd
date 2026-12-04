extends CardEffect

## EBP05-021: King Ghidorah(1972) - Monster Rank 3 (Green)
## Each time this card's <Rage> increases, you may place 1 monster card with
## <《King Ghidorah》> from your discard pile underneath this card.
##
## Tested: Yes
## Known issues: None
## Edge cases: A Rage increase of N is N increases, each resolved on its own
##   (Q381); the engine submits one standby entry per point.
## Rules: Q381 — "if Rage increases by 3 at once, can you resolve the effect
##   three times together? A: No, you may not. In general, effects are
##   resolved one at a time." Only the topmost card's ability is active
##   (3.2.3.1), so a buried copy does not trigger.
## Interactions: The placed cards stay in the invading monster's stack when a
##   monster is played on top (5.11.2).
## Implementation notes: No official EBP05 rulings yet.


const TRIGGER_FILTERS = {
	"on_rage_changed": {"direction": "increase"},
}


func get_bot_tags() -> Array[String]:
	return ["boosts_threat"]


func bot_can_fulfill_on_rage_changed(owner: PlayerState, _opponent: PlayerState) -> bool:
	return not _king_ghidorah_monsters(owner).is_empty()


func on_rage_changed(ctx: EffectContext, _old_rage: int, _new_rage: int) -> void:
	var matching := _king_ghidorah_monsters(ctx.owner)
	if matching.is_empty():
		return
	var chosen: Array[Dictionary] = await ctx.effect_handler.select_cards_from_pool(
		ctx.owner.player_id, matching, ctx.owner.discard_pile.duplicate(),
		tr("STR_EFF_EBP05_021_PROMPT"), 1)
	if chosen.is_empty():
		return
	ctx.effect_handler.place_cards_under_monster(ctx.owner.player_id, chosen)


func _king_ghidorah_monsters(owner: PlayerState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for card in owner.discard_pile:
		if CardUtils.is_monster(card) and CardUtils.has_trait(card, CardEnums.CardTrait.KING_GHIDORAH):
			out.append(card)
	return out
