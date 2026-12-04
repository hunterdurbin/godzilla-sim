extends CardEffect

## EBP05-038: Fire Rodan - Battle Rank 6 (Blue)
## When this card is discarded from your hand by your opponent's effect, if
## your opponent's monster card is in zones 4–8, you may play this card.
## If there is a battle card with <《Baby Godzilla》>, <《Little Godzilla》> or
## <《Godzilla Jr.》> in your discard pile, this card gains +5,000 counter power.
##
## Tested: Yes
## Known issues: None
## Edge cases: The discard trigger ignores rank (an effect play).
## Rules: None
## Interactions: Same discard trigger as EBP01-059 / EBP04-052.
## Implementation notes: No official EBP05 rulings yet.


const HAND_CP_PREVIEW := true


const TRIGGER_FILTERS = {
	"on_discard_from_hand": {"caused_by_opponent": true},
}


const OFFSPRING := [
	CardEnums.CardTrait.BABY_GODZILLA,
	CardEnums.CardTrait.LITTLE_GODZILLA,
	CardEnums.CardTrait.GODZILLA_JR,
]


func get_bot_tags() -> Array[String]:
	return ["plays_from_discard", "boosts_cp"]


func bot_can_fulfill_counter_power(owner: PlayerState, _opponent: PlayerState) -> bool:
	return owner.discard_pile.any(_is_offspring_battle)


func get_counter_power_modifier(ctx: EffectContext) -> int:
	return 5000 if ctx.owner.discard_pile.any(_is_offspring_battle) else 0


func on_discard_from_hand(ctx: EffectContext) -> void:
	if ctx.opponent.monster_zone < 4:
		return
	await ctx.effect_handler.play_from_discard_or_skip(
		ctx.owner.player_id, ctx.card_data,
		tr("STR_EFF_PLACE_DISCARD_FMT") % ctx.card_data.get("name", "card"))


static func _is_offspring_battle(card: Dictionary) -> bool:
	return CardUtils.is_battle(card) and CardUtils.has_any_trait(card, OFFSPRING)
