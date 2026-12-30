extends CardEffect

## ESD04-001: Destoroyah Larva Form - Monster Rank 1 (Blue)
## <Dominate> At the beginning of your end phase, you may reveal 1 battle
## card from your hand and place it on the bottom of your deck. If you do,
## draw 1 card. (Active if this card is in the same zone as or a zone ahead
## of your opponent's monster card.)
##
## Tested: Yes
## Known issues: None
## Edge cases: Dominate is checked when the end phase begins (no prompt
##   otherwise), not at resolution (12.10.1, 10.6.7).
## Rules: Q659 "Q: When an effect that reads "... If you do, ..." activates,
##   can I choose to place more cards from my hand on the bottom of my deck
##   than the specified number? A: No, you cannot." Q660 "Q: For abilities
##   that say “by placing a card from your hand on the bottom of your deck” or
##   “by reducing 【Rage】,” are those actions mandatory? A: No, it is not
##   mandatory. For effects that say “by doing X, do Y,” you may choose not to
##   do X. If you do not, Y does not occur."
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
		"STR_EFF_ESD04_001_PROMPT",
		true)
	if card.is_empty():
		return
	ctx.effect_handler.reveal([card])
	ctx.effect_handler.put_card_on_bottom_of_deck(ctx.owner.player_id, card)
	ctx.effect_handler.draw_cards(ctx.owner.player_id, 1)
