extends CardEffect

## EBP05-005: Godzilla(2026) - Monster Rank 4 (Red)
## <Overlord> (This card can only be included in your monster deck. No monster
## card can be played on top of this card.)
## At the beginning of your counter phase, if you have 0 cards in your hand,
## <Destroy> all battle cards of each player that don't have <《Godzilla》>,
## and increase this card's <Rage> by 3.
## <Opponent's Turn> <Dominate> This card's <Rage> cannot be reduced below 3.
## (Active if your monster card is in the same zone as or ahead of your
## opponent's monster card.)
##
## Tested: Yes
## Known issues: None
## Edge cases: The Rage increase does not depend on anything being
##   destroyed. Rage already at 3 or less is not reduced at all; above 3 a
##   reduction stops at 3.
## Rules: <Overlord> (12.11) is engine-enforced (EnterZone.can_play_monster_on_top,
##   hunterdurbin/godzilla-sim-issue-tracker#54), not by this script. The
##   Rage floor is engine-enforced (RageMover.decrease, get_rage_floor).
##   Official Q&A: Q709: <Overlord> means "this card can only be put in your
##   monster deck" and "once this card is played, you cannot play monster
##   cards from then on". Q710: no monster card can be played by an effect
##   either. Q711: a monster card can still be discarded to gain Rage. Q712
##   "Q: While “【Rage】 cannot be reduced below 3” is in effect, if an effect
##   would “set 【Rage】 to 0,” “reduce it by 2 from 4,” or “reduce it by half,”
##   does it become 0, or 2 or less? A: No. In every case, it is only reduced
##   to 3." Q764: your own battle cards are destroyed too.
## Interactions: None
## Implementation notes: Both players' cards
##   are destroyed by one effect: the turn player's first, then the
##   opponent's.


func get_bot_tags() -> Array[String]:
	return ["destroys_zone", "boosts_threat", "wants_empty_hand"]


func bot_can_fulfill_on_phase_start(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	return owner.hand.is_empty()


func get_rage_floor(ctx: EffectContext) -> int:
	return 3 if ctx.is_opponent_turn() and ctx.is_dominate() else 0


const ON_PHASE_START_ABILITIES := [{"phase": CardEnums.GamePhase.COUNTER, "own_turn": true}]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	if not ctx.owner.hand.is_empty():
		return
	for player: PlayerState in [ctx.owner, ctx.opponent]:
		var targets := player.get_battle_card_zone_indices_matching(
				func(card: Dictionary) -> bool: return not CardUtils.has_trait(card, CardEnums.CardTrait.GODZILLA))
		await ctx.effect_handler.destroy_zones(player, targets)
	ctx.effect_handler.gain_rage(ctx.owner.player_id, 3, ctx.card_data.get("id", ""))
