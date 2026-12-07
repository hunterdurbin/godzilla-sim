extends CardEffect

## EBP02-035: Biollante Plant Beast Form - Battle Rank 7 (Blue)
## <Enter> If you have 2 or more cards with <《Biollante》> in your discard pile, return all
## cards in your opponent's discard pile to their deck then shuffle.
## <Enter> Play 2 “Tentacles” tokens in zones adjacent to this card. (Tokens are
## prepared separately from your main deck.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["heals_deck"]


# Two printed <Enter> abilities, in printed order; each is its own standby
# entry, so the player orders them (10.6.3.1).
const ABILITY_RECYCLE_DISCARD := 0
const ABILITY_PLAY_TENTACLES := 1
const ON_ENTER_ABILITIES := [{}, {}]
func on_enter(ctx: EffectContext) -> void:
	match ctx.ability:
		ABILITY_RECYCLE_DISCARD:
			_recycle_opponent_discard(ctx)
		ABILITY_PLAY_TENTACLES:
			await _play_tentacles(ctx)


func _recycle_opponent_discard(ctx: EffectContext) -> void:
	var bio_count: int = 0
	for card in ctx.owner.discard_pile:
		if CardUtils.has_trait(card, CardEnums.CardTrait.BIOLLANTE):
			bio_count += 1

	if bio_count >= 2:
		# Return all opponent discard to deck and shuffle
		ctx.effect_handler.shuffle_discard_into_deck(ctx.opponent.player_id)


func _play_tentacles(ctx: EffectContext) -> void:
	# Play 2 Tentacles tokens in zones adjacent to this card (player chooses,
	# each in a different zone per rule 5.11.1.3).
	var zone_idx := find_zone_of_card(ctx)
	if zone_idx < 0:
		return
	var valid_adjacent: Array[int] = ctx.effect_handler.legal_play_zones(ctx.owner.player_id, {}, zone_idx)
	if valid_adjacent.is_empty():
		return
	await ctx.effect_handler.create_tokens_in_zones(
		ctx.owner, "EBP02-T02", 2, valid_adjacent, "STR_EFF_EBP02_035_TOKEN_FMT")
