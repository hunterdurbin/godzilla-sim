extends CardEffect

## EBP05-057: Operation Freezing Maser! - Strategy Rank 3 (Blue)
## Choose 1 of the following:
## • Choose 1 of your opponent's zones. <Destroy> all of your opponent's
##   rank 4 or lower battle cards in that zone and adjacent zones.
## • <Destroy> 1 of your opponent's battle cards with <《Destoroyah》>.
##
## Tested: Yes
## Known issues: None
## Edge cases: Either mode may be chosen even when it would destroy nothing.
##   The zone mode offers all 8 opponent zones; ranks are current field
##   ranks. The Destoroyah destroy is mandatory when one is in play.
## Rules: 5.12.1.2 (the zone mode fixes its targets before destroying).
##   Official Q&A: Q815 "Q: What are “adjacent zones”? A: “Adjacent zones” are
##   zones connected horizontally or vertically. For example, Zone 7 is
##   adjacent to Zones 4, 6, and 8."
## Interactions: EBP05-035 places this card under itself from the hand;
##   Destoroyah battle cards.
## Implementation notes: None


const MAX_RANK := 4


func get_bot_tags() -> Array[String]:
	return ["destroys_zone"]


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.ONE_SHOT]


func get_bot_destroy_max_rank(_owner: PlayerState, _opponent: PlayerState) -> int:
	return MAX_RANK


func bot_can_fulfill_on_enter(_owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	return opponent.has_battle_card_matching(func(card: Dictionary) -> bool:
		return int(card.get("rank", 0)) <= MAX_RANK \
			or CardUtils.has_trait(card, CardEnums.CardTrait.DESTOROYAH))


func get_bot_choice(_owner: PlayerState, opponent: PlayerState, _card: Dictionary, options: Array[String], prompt: String, _effect_handler: EffectHandler = null) -> int:
	# Mode: the Destoroyah destroy when there is one to destroy and the best
	# zone pick (get_bot_zone_target's) would destroy at most one card (a
	# Destoroyah battle card is rank 6+, out of the zone mode's reach); else
	# the zone mode.
	if options.size() != 2 or prompt != tr("STR_EFF_EBP05_057_CHOICE"):
		return -1
	if not opponent.has_battle_card_matching(func(card: Dictionary) -> bool:
			return CardUtils.has_trait(card, CardEnums.CardTrait.DESTOROYAH)):
		return 0
	var zone_best: int = 0
	for zone_idx in range(8):
		zone_best = maxi(zone_best, bot_zone_mode_hits(opponent, zone_idx))
	return 1 if zone_best <= 1 else 0


func get_bot_zone_target(owner: PlayerState, opponent: PlayerState, _card: Dictionary, target_player_id: int, valid_zones: Array[int], prompt: String) -> int:
	# The zone mode's pick: where it destroys the most cards, an empty zone
	# included (the mode choice counted the same).
	if target_player_id == owner.player_id or prompt != tr("STR_EFF_EBP05_057_ZONE_PROMPT"):
		return -1
	var best: int = -1
	var best_hits: int = -1
	for zone_idx in valid_zones:
		var hits := bot_zone_mode_hits(opponent, zone_idx)
		if hits > best_hits:
			best = zone_idx
			best_hits = hits
	return best


static func bot_zone_mode_hits(opponent: PlayerState, zone_idx: int) -> int:
	## The opponent battle cards of rank MAX_RANK or lower that the zone mode
	## centred on `zone_idx` destroys (the zone and its adjacent zones), by
	## printed rank: the bot hooks have no queries for field rank.
	var hits: int = 0
	for zi: int in [zone_idx] + Array(get_adjacent_zones(zone_idx)):
		var top := opponent.get_zone_top_card(zi)
		if CardUtils.is_battle(top) and int(top.get("rank", 0)) <= MAX_RANK:
			hits += 1
	return hits


func on_enter(ctx: EffectContext) -> void:
	var handler := ctx.effect_handler
	var options: Array[String] = [tr("STR_EFF_EBP05_057_ZONE"), tr("STR_EFF_EBP05_057_DESTOROYAH")]
	var mode: int = await handler.select_choice(ctx.owner.player_id, options, tr("STR_EFF_EBP05_057_CHOICE"))
	if mode == 1:
		await handler.destroy_zone_target(
			ctx.owner.player_id, ctx.opponent,
			func(card: Dictionary) -> bool: return CardUtils.has_trait(card, CardEnums.CardTrait.DESTOROYAH),
			tr("STR_EFF_EBP05_057_DESTOROYAH_PROMPT"))
		return
	var all_zones: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7]
	await handler.destroy_zone_and_adjacent(
		ctx.owner.player_id, ctx.opponent, all_zones, tr("STR_EFF_EBP05_057_ZONE_PROMPT"),
		CardEnums.Whose.OPPONENTS, MAX_RANK)
