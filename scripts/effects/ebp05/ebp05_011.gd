extends CardEffect

## EBP05-011: Destoroyah Aggregate Form - Monster Rank 2 (Blue)
## <Enter> Choose up to 1 「Godzilla vs. Destoroyah」 strategy card from your
## discard pile. If you have 1 or fewer strategy cards in play, play the
## chosen card and activate it. (Its rank can be ignored.)
##
## Tested: Yes
## Known issues: None
## Edge cases: With 2 or more strategy cards in play the chosen card would
##   stay in the discard pile, so no prompt is shown.
## Rules: An effect play ignores rank (8.3.1 restricts only the Activate
##   action); playing it activates it (5.9.1).
## Interactions: Same play as EBP01-060.
## Implementation notes: No card-specific rulings (only the generic <Enter>
##   rulings Q755/Q756/Q758 apply).


const GVD_NAME := "Godzilla vs. Destoroyah"


func get_bot_tags() -> Array[String]:
	return ["plays_from_discard"]


func bot_can_fulfill_on_enter(owner: PlayerState, _opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## Also false while the opponent locks strategy plays (EBP02-070; Q354).
	return owner.count_strategies_in_play() <= 1 and owner.has_empty_strategy_zone() \
			and owner.discard_pile.any(_is_gvd) \
			and (effect_handler == null or not effect_handler.are_opponent_strategy_plays_blocked(owner.player_id))


func on_enter(ctx: EffectContext) -> void:
	if not bot_can_fulfill_on_enter(ctx.owner, ctx.opponent):
		return
	var selected := await ctx.effect_handler.choose_discard_card(
		ctx.owner.player_id, _is_gvd, tr("STR_EFF_EBP05_011_PROMPT"))
	if selected.is_empty():
		return
	ctx.effect_handler.play_strategy_from_effect(ctx.owner.player_id, selected)


static func _is_gvd(card: Dictionary) -> bool:
	return CardUtils.is_strategy(card) and card.get("name", "") == GVD_NAME
