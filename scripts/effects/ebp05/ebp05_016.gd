extends CardEffect

## EBP05-016: King Ghidorah(2026) - Monster Rank 3 (Green)
## <Enter> Play 1 battle card with <Revenge> from your discard pile in a zone
## adjacent to this card.
##
## Tested: Yes
## Known issues: None
## Edge cases: The play is mandatory while a <Revenge> battle card and a
##   legal adjacent zone exist.
## Rules: A card has <Revenge> when its script has a <Revenge> ability
##   (EffectHandler.card_has_revenge, 12.7).
##   Official Q&A: Q780 "Q: When playing a battle card via a card effect, can
##   it be played regardless of the zone where the opponent’s monster is? A:
##   Yes, you may play it. For example, when playing a card via a strategy
##   card, as long as the conditions written on that strategy card (such as
##   traits or card name) are met, you may play it regardless of the zone of
##   the monster card."
## Interactions: EBP05-042 KIDS, EBP02/EBP03 King Ghidorah <Revenge> cards.
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["plays_from_discard"]


func on_enter(ctx: EffectContext) -> void:
	var handler := ctx.effect_handler
	var is_target := func(card: Dictionary) -> bool:
		return CardUtils.is_battle(card) and handler.card_has_revenge(card)
	if not ctx.owner.discard_pile.any(is_target):
		return
	var adjacent: Array[int] = handler.legal_play_zones(ctx.owner.player_id, {}, ctx.owner.monster_zone - 1)
	if adjacent.is_empty():
		return
	var selected := await handler.search_discard(
		ctx.owner.player_id, is_target, tr("STR_EFF_EBP05_016_PROMPT"), false)
	if selected.is_empty():
		return
	var zone_idx: int = await handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, adjacent,
		tr("STR_EFF_PLAY_ADJ_ZONE"), false, CardUtils.base_id(selected))
	if zone_idx < 0:
		zone_idx = adjacent[0]
	await handler.play_from_discard(ctx.owner.player_id, selected, zone_idx)
