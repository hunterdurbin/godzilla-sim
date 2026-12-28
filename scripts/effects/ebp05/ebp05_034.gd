extends CardEffect

## EBP05-034: Destoroyah Aggregate Form - Battle Rank 4 (Blue)
## When this card is <Destroy> by your opponent's effect, you may search your
## deck for up to 1 card identical to this card, play it in any of zones
## 1–5, then shuffle your deck.
##
## Tested: Yes
## Known issues: None
## Edge cases: Crush and Overload are rule actions, not effects: no trigger.
##   A replacement that moves it instead (not destroyed) does not trigger.
##   No copy left in the deck: nothing is played, but the deck is still
##   shuffled (Q799).
##   You are asked before you search. If you decline, the deck is not shuffled:
##   assumed, no ruling says so (EC-7, comprehensive_rules/edge-cases.md).
## Rules: "Identical" = the same card (base id).
##   Official Q&A: Q798 "Q: If a valid card exists in the deck when searching,
##   can you choose not to find it? A: Yes, you may." Q799: with no valid
##   target left in the deck, nothing happens: shuffle the deck and continue.
##   Q800 "Q: Does “same card” mean cards with the same card name? A: No.
##   “Same card” refers to cards with the same card number. Cards with
##   identical card numbers count as the same card regardless of their name
##   variations."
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
	var found := await ctx.effect_handler.may_search_deck(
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
