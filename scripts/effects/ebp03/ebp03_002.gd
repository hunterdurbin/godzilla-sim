extends CardEffect
# Godzilla(2001) R2
# <Opponent’s Turn> <Awakening4> At the beginning of the counter phase, you may discard
# 1 rank 5 or higher battle card from your hand. If you do, increase this card’s <Rage>
# by 1.
# <Awakening8> At the beginning of your counter phase, you may discard 1 rank 5 or
# higher battle card from your hand. If you do, increase this card’s <Rage> by 2.
#
# Tested: Yes
# Known issues: None
# Edge cases: None
# Rules: None
# Interactions: None
# Implementation notes: Both abilities are on_phase_start; TRIGGER_FILTERS
#   "awakening" takes a per-turn threshold for them, checked when the counter
#   phase begins (12.4.2, 10.6.7; ADR 0004). The bot hint answers for
#   either ability (hunterdurbin/godzilla-sim-issue-tracker#96); BotScoring
#   scores strategy and battle cards only, so no bot reads it today.


const TRIGGER_FILTERS = {
	"on_phase_start": {"phase": CardEnums.GamePhase.COUNTER, "awakening": {"own_turn": 8, "opponent_turn": 4}},
}


func get_bot_tags() -> Array[String]:
	return ["boosts_threat"]


func bot_can_fulfill_on_phase_start(owner: PlayerState, _opponent: PlayerState, _effect_handler = null) -> bool:
	# Either ability will do, whoever's turn it is: the opponent's counter
	# phase, where <Awakening4> is enough, comes next unless this monster is
	# countered (and ranked up) first (<Awakening8> implies it).
	if not owner.is_awakening(4):
		return false
	for card in owner.hand:
		if CardUtils.is_battle(card) and CardUtils.rank_at_least(card, 5):
			return true
	return false


func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	# Your turn: the <Awakening8> ability, +2 Rage. Opponent's turn: the
	# <Awakening4> one, +1. TRIGGER_FILTERS gates each at trigger time.
	await _try_discard_for_rage(ctx, 2 if ctx.is_own_turn() else 1)


func _try_discard_for_rage(ctx: EffectContext, rage_gain: int) -> void:
	var selected := await ctx.effect_handler.select_hand_card(
		ctx.owner.player_id,
		func(card): return CardUtils.is_battle(card) and CardUtils.rank_at_least(card, 5),
		tr("STR_EFF_EBP03_002_PROMPT_FMT") % rage_gain,
		true
	)
	if not selected.is_empty():
		ctx.effect_handler.gain_rage(ctx.owner.player_id, rage_gain, ctx.card_data.get("id", ""))
