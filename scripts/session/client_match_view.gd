class_name ClientMatchView
extends MatchView

## MatchView's client adapter (hunterdurbin/godzilla-sim-issue-tracker#277):
## the last state broadcast this client applied (MultiplayerSync writes it
## with apply_snapshot) and the last action context it received
## (receive_playable). It sizes itself from the snapshot: one seat per
## player the broadcast carries, and a display list shorter than that
## answers the host's no-label values for the seats past its end. It resets
## itself on the session's match_reset (GameSession connects reset). The wire
## format is StateCodec's, untouched (online All Together,
## hunterdurbin/godzilla-sim-issue-tracker#236).

## Set once the first broadcast of a match has drawn the monster gradients
## (MultiplayerSync); cleared by reset.
var gradients_applied: bool = false

var _players: Array[PlayerState] = []
var _current_seat: int = 0
var _turn_number: int = 0
var _phase: CardEnums.GamePhase = CardEnums.GamePhase.START
var _playable: Dictionary = {}
var _cp: Array = []
var _threat: Array = []
var _zone_cp: Array = []
var _strategy_cp: Array = []
var _zone_rank: Array = []
var _hand_rank: Array = []
var _hand_power: Array = []
var _monster_cp: Array = []
var _breakdowns: Dictionary = {} # ModifierBreakdown.build_all shape


## Stand in a blank PlayerState for each of `count` seats until the first
## broadcast (a client board before the host's state: its readers find a
## seat to show).
func seat_blanks(count: int) -> void:
	_players.clear()
	for seat in range(count):
		_players.append(PlayerState.new(seat))


## The next match of the session (match_reset): the snapshot is forgotten,
## each seat it had blank again, and the next broadcast draws the gradients.
func reset() -> void:
	seat_blanks(_players.size())
	_current_seat = 0
	_turn_number = 0
	_phase = CardEnums.GamePhase.START
	_playable = {}
	_cp = []
	_threat = []
	_zone_cp = []
	_strategy_cp = []
	_zone_rank = []
	_hand_rank = []
	_hand_power = []
	_monster_cp = []
	_breakdowns = {}
	gradients_applied = false


## Take in a decoded state broadcast (MultiplayerSync, a full state after
## any delta applied): its JSON-safe numbers back to ints, and one
## PlayerState per entry of `players` (StateCodec.dict_to_player_state; the
## hands of seats other than `viewer` hidden). A key the state lacks keeps
## its last value.
func apply_snapshot(data: Dictionary, viewer: int) -> void:
	_current_seat = int(data.get("current_player_id", _current_seat))
	_turn_number = int(data.get("turn_number", 0))
	_phase = int(data.get("current_phase", 0)) as CardEnums.GamePhase
	if data.has("cp_modifiers"):
		_cp = _ints(data["cp_modifiers"])
	if data.has("threat_modifiers"):
		_threat = _ints(data["threat_modifiers"])
	if data.has("zone_cp_modifiers"):
		_zone_cp = _int_rows(data["zone_cp_modifiers"])
	if data.has("strategy_cp_modifiers"):
		_strategy_cp = _int_rows(data["strategy_cp_modifiers"])
	if data.has("zone_rank_modifiers"):
		_zone_rank = _int_rows(data["zone_rank_modifiers"])
	if data.has("hand_rank_modifiers"):
		_hand_rank = _int_rows(data["hand_rank_modifiers"])
	if data.has("hand_power_modifiers"):
		_hand_power = _int_rows(data["hand_power_modifiers"])
	if data.has("monster_cp_modifiers"):
		_monster_cp = _ints(data["monster_cp_modifiers"])
	if data.has("modifier_breakdowns"):
		_breakdowns = ModifierBreakdown.normalize(data["modifier_breakdowns"])
	if data.get("players") is Array:
		var players_data: Array = data["players"]
		_players.clear()
		for seat in range(players_data.size()):
			_players.append(StateCodec.dict_to_player_state(players_data[seat], seat == viewer))


## Take in the action context's playable data (MultiplayerSync: ints
## restored, `valid_actions` the context's actions).
func receive_playable(data: Dictionary) -> void:
	_playable = data


func has_state() -> bool:
	return not _players.is_empty()


func seat_count() -> int:
	return _players.size()


func player(seat: int) -> PlayerState:
	if seat < 0 or seat >= _players.size():
		return null
	return _players[seat]


func current_seat() -> int:
	return _current_seat


func turn_number() -> int:
	return _turn_number


func phase() -> CardEnums.GamePhase:
	return _phase


func seat_displays() -> Array[MatchView.SeatDisplay]:
	var out: Array[MatchView.SeatDisplay] = []
	for seat in range(_players.size()):
		var d := MatchView.SeatDisplay.new()
		d.player = _players[seat]
		d.cp_mod = _at(_cp, seat, 0)
		d.threat_mod = _at(_threat, seat, 0)
		d.zone_cp_mods = _at(_zone_cp, seat, [])
		d.strategy_cp_mods = _at(_strategy_cp, seat, [])
		d.zone_rank_mods = _at(_zone_rank, seat, [])
		d.monster_cp_mod = _at(_monster_cp, seat, 0)
		d.hand_rank_mods = _at(_hand_rank, seat, [])
		d.hand_power_mods = _at(_hand_power, seat, [])
		d.badge_marks = _badge_marks(seat)
		out.append(d)
	return out


## The host's badge marks (HostMatchView._badge_marks), derived from the
## breakdowns the broadcast already carries (no extra sync fields).
func _badge_marks(pid: int) -> Dictionary:
	var zone_cp: Array = _breakdowns.get("zone_cp", [])
	var threat: Array = _breakdowns.get("threat", [])
	var zone_total: Array = _breakdowns.get("zone_total_cp", [])
	var own_zone_cp: Array = zone_cp[pid] if pid < zone_cp.size() else []
	return {
		"zone_cp": ModifierBreakdown.variable_zone_bases(own_zone_cp),
		"threat": ModifierBreakdown.variable_base(threat[pid] if pid < threat.size() else [], "threat_var_base"),
		"zone_no_engage": ModifierBreakdown.non_engaging_zones(own_zone_cp),
		"zone_total_cp": ModifierBreakdown.zone_amounts(zone_total[pid] if pid < zone_total.size() else []),
	}


func threat_mod(seat: int) -> int:
	return int(_at(_threat, seat, 0))


func zoom_entries(seat: int, location: String, index: int) -> Array:
	return ModifierBreakdown.collect(_breakdowns, seat, location, index)


func playable() -> Dictionary:
	return _playable


func battle_zones(_seat: int, card_id: String) -> Array[int]:
	var out: Array[int] = []
	var zones_data: Variant = _playable.get("battle_zones", {})
	if zones_data is Dictionary:
		out.assign(zones_data.get(card_id, []))
	elif zones_data is Array:
		out.assign(zones_data)
	return out


static func _at(list: Array, seat: int, fallback: Variant) -> Variant:
	return list[seat] if seat >= 0 and seat < list.size() else fallback


static func _ints(raw: Variant) -> Array:
	var out: Array = []
	if raw is Array:
		for v: Variant in raw:
			out.append(int(v))
	return out


static func _int_rows(raw: Variant) -> Array:
	var out: Array = []
	if raw is Array:
		for row: Variant in raw:
			out.append(_ints(row))
	return out
