extends CardEffect
## EBP04-027: Gigan(2004) - Monster Rank 1 (Green)
## This card cannot advance nor invade.
## <Your Turn> At the beginning of your main phase, you may discard 1 card with <Step 2>
## from your hand. If you do, counter this card.
## <Opponent’s Turn> At the beginning of the main phase, your opponent may discard 1
## card with <Step 2> from their hand. If they do, counter this card.
##
## Tested: Yes
## Known issues: None
## Edge cases: None
## Rules: None
## Interactions: None
## Implementation notes: None


func get_bot_tags() -> Array[String]:
	return []


func can_monster_advance(_ctx: EffectContext) -> bool:
	return false


func can_monster_invade(_ctx: EffectContext) -> bool:
	return false


# Two printed abilities, in printed order: <Your Turn> (the owner pays) and
# <Opponent's Turn> (the opponent pays).
const ABILITY_YOUR_TURN := 0
const ON_PHASE_START_ABILITIES := [
	{"phase": CardEnums.GamePhase.MAIN, "own_turn": true},
	{"phase": CardEnums.GamePhase.MAIN, "own_turn": false},
]
func on_phase_start(ctx: EffectContext, _phase: CardEnums.GamePhase) -> void:
	# <Opponent's Turn>: "your opponent" is the turn player, the one player of
	# the opponent pool on an opponent's turn (EACH scope; docs/adr/0011).
	var acting_player: PlayerState = ctx.owner if ctx.ability == ABILITY_YOUR_TURN else ctx.opponents[0]
	var acting_player_id: int = acting_player.player_id

	var selected := await ctx.effect_handler.select_hand_card(
		acting_player_id,
		func(card: Dictionary) -> bool: return card.get("invasion_icon", 0) == 2,
		tr("STR_EFF_EBP04_027_PROMPT"),
		true)
	if selected.is_empty():
		return

	# "This card is countered" — Gigan (ctx.owner's monster) is the party whose
	# monster retreats and ranks up regardless of which player paid the cost.
	# The player who paid counters it: on its owner's turn a self-counter
	# that scores no counter points, on an opponent's turn the turn player
	# scores them (scripts/cards/all_together/ledger.md;
	# hunterdurbin/godzilla-sim-issue-tracker#211 row 17).
	if ctx.effect_handler.action_handler:
		await ctx.effect_handler.force_counter(ctx.owner.player_id, acting_player_id)
