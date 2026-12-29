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


## One seat's display values, as PlayerBoard.sync_to_display takes them.
class SeatDisplay extends RefCounted:
	## The seat's player state (a client's: rebuilt from each broadcast, the
	## hidden areas of another seat empty).
	var player: PlayerState
	## The seat's Total breakdowns (TotalBreakdown Shares) in the board's
	## views (ModifierBreakdown.board_cp / board_threat): its counter power
	## total and its threat level. The labels sum them, the CP / threat
	## badges and the chips read them. [] = no engine numbers.
	var cp_shares: Array = []
	var threat_shares: Array = []
	## Per zone: the play-rank modifier for a card played there.
	var zone_rank_mods: Array[int] = []
	## Parallel to the hand: each card's play-cost modifier and its counter
	## power preview (EffectQueries.get_hand_cp_preview, or a variable base).
	var hand_rank_mods: Array[int] = []
	var hand_power_mods: Array[int] = []
	## The [counter power, threat level] totals a replay recorded
	## (ReplayData.totals_of), shown by the labels in place of the Shares'
	## sums: a replay keeps no Shares. [] on a live board.
	var recorded_totals: Array[int] = []

	## The counter power total the CP label shows.
	func cp_total() -> int:
		if recorded_totals.size() == 2:
			return recorded_totals[0]
		return MatchView.shown_total(cp_shares, player, false)

	## The threat level the threat label shows.
	func threat_total() -> int:
		if recorded_totals.size() == 2:
			return recorded_totals[1]
		return MatchView.shown_total(threat_shares, player, true)

	## Every display value but the player, for comparing two records
	## (the adapter contract test); recorded_totals is a replay's, never theirs.
	func values() -> Dictionary:
		return {
			"cp_shares": cp_shares, "threat_shares": threat_shares,
			"zone_rank_mods": zone_rank_mods,
			"hand_rank_mods": hand_rank_mods, "hand_power_mods": hand_power_mods,
		}


## `list[seat]`, or `fallback` past its end: a per-seat list shorter than
## the table (a snapshot's lists) answers the no-label value for the seats
## it lacks.
static func entry_or(list: Array, seat: int, fallback: Variant) -> Variant:
	return list[seat] if seat >= 0 and seat < list.size() else fallback


## The Shares a board shows for `player`: `shares`, or with no engine
## numbers ([]) its printed total as Shares (TotalBreakdown.printed_*_shares;
## an empty board's or a replay's).
static func shown_shares(shares: Array, seat_player: PlayerState, threat: bool) -> Array:
	if not shares.is_empty() or seat_player == null:
		return shares
	return TotalBreakdown.printed_threat_shares(seat_player) if threat \
			else TotalBreakdown.printed_cp_shares(seat_player)


## The total a board's label shows: the sum of shown_shares.
static func shown_total(shares: Array, seat_player: PlayerState, threat: bool) -> int:
	return TotalBreakdown.sum(shown_shares(shares, seat_player, threat))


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


## The turn seat's counter opponent while its counter phase has chosen one
## (GameState.counter_opponent_id, AT-5.4.1), else -1. A client's view has
## none until online All Together
## (hunterdurbin/godzilla-sim-issue-tracker#236).
func counter_opponent() -> int:
	return -1


## Whether `_seat` is isolated now (GameState.is_isolated, AT-5.4.2): its
## cards have no abilities until the turn seat's counter phase ends.
func is_isolated(_seat: int) -> bool:
	return false


## Every seat's display values, by seat ([] with no match).
func seat_displays() -> Array[SeatDisplay]:
	var out: Array[SeatDisplay] = []
	return out


## `seat`'s threat level Total breakdown in the board's view (Shares;
## ModifierBreakdown.board_threat); [] with no engine numbers.
func threat_shares(_seat: int) -> Array:
	return []


## `seat`'s threat level as its board shows it (the threat HUD, bug
## reports): the sum of threat_shares, or the printed threat level.
func threat_total(seat: int) -> int:
	return shown_total(threat_shares(seat), player(seat), true)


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
