extends CardEffect

## EBP03-067: Monster X - Battle Rank 5 (White)
## <Your Turn> When this card is discarded from your hand, if there are 2 or more colors
## among battle cards in your zones, play this card and <Destroy> up to 1 of your
## opponent’s lowest ranked battle cards in their zones.
## This card’s counter power X is equal to 3000 multiplied by the number of different
## colors among other battle cards in your zones. (White also counts as a color.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: No official Q&A fixes when the 2-color condition is checked (Q383
##   rules that playing via effects ignores the monster zone; Q425, Q431,
##   Q437 and Q483 rule on other points). The engine checks it once, at
##   the moment this card is discarded (e.g. as an invasion cost) — it is NOT
##   re-checked after invasion movement/crush. Only the counter power X reads
##   the board continuously.
## Interactions: None
## Implementation notes: <Your Turn> is the declared "own_turn" key; the
##   2-color check is the ability_applies hook (trigger time, via TriggerGate);
##   the play/destroy body still resolves post-movement.
##   Counter power X is a variable BASE stat (get_variable_counter_power), not
##   a modifier — it shows as "Base power" in breakdowns and is not
##   engagement-gated.


func get_bot_tags() -> Array[String]:
	return ["plays_from_discard", "destroys_zone", "boosts_cp"]


func ability_applies(ctx: EffectContext, event: TriggerEvent, _ability: int) -> bool:
	# 2-color check, evaluated once at discard time (e.g. as invasion cost);
	# not re-checked after invasion movement/crush.
	if event.method != "on_discard_from_hand":
		return true
	var battle_cards := ctx.owner.get_battle_cards_matching(CardUtils.is_battle)
	return CardUtils.count_distinct_colors(battle_cards) >= 2


const ON_DISCARD_FROM_HAND_ABILITIES := [{"own_turn": true}]
func on_discard_from_hand(ctx: EffectContext) -> void:
	# Play self from discard
	await ctx.effect_handler.play_from_discard(ctx.owner.player_id, ctx.card_data)

	# Destroy up to 1 of opponent's lowest ranked battle cards
	var lowest_rank: int = ctx.effect_handler.get_lowest_field_rank(ctx.opponent.player_id)
	if lowest_rank >= 0:
		await ctx.effect_handler.destroy_zone_target(
			ctx.owner.player_id, ctx.opponent,
			func(card: Dictionary) -> bool: return ctx.field_rank(card, ctx.opponent.player_id) == lowest_rank,
			tr("STR_EFF_DESTROY_OPP_LOWEST_OR_SKIP"))


func get_variable_counter_power(ctx: EffectContext) -> int:
	# CP = 3000 * number of different colors among OTHER battle cards in zones
	var colors: Array[int] = []
	var my_zone: int = find_zone_of_card(ctx)
	for i in range(8):
		if i == my_zone:
			continue
		var zone_card := ctx.owner.get_zone_top_card(i)
		if not zone_card.is_empty() and CardUtils.is_battle(zone_card):
			for c: int in zone_card.get("colors", []):
				if c not in colors:
					colors.append(c)
	return 3000 * colors.size()
