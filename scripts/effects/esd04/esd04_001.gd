extends CardEffect

## ESD04-001: Destoroyah Larva Form - Monster Rank 1 (Blue)
## <Dominate> At the beginning of your end phase, you may reveal 1 battle card
## from your hand and place it on the bottom of your deck. If you do, draw 1
## card.
##
## Tested: Yes
## Known issues: None
## Edge cases: Dominate is checked when the end phase begins (no prompt
##   otherwise), not at resolution (12.10.1, 10.6.7).
## Rules: None
## Interactions: None
## Implementation notes: <Dominate> = "dominate" in ON_PHASE_START_ABILITIES
##   (ADR 0004).
##   reveal() makes the put_card_on_bottom_of_deck log line name the card
##   for both players (unrevealed, it would only count it).


func get_bot_tags() -> Array[String]:
	return ["draws_cards"]


func bot_can_fulfill_on_phase_start(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	# <Dominate> is the declared gate (BotScoring asks TriggerGate).
	return owner.hand.any(CardUtils.is_battle)


const ON_PHASE_START_ABILITIES := [
	{"phase": CardEnums.GamePhase.END, "own_turn": true, "dominate": true},
]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	var card := await ctx.effect_handler.take_hand_card(
		ctx.owner.player_id,
		CardUtils.is_battle,
		tr("STR_EFF_ESD04_001_PROMPT"),
		true)
	if card.is_empty():
		return
	ctx.effect_handler.reveal([card])
	ctx.effect_handler.put_card_on_bottom_of_deck(ctx.owner.player_id, card)
	ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)
