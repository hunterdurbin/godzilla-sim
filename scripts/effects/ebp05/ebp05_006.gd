extends CardEffect

## EBP05-006: Godzilla(2023) - Monster Rank 3 (Red)
## <Burst 2> (You can play this card from rank II. If you do, send this card
## to your discard pile at the beginning of that turn's end phase.)
## At the beginning of your counter phase, if this card has 2 or more
## <Rage>, increase its <Rage> by 1.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: <Burst> (12.5) is engine-enforced through get_burst_rank.
## Interactions: None
## Implementation notes: No official EBP05 rulings yet.


const TRIGGER_FILTERS = {
	"on_phase_start": {"phase": CardEnums.GamePhase.COUNTER, "own_turn": true},
}


func get_bot_tags() -> Array[String]:
	return ["boosts_threat"]


func get_burst_rank() -> int:
	return 2


func bot_can_fulfill_on_phase_start(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.rage >= 2


func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	if ctx.owner.rage < 2:
		return
	ctx.effect_handler.gain_rage(ctx.owner.player_id, 1, ctx.card_data.get("id", ""))
