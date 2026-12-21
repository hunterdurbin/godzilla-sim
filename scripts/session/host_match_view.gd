class_name HostMatchView
extends MatchView

## MatchView's host adapter (hunterdurbin/godzilla-sim-issue-tracker#277):
## reads the session's engine (its TurnManager, game state, effect handler
## and rules) on every call, so it follows each match the session starts.
## No match running: the base's answers. MultiplayerSync's state broadcast
## sends these same values to the clients (ClientMatchView reads them back).

var _session: GameSession


func _init(session: GameSession) -> void:
	_session = session


func _state() -> GameState:
	var tm := _session.turn_manager
	return tm.game_state if tm != null else null


func has_state() -> bool:
	return _session.turn_manager != null


func seat_count() -> int:
	var state := _state()
	return state.players.size() if state != null else 0


func player(seat: int) -> PlayerState:
	var state := _state()
	if state == null or seat < 0 or seat >= state.players.size():
		return null
	return state.players[seat]


func current_seat() -> int:
	var state := _state()
	return state.current_player_id if state != null else 0


func turn_number() -> int:
	var state := _state()
	return state.turn_number if state != null else 0


func phase() -> CardEnums.GamePhase:
	var state := _state()
	return state.current_phase if state != null else CardEnums.GamePhase.START


func seat_displays() -> Array[MatchView.SeatDisplay]:
	var out: Array[MatchView.SeatDisplay] = []
	var state := _state()
	if state == null:
		return out
	var eh := _session.turn_manager.effect_handler
	var labels := _session.compute_counter_label_mods()
	for seat in range(state.players.size()):
		var d := MatchView.SeatDisplay.new()
		var p: PlayerState = state.players[seat]
		d.player = p
		d.cp_mod = _seat_label(labels, "cp", seat, 0)
		d.threat_mod = _seat_label(labels, "threat", seat, 0)
		d.zone_cp_mods = _seat_label(labels, "zone_cp", seat, [])
		d.strategy_cp_mods = _seat_label(labels, "strategy_cp", seat, [])
		d.monster_cp_mod = _seat_label(labels, "monster_cp", seat, 0)
		if eh:
			d.zone_rank_mods = eh.queries.get_zone_rank_modifiers(seat)
			d.hand_rank_mods = _session.compute_hand_rank_mods(p)
			d.hand_power_mods = _session.compute_hand_power_mods(p)
			d.badge_marks = _badge_marks(eh.queries, seat)
		out.append(d)
	return out


## `seat`'s entry of a counter-label list (GameSession.compute_counter_label_mods),
## or `fallback` past its end. Silent on purpose until
## hunterdurbin/godzilla-sim-issue-tracker#233 (the All Together counter
## HUD): ModifierBreakdown.counter_labels is Head-to-head only, so seats past
## 1 show no counter labels.
static func _seat_label(labels: Dictionary, key: String, seat: int, fallback: Variant) -> Variant:
	var per_seat: Array = labels.get(key, [])
	return per_seat[seat] if seat < per_seat.size() else fallback


## Badge marks for PlayerBoard.sync_to_state: resolved variable printed bases
## ("counter power / threat level X") for the plain-value badges, the
## zones whose card does not engage (5.16.1, the greyed CP) and the battle
## cards' "add … to your total" bonuses (EBP05-022), read in the board's
## views (ModifierBreakdown.in_cp_view / in_threat_view) like the modifiers
## they are paired with. A client derives the same from the broadcast's
## breakdowns (ClientMatchView).
static func _badge_marks(q: EffectQueries, pid: int) -> Dictionary:
	var zone_cp: Array = ModifierBreakdown.in_cp_view(q, pid, func() -> Array: return q.get_zone_cp_breakdown(pid))
	var threat: Array = ModifierBreakdown.in_threat_view(q, pid, func() -> Array: return q.get_threat_level_breakdown(pid))
	return {
		"zone_cp": ModifierBreakdown.variable_zone_bases(zone_cp),
		"threat": ModifierBreakdown.variable_base(threat, "threat_var_base"),
		"zone_no_engage": ModifierBreakdown.non_engaging_zones(zone_cp),
		"zone_total_cp": ModifierBreakdown.zone_amounts(ModifierBreakdown.zone_total_cp(q, pid)),
	}


func threat_mod(seat: int) -> int:
	return _session.threat_label_mod(seat)


func zoom_entries(seat: int, location: String, index: int) -> Array:
	var tm := _session.turn_manager
	if tm == null or tm.effect_handler == null:
		return []
	return ModifierBreakdown.zoom_entries(tm.effect_handler, seat, location, index)


## The rules engine's answer for the turn seat, the opponent argument the
## Play and Invade rules take being RulesEngine.any_opponent. What a remote
## turn seat's action context carries (MultiplayerSync.compute_playable_data).
func playable() -> Dictionary:
	var state := _state()
	if state == null:
		return {}
	var rules := _session.turn_manager.rules_engine
	var p := state.get_current_player()
	var opponent := RulesEngine.any_opponent(state, p)
	var playable_battle := rules.get_playable_battle_cards(p, opponent)
	var battle_zones_per_card: Dictionary = {}
	for idx in playable_battle:
		var card: Dictionary = p.hand[idx]
		var card_id: String = card.get("id", "")
		if not card_id.is_empty():
			battle_zones_per_card[card_id] = rules.get_valid_zones_for_card(card, p, opponent)
	return {
		"valid_actions": rules.get_valid_actions(state),
		"battle_cards": playable_battle,
		"battle_zones": battle_zones_per_card,
		"strategy_cards": rules.get_playable_strategy_cards(p),
		"monster_cards": rules.get_playable_monsters(p),
		"rage_cards": rules.get_monster_cards_for_rage(p),
		"invade_cards": rules.get_discardable_cards_for_invade(p, opponent),
	}


func battle_zones(seat: int, card_id: String) -> Array[int]:
	var state := _state()
	if state == null or seat < 0 or seat >= state.players.size():
		var none: Array[int] = []
		return none
	var rules := _session.turn_manager.rules_engine
	var p := state.players[seat]
	var opponent := RulesEngine.any_opponent(state, p)
	var card_data := _hand_card(p, card_id)
	if not card_data.is_empty():
		return rules.get_valid_zones_for_card(card_data, p, opponent)
	return rules.get_valid_zones_for_battle_card(p, opponent)


## The card `card_id` (instance id) of `p`'s hand; {} if none.
static func _hand_card(p: PlayerState, card_id: String) -> Dictionary:
	if card_id.is_empty():
		return {}
	for card: Dictionary in p.hand:
		if card.get("id", "") == card_id:
			return card
	return {}
