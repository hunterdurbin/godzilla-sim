extends CardEffect

## EBP05-034: Destoroyah Aggregate Form - Battle Rank 4 (Blue)
## When this card is <Destroy> by your opponent's effect, search your deck
## for up to 1 card with the same name as this card, play it in any zone from
## 1 to 5, then shuffle your deck.
##
## Tested: Yes
## Known issues: None
## Edge cases: Crush and Overload are rule actions, not effects: no trigger.
##   A replacement that moves it instead (not destroyed) does not trigger.
##   No copy left in the deck: nothing is played, but the deck is still
##   shuffled (Q799).
##   The text has no "you may": you always search and shuffle, and may take
##   no card.
## Rules: "The same name" = the same card number (base id), by Q800: the
##   other cards named Destoroyah Aggregate Form are not found.
##   Q800 "Q: Does “same card” mean cards with the same card name? A: No.
##   “Same card” refers to cards with the same card number. Cards with
##   identical card numbers count as the same card regardless of their name
##   variations."
##   Q798 "Q: If a valid card exists in the deck when searching,
##   can you choose not to find it? A: Yes, you may." Q799: with no valid
##   target left in the deck, nothing happens: shuffle the deck and continue.
## Interactions: Fuels EBP05-011's strategy recursion deck plan.
## Implementation notes: The engine resolves
##   an effect destroy's on_destroy at once (DestructionEngine), gated by
##   "caused_by_opponent" in ON_DESTROY_ABILITIES.


func get_bot_tags() -> Array[String]:
	return ["searches_deck", "plays_other_cards"]


const ON_DESTROY_ABILITIES := [{"caused_by_opponent": true}]
func on_destroy(ctx: EffectContext, _zone_idx: int) -> void:
	var base_id := CardUtils.base_id(ctx.card_data)
	var is_copy := func(card: Dictionary) -> bool: return CardUtils.base_id(card) == base_id
	var zones: Array[int] = []
	for zone_idx in ctx.effect_handler.legal_play_zones(ctx.owner.player_id, ctx.card_data):
		if zone_idx < 5:
			zones.append(zone_idx)
	# Q799: the search shuffles the deck even when no copy is left.
	var found := await ctx.effect_handler.search_deck(
		ctx.owner.player_id, is_copy, "STR_EFF_EBP05_034_SEARCH")
	if found.is_empty():
		return
	if zones.is_empty():
		return  # unreachable: only EBP02-055 blocks zones (one column)
	var zone_idx: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, zones,
		"STR_EFF_EBP05_034_ZONE", false, base_id)
	if zone_idx < 0:
		zone_idx = zones[0]
	ctx.effect_handler.play_battle_card_from_deck(ctx.owner.player_id, found, zone_idx)
