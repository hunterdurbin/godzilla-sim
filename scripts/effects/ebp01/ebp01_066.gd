extends CardEffect

## EBP01-066: Godzilla vs. Biollante - Strategy Rank 7 (Blue)
## When this card is discarded from your hand by your opponent's effect, increase your
## monster card’s <Rage> by 2.
## <Opponent’s Turn> Your monster card cannot be countered by 40,000 or lower counter
## power. Instead, it only moves as though it were countered. (Do not play the next
## monster card from your monster deck.)
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: Strategy counter immunity via get_counter_immunity_threshold.
##   "by your opponent's effect" (相手の効果でこれを手札から捨てた時) is the
##   declared caused_by_opponent key.


func get_bot_tags() -> Array[String]:
	return ["boosts_threat", "weakens_opponent"]


const ON_DISCARD_FROM_HAND_ABILITIES := [{"caused_by_opponent": true}]
func on_discard_from_hand(ctx: EffectContext) -> void:
	ctx.effect_handler.gain_rage(ctx.owner.player_id, 2, ctx.card_data.get("id", ""))


func get_effect_categories() -> Array[CardEnums.EffectCategory]:
	return [CardEnums.EffectCategory.CONTINUOUS]


func get_counter_immunity_threshold(ctx: EffectContext) -> int:
	# Only active during opponent's turn
	if ctx.is_own_turn():
		return 0
	return 40000
