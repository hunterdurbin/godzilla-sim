extends CardEffect
## EBP04-012: Biollante Plant Beast Form - Monster Rank 3 (Blue)
## You may play this card from your hand by placing 1 rank III card from your monster
## deck under one of your rank II  《Biollante》 monster cards. (You may play this card
## from rank II.)
## <Enter> Play “Tentacles” tokens in all zones adjacent to this card. (Tokens are
## prepared separately from your deck and must be played as many as possible. Maximum of
## 3.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: The tokens go to this card's owner's zones adjacent to its monster
##   zone only: 4.4.5.2 also makes your zone 8 adjacent to your opponent's
##   zone 8 (ADR 0010, over Q565), but you play cards only into your own
##   zones, so that zone is never a choice. Q565 (2026/07/04): "Q: What
##   exactly are “all adjacent zones”? A: For example, if this card is in
##   Zone 8, it refers to both Zones 3 and 7. If it is in Zone 1, it refers
##   only to Zone 2." — the same result here.
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["plays_other_cards"]


func can_play_as_monster(ctx: EffectContext) -> bool:
	if ctx.card_data.get("played_from_effect", false):
		return false
	if ctx.owner.current_monster.get("rank", 0) != 2:
		return false
	if not CardUtils.has_trait(ctx.owner.current_monster, CardEnums.CardTrait.BIOLLANTE):
		return false
	for card in ctx.owner.monster_deck:
		if card.get("rank", 0) == 3:
			return true
	return false


func apply_play_cost(ctx: EffectContext, zone_index: int) -> bool:
	if zone_index != -1:
		return true # Not a monster alt-cost play
	var rank3_cards: Array[Dictionary] = []
	for card in ctx.owner.monster_deck:
		if card.get("rank", 0) == 3:
			rank3_cards.append(card)
	if rank3_cards.is_empty():
		return false
	var chosen := await ctx.effect_handler.select_cards_from_pool(
		ctx.owner.player_id, rank3_cards, ctx.owner.monster_deck,
		tr("STR_EFF_EBP04_012_PROMPT"), 1)
	if chosen.is_empty():
		return false
	ctx.effect_handler.place_cards_under_monster(ctx.owner.player_id, [chosen[0]])
	return true


func on_enter(ctx: EffectContext) -> void:
	var monster_idx: int = ctx.owner.monster_zone - 1
	var valid_adjacent: Array[int] = ctx.effect_handler.legal_play_zones(ctx.owner.player_id, {}, monster_idx)
	if valid_adjacent.is_empty():
		return
	# Play a Tentacles token into each adjacent zone (max 3, capped by the natural
	# adjacency count), each in a different zone per rule 5.11.1.3.
	await ctx.effect_handler.create_tokens_in_zones(
		ctx.owner, "EBP02-T02", mini(valid_adjacent.size(), 3), valid_adjacent,
		"STR_EFF_EBP02_035_TOKEN_FMT")
