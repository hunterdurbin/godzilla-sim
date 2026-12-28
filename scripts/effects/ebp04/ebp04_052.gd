extends CardEffect
## EBP04-052: Mothra(imago)(1992) - Battle Rank 7 (Blue)
## When this card is discarded from your hand by your opponent’s effect, if your
## opponent’s monster card is in zones 4–8, you may play this card.
## Whenever your opponent’s effect causes you to discard cards from your hand, if this
## card is in zone 8, increase your monster card’s <Rage> by 2.
##
## Tested: Yes
## Known issues: None
## Edge cases: EC-5 (comprehensive_rules/edge-cases.md, a question for a judge):
##   an effect that discards several cards gives <Rage> +2 for each of them.
##   Q455, about EBP03-015 / -016 / -017: "Q: If you discard multiple cards,
##   does it trigger that many times? A: Yes, they do."
## Rules: 「相手の効果であなたが手札を捨てるたび」 (Whenever you discard from your
##   hand by your opponent's effect): whose effect it is decides, on either
##   player's turn; the Gain Rage action and the invasion cost are no effect.
## Interactions: None
## Implementation notes: "by your opponent's effect" is the declared
##   caused_by_opponent key on both abilities.


func get_bot_tags() -> Array[String]:
	return ["plays_from_discard", "boosts_threat"]


const ON_DISCARD_FROM_HAND_ABILITIES := [{"caused_by_opponent": true}]
func on_discard_from_hand(ctx: EffectContext) -> void:
	# Opponent's monster must be in zones 4-8
	if ctx.opponent.monster_zone < 4:
		return
	await ctx.effect_handler.play_from_discard_or_skip(
		ctx.owner.player_id, ctx.card_data,
		PromptText.of("STR_EFF_PLACE_DISCARD_FMT", [PromptText.card(ctx.card_data)]))


const ON_HAND_CARD_DISCARDED_ABILITIES := [{"caused_by_opponent": true}]
func on_hand_card_discarded(ctx: EffectContext, _discarded_card: Dictionary) -> void:
	var my_zone: int = find_zone_of_card(ctx)
	if my_zone != 7: # Must be zone 8 (index 7)
		return

	ctx.effect_handler.gain_rage(ctx.owner.player_id, 2, ctx.card_data.get("id", ""))
