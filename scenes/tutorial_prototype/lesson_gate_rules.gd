extends RulesEngine

## PROTOTYPE (hunterdurbin/godzilla-sim-issue-tracker#156) — throwaway, never
## merged. A RulesEngine that narrows every "what may the lesson player do"
## query to the one action the current step allows. Swapped into the
## TurnManager / ActionHandler / GameSession at lesson start, so the board's
## own UI (button enable, hand highlight, zone highlight, drag targets,
## controller validity, validate_action) all follow it with no board edits.
##
## gate = {}                               → nothing allowed (explain steps)
## gate = {"action": PASS}                 → only End Main
## gate = {"action": PLAY_BATTLE, "card": "ESD02-009", "zone": 1}
##                                          → that card, that zone only
## gate = {"open": true}                   → unfiltered (debug)

var gate: Dictionary = {}
## Seat the lesson player sits in; the scripted opponent is never filtered.
var lesson_pid: int = 0


func _filtered(pid: int) -> bool:
	return pid == lesson_pid and not gate.get("open", false)


func _allows(action: CardEnums.ActionType) -> bool:
	return gate.has("action") and int(gate["action"]) == action


func get_valid_actions(state: GameState) -> Array:
	var base: Array = super(state)
	if not _filtered(state.current_player_id):
		return base
	var out: Array = []
	for a in base:
		if _allows(a):
			out.append(a)
	return out


func get_playable_battle_cards(player: PlayerState, opponent: PlayerState) -> Array[int]:
	var base: Array[int] = super(player, opponent)
	if not _filtered(player.player_id):
		return base
	var out: Array[int] = []
	if not _allows(CardEnums.ActionType.PLAY_BATTLE):
		return out
	for i in base:
		if CardUtils.base_id(player.hand[i]) == str(gate.get("card", "")):
			out.append(i)
	return out


func get_valid_zones_for_card(card: Dictionary, player: PlayerState, opponent: PlayerState) -> Array[int]:
	var base: Array[int] = super(card, player, opponent)
	if not _filtered(player.player_id):
		return base
	var out: Array[int] = []
	if _allows(CardEnums.ActionType.PLAY_BATTLE) and base.has(int(gate.get("zone", -1))):
		out.append(int(gate["zone"]))
	return out


func get_playable_strategy_cards(player: PlayerState) -> Array[int]:
	var base: Array[int] = super(player)
	if not _filtered(player.player_id) or _allows(CardEnums.ActionType.PLAY_STRATEGY):
		return base
	return [] as Array[int]


func get_monster_cards_for_rage(player: PlayerState) -> Array[int]:
	var base: Array[int] = super(player)
	if not _filtered(player.player_id) or _allows(CardEnums.ActionType.GAIN_RAGE):
		return base
	return [] as Array[int]


func get_playable_monsters(player: PlayerState) -> Array[int]:
	var base: Array[int] = super(player)
	if not _filtered(player.player_id) or _allows(CardEnums.ActionType.PLAY_MONSTER):
		return base
	return [] as Array[int]


func get_discardable_cards_for_invade(player: PlayerState, opponent: PlayerState) -> Array[int]:
	var base: Array[int] = super(player, opponent)
	if not _filtered(player.player_id) or _allows(CardEnums.ActionType.INVADE):
		return base
	return [] as Array[int]
