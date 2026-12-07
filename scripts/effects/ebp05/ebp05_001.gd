extends CardEffect

## EBP05-001: Godzilla(2026) - Monster Rank 1 (Red)
## <Dominate> At the beginning of your end phase, if this card invaded this
## turn, you may decrease its <Rage> by 1. If you do, advance your opponent's
## monster card by 1 zone. (Active if your monster card is in the same zone as
## or ahead of your opponent's monster card.)
##
## Tested: Yes
## Known issues: None
## Edge cases: With 0 Rage there is nothing to decrease, so no prompt. A
##   decrease the engine refuses (0 reduced) is not "if you do". An opponent
##   at zone 8 cannot be advanced further (the Rage is still paid).
## Rules: None
## Interactions: EBP05-012 (cannot be advanced by its opponent's effects).
## Implementation notes: No official EBP05 rulings yet. "If this card invaded
##   this turn" is an armed delayed trigger gated at collection
##   (ability_applies), as EBP01-012. <Dominate> is "dominate" in
##   ON_PHASE_START_ABILITIES: checked when the end phase begins, not at
##   resolution (12.10.1, 10.6.7; ADR 0004).


func get_bot_tags() -> Array[String]:
	return ["advances_opponent"]


func bot_can_fulfill_on_phase_start(owner: PlayerState, opponent: PlayerState, _effect_handler = null) -> bool:
	# The bot pays the Rage only for an advance it wants (get_bot_choice).
	return owner.has_rage() and _bot_wants_advance(opponent)


func bot_wants_invasion(owner: PlayerState, opponent: PlayerState) -> bool:
	# The end-phase trigger arms only on an invaded turn; <Dominate> is read
	# then, after a 1-zone invasion at least.
	return owner.has_rage() and _bot_wants_advance(opponent) \
			and owner.monster_zone + 1 >= opponent.monster_zone


func get_bot_choice(_owner: PlayerState, opponent: PlayerState, _card: Dictionary, options: Array[String], prompt: String) -> int:
	# Yes / No: pay the Rage only for an advance worth arming the trigger for.
	if options.size() != 2 or prompt != tr("STR_EFF_EBP05_001_CONFIRM"):
		return -1
	return 0 if _bot_wants_advance(opponent) else 1


static func _bot_wants_advance(opponent: PlayerState) -> bool:
	# Not worth it once the advance would carry the opponent into zone 6+.
	return opponent.monster_zone < 5


func ability_applies(ctx: EffectContext, event: TriggerEvent, _ability: int) -> bool:
	# Armed delayed trigger: has_invaded_this_turn is set only by the
	# main-phase invade action, never during the end-phase standby batch.
	return event.method != "on_phase_start" or ctx.owner.has_invaded_this_turn


const ON_PHASE_START_ABILITIES := [
	{"phase": CardEnums.GamePhase.END, "own_turn": true, "dominate": true},
]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	if not ctx.owner.has_invaded_this_turn or not ctx.has_rage():
		return
	var choice: int = await ctx.effect_handler.select_choice(
		ctx.owner.player_id, [tr("STR_EFF_BTN_YES"), tr("STR_EFF_BTN_NO")],
		tr("STR_EFF_EBP05_001_CONFIRM"))
	if choice != 0:
		return
	if ctx.effect_handler.reduce_rage(ctx.owner.player_id, 1, ctx.owner.player_id) < 1:
		return
	if ctx.opponent.monster_zone < 8:
		ctx.effect_handler.advance_monster_to_zone(ctx.opponent.player_id, ctx.opponent.monster_zone + 1)
