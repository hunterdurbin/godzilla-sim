class_name MatchView
extends RefCounted

## The match as this screen shows it (GLOSSARY: MatchView;
## hunterdurbin/godzilla-sim-issue-tracker#277), on `GameSession.match`
## next to the TableView: each seat's player state and display values (the
## counter labels, the hand badges and the badge marks), whose turn it is,
## the turn number and the phase, and what the turn seat can play now. The
## board asks it without asking who runs the engine.
##
## Two adapters: `HostMatchView` reads the session's engine (host / solo, the
## dedicated server), `ClientMatchView` the last state broadcast a client
## applied (MultiplayerSync writes into it; it resets itself on the
## session's match_reset). `GameSession.match` is the host adapter while the
## session runs a TurnManager and the client one otherwise.
##
## The base answers as a session with no match would: no seats, seat 0's
## turn, turn 0, the START phase, nothing playable.


## One seat's display values, as PlayerBoard.sync_to_state takes them.
class SeatDisplay extends RefCounted:
	## The seat's player state (a client's: rebuilt from each broadcast, the
	## hidden areas of another seat empty).
	var player: PlayerState
	## The counter labels: the CP total's and the threat level's modifier.
	var cp_mod: int = 0
	var threat_mod: int = 0
	## Per battle zone (8): the CP modifier on its card.
	var zone_cp_mods: Array = []
	## Per strategy slot: the CP modifier on its card.
	var strategy_cp_mods: Array = []
	## Per zone: the play-rank modifier for a card played there.
	var zone_rank_mods: Array = []
	var monster_cp_mod: int = 0
	## Parallel to the hand: each card's play-cost modifier and its counter
	## power preview (EffectQueries.get_hand_cp_preview, or a variable base).
	var hand_rank_mods: Array = []
	var hand_power_mods: Array = []
	## PlayerBoard.sync_to_state's badge marks: `zone_cp` (variable printed
	## bases), `threat`, `zone_no_engage`, `zone_total_cp`; {} with no
	## effect handler on a host.
	var badge_marks: Dictionary = {}

	## Every display value but the player, for comparing two records
	## (the adapter contract test).
	func values() -> Dictionary:
		return {
			"cp_mod": cp_mod, "threat_mod": threat_mod,
			"zone_cp_mods": zone_cp_mods, "strategy_cp_mods": strategy_cp_mods,
			"zone_rank_mods": zone_rank_mods, "monster_cp_mod": monster_cp_mod,
			"hand_rank_mods": hand_rank_mods, "hand_power_mods": hand_power_mods,
			"badge_marks": badge_marks,
		}


## True once there is a match to show: a host's TurnManager, a client's
## seats (blank until the first broadcast fills them).
func has_state() -> bool:
	return false


## The seats shown: the engine's on a host, the snapshot's on a client.
func seat_count() -> int:
	return 0


## `seat`'s player state; null for a seat this view has not got.
func player(_seat: int) -> PlayerState:
	return null


## Every seat's player state, by seat.
func players() -> Array[PlayerState]:
	var out: Array[PlayerState] = []
	for seat in range(seat_count()):
		out.append(player(seat))
	return out


## The seat whose turn it is.
func current_seat() -> int:
	return 0


func turn_number() -> int:
	return 0


func phase() -> CardEnums.GamePhase:
	return CardEnums.GamePhase.START


## Every seat's display values, by seat ([] with no match). A host shows no
## counter labels for seats past 1 (ModifierBreakdown.counter_labels is
## Head-to-head only, until hunterdurbin/godzilla-sim-issue-tracker#233).
func seat_displays() -> Array[SeatDisplay]:
	var out: Array[SeatDisplay] = []
	return out


## `seat`'s threat label modifier (the threat HUD, bug reports); 0 when
## there is none.
func threat_mod(_seat: int) -> int:
	return 0


## The modifier-source entries of a zoomed card (ModifierBreakdown entry
## shape) at `location` / `index` of `seat`'s board; [] for none. Shared
## with this view's cache on a client: duplicate before changing one.
func zoom_entries(_seat: int, _location: String, _index: int) -> Array:
	return []


## What the turn seat can play now, in the action context's shape
## (`valid_actions`, `battle_cards`, `battle_zones` — card instance id ->
## zones —, `strategy_cards`, `monster_cards`, `rage_cards`,
## `invade_cards`; hand indices). A client has it only for its own turn: the
## last action context it received.
func playable() -> Dictionary:
	return {}


## The zones (0-based) of `seat`'s board battle card `card_id` may be played
## into. A host with no such card in the hand answers the battle-card zones
## for any battle card; a client answers [].
func battle_zones(_seat: int, _card_id: String) -> Array[int]:
	var out: Array[int] = []
	return out
