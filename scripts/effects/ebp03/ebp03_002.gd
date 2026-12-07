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
# Implementation notes: Both abilities are on_phase_start, declared as two
#   entries of ON_PHASE_START_ABILITIES, each with its own turn and
#   <Awakening> threshold, checked when the counter phase begins (12.4.2,
#   10.6.7; ADR 0004, ADR 0006). The bot hint answers for
#   either ability (hunterdurbin/godzilla-sim-issue-tracker#96); BotScoring
#   scores strategy and battle cards only, so no bot reads it today.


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


const ABILITY_AWAKENING_8 := 1
const ON_PHASE_START_ABILITIES := [
	{"phase": CardEnums.GamePhase.COUNTER, "own_turn": false, "awakening": 4},
	{"phase": CardEnums.GamePhase.COUNTER, "own_turn": true, "awakening": 8},
]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	# Ability 1 is the <Awakening8> one (your turn, +2 Rage); ability 0 is
	# the <Opponent's Turn> <Awakening4> one (+1). TriggerGate gates each at
	# trigger time; only one can match a given counter phase.
	await _try_discard_for_rage(ctx, 2 if ctx.ability == ABILITY_AWAKENING_8 else 1)


func _try_discard_for_rage(ctx: EffectContext, rage_gain: int) -> void:
	var selected := await ctx.effect_handler.select_hand_card(
		ctx.owner.player_id,
		func(card): return CardUtils.is_battle(card) and CardUtils.rank_at_least(card, 5),
		tr("STR_EFF_EBP03_002_PROMPT_FMT") % rage_gain,
		true
	)
	if not selected.is_empty():
		ctx.effect_handler.gain_rage(ctx.owner.player_id, rage_gain, ctx.card_data.get("id", ""))
