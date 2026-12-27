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


func bot_can_fulfill_on_when_invading(owner: PlayerState, opponent: PlayerState, effect_handler: EffectHandler = null) -> bool:
	## Read before the invasion moves our monster, so a floor that depends on
	## the zones (EBP05-005's <Dominate>) is read on the current ones. A
	## <Destroy> replacement on the crushed card (Q707) is not read.
	return _invasion_crushes_own_battle_card(owner) \
			and opponent_rage_reducible_now(owner, opponent, effect_handler)


static func _invasion_crushes_own_battle_card(owner: PlayerState) -> bool:
	## One of our battle cards is in the next zone, or in the one after it
	## with an Invade 2 card in hand to step that far.
	var next_idx: int = owner.monster_zone
	if next_idx < 8 and owner.zone_has_battle_card(next_idx):
		return true
	return next_idx + 1 < 8 and owner.zone_has_battle_card(next_idx + 1) \
			and owner.hand.any(func(card: Dictionary) -> bool: return card.get("invasion_icon", 0) >= 2)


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
