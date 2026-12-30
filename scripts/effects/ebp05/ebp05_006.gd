extends CardEffect

## EBP05-006: Godzilla(2023) - Monster Rank 3 (Red)
## <Burst 2> (You can play this card from rank II. If you do, send this card
## to your discard pile at the beginning of that turn's end phase.)
## At the beginning of your counter phase, if this card has 2 or more <Rage>,
## increase this card's <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: <Burst> (12.5) is engine-enforced through get_burst_rank.
##   Official Q&A: Q768: <Burst II> plays the card from rank II ignoring its
##   rank; it goes to the discard pile at the start of the End Phase and the
##   original monster returns. Q769: the returned monster's <Enter> does not
##   activate again. Q770: a <Burst> card may be played normally instead, and
##   then it is not returned in the End Phase. Q771: a <Burst> monster of the
##   same rank as the current monster cannot be played with Burst instead of
##   normally. Q772: <Enter> triggers when the card is placed in a zone. Q773:
##   Burst, like a normal play, is once per turn: after a Burst play you
##   cannot play a monster normally or by Burst this turn. Q774: playing a
##   monster by Burst also gains 1 Rage.
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["boosts_threat"]


func get_burst_rank() -> int:
	return 2


func bot_can_fulfill_on_phase_start(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.rage >= 2


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	if ctx.owner.rage < 2:
		return
	ctx.effect_handler.gain_rage(ctx.owner.player_id, 1, ctx.card_data.get("id", ""))
