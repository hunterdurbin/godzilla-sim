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
##   With no legal zone among zones 1–5 there is nothing to play, so no
##   search.
## Rules: "Identical" = the same card (base id).
## Interactions: Fuels EBP05-011's strategy recursion deck plan.
## Implementation notes: No official EBP05 rulings yet. The engine resolves
##   an effect destroy's on_destroy at once (DestructionEngine), gated by
##   TRIGGER_FILTERS "caused_by_opponent".


const TRIGGER_FILTERS = {
	"on_destroy": {"caused_by_opponent": true},
}


func get_bot_tags() -> Array[String]:
	return ["searches_deck", "plays_other_cards"]


func on_destroy(ctx: EffectContext, _zone_idx: int) -> void:
	var base_id := CardUtils.base_id(ctx.card_data)
	var is_copy := func(card: Dictionary) -> bool: return CardUtils.base_id(card) == base_id
	if not ctx.owner.main_deck.any(is_copy):
		return
	var zones: Array[int] = []
	for zone_idx in ctx.effect_handler.legal_play_zones(ctx.owner.player_id, ctx.card_data):
		if zone_idx < 5:
			zones.append(zone_idx)
	if zones.is_empty():
		return
	var found := await ctx.effect_handler.search_deck(
		ctx.owner.player_id, is_copy, tr("STR_EFF_EBP05_034_SEARCH"), true)
	if found.is_empty():
		return
	var zone_idx: int = await ctx.effect_handler.select_zone_target(
		ctx.owner.player_id, ctx.owner.player_id, zones,
		tr("STR_EFF_EBP05_034_ZONE"), false, base_id)
	if zone_idx < 0:
		zone_idx = zones[0]
	ctx.effect_handler.play_battle_card_from_deck(ctx.owner.player_id, found, zone_idx)
