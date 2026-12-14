extends CardEffect

## EBP01-007: Godzilla(1975) - Monster Rank 4 (Burst III)
## <Burst3> (You can play this card from rank III. If you do, send this card to your
## discard pile at the beginning of your next end phase.)
## <When Invading> When this card <Destroy> your battle cards, reduce your opponent's
## <Rage> by 2.
##
## Tested: Yes
## Known issues: unconfirmed against a ruling — a 2-step invasion with 1 crush
##   (in either zone) reduces Rage by 2 (each step's <When invading> reads its
##   own step's crush); whether that is intended is unchecked.
## Edge cases: 
##   1step, 1 crush => reduce rage x2 (works)
##   2step, 1 crush (first or second zone) => reduce rage x2 (see Known issues)
##   2step, 2 crush => reduce rage x4 (ability triggers twice) (works)
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return ["weakens_opponent"]


func get_burst_rank() -> int:
	return 3


func when_invading_copy_variant(ctx: EffectContext, _from_zone: int, _to_zone: int) -> String:
	# Only a step whose crush destroyed your battle card does anything.
	return tr("STR_EFF_EBP01_007_COPY_VARIANT") if ctx.metadata.get("crush_destroyed_battle_card", false) else ""


func on_when_invading(ctx: EffectContext, _from_zone: int, _to_zone: int) -> void:
	# "When this card <Destroy> your battle cards": this invasion step's
	# crush (11.3.3) destroyed your battle card — the engine's outcome
	# (MonsterMover), false when a replacement effect saved it.
	if ctx.metadata.get("crush_destroyed_battle_card", false):
		ctx.effect_handler.reduce_rage(ctx.opponent.player_id, 2)
