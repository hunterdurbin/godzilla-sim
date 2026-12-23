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


func counter_opponent() -> int:
	var state := _state()
	return state.counter_opponent_id if state != null else -1


func is_isolated(seat: int) -> bool:
	var state := _state()
	return state != null and seat >= 0 and seat < state.players.size() and state.is_isolated(seat)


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
		d.cp_mod = entry_or(labels.get("cp", []), seat, 0)
		d.threat_mod = entry_or(labels.get("threat", []), seat, 0)
		d.zone_cp_mods.assign(entry_or(labels.get("zone_cp", []), seat, []))
		d.strategy_cp_mods.assign(entry_or(labels.get("strategy_cp", []), seat, []))
		d.monster_cp_mod = entry_or(labels.get("monster_cp", []), seat, 0)
		if eh:
			var q := eh.queries
			d.zone_rank_mods.assign(q.get_zone_rank_modifiers(seat))
			d.hand_rank_mods.assign(_session.compute_hand_rank_mods(p))
			d.hand_power_mods.assign(_session.compute_hand_power_mods(p))
			d.badge_marks = badge_marks(
					ModifierBreakdown.in_cp_view(q, seat, func() -> Array: return q.get_zone_cp_breakdown(seat)),
					ModifierBreakdown.in_threat_view(q, seat, func() -> Array: return q.get_threat_level_breakdown(seat)),
					ModifierBreakdown.zone_total_cp(q, seat))
		out.append(d)
	return out


func threat_mod(seat: int) -> int:
	return _session.threat_label_mod(seat)


func zoom_entries(seat: int, location: String, index: int) -> Array:
	var tm := _session.turn_manager
	if tm == null or tm.effect_handler == null:
		return []
	return ModifierBreakdown.zoom_entries(tm.effect_handler, seat, location, index)


## The rules engine's answer for the turn seat, the opponent argument the
## Play and Invade rules take being RulesEngine.any_opponent. What a remote
## turn seat's action context carries (MatchHost._route_action_context).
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
