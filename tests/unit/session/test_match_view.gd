extends GdUnitTestSuite

## MatchView (hunterdurbin/godzilla-sim-issue-tracker#277): the adapter
## contract. A host match's HostMatchView and the ClientMatchView a client
## fills from that match's state broadcast (StateCodec, through the client's
## real MultiplayerSync reception) answer the same for every seat: the
## display records, whose turn, the turn and phase, and the turn seat's
## playable data. Plus each adapter's own edges: the host's labels for every
## seat and its counter opponent / isolated seats, the client sizing itself
## from the snapshot and resetting on match_reset.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const SessionTree := preload("res://tests/fixtures/session_tree.gd")

var _host: SessionTree
var _tm: TurnManager


func after_test() -> void:
	if _host != null:
		_host.session._turn_manager = null
		_host.board.free()
		_host = null
	if _tm != null:
		_tm.teardown()
		_tm = null


## A Head-to-head match on seat 0's main phase whose numbers all move: a
## threat modifier (EBP02-002 with a strategy in play), a zone CP modifier
## (EBP01-017 in zone 8), a hand play-cost modifier (EBP02-039 on Biollante,
## EBP01-048), a hand CP preview (EBP01-075 at 2 rage) and a counter
## engagement restriction from the opponent (EBP01-028).
func _state() -> GameState:
	return States.make_state({
		"p0": {
			"current_monster": Real.instance("EBP02-002"),
			"strategy_zones": [Real.instance("EBP02-039")],
			"hand": [Real.instance("EBP01-048"), Real.instance("EBP01-075"), Real.instance("EBP01-017", 1)],
			"rage": 2,
			"zone_cards": {7: Real.instance("EBP01-017"), 3: Real.instance("EBP01-075", 1)},
		},
		"p1": {
			"current_monster": Real.instance("EBP01-014"),
			"strategy_zones": [Real.instance("EBP01-028")],
			"hand": [Real.instance("EBP01-046")],
			"zone_cards": {4: Real.instance("EBP01-017", 2)},
		},
	})


## The host: a session running `state`'s match.
func _host_session(state: GameState) -> GameSession:
	_host = SessionTree.new(self)
	_tm = States.make_turn_manager(state)
	_host.session._turn_manager = _tm
	return _host.session


## A client watching from `viewer`, after the host's state broadcast and (on
## the viewer's turn) its action context reached it, as MatchHost sends them.
## `older_host`: the broadcast also carries the stats fields older hosts sent.
func _client_session(host: GameSession, viewer: int, older_host: bool = false) -> GameSession:
	# Its own parent: a second "GameBoard" beside the host's would be renamed.
	var screen: Node = auto_free(Node.new())
	add_child(screen)
	var tree := SessionTree.new(screen)
	var client := tree.session
	client.bind_seated_table(viewer)
	client.client_match.gradients_applied = true # no first-apply RPC to a host
	var host_sync: MultiplayerSync = host.get_node("MultiplayerSync")
	var sync: MultiplayerSync = client.get_node("MultiplayerSync")
	var data := host_sync._serialize_game_state(viewer)
	if older_host:
		data.merge({"stats_elapsed_ms": [3000, 0], "stats_game_start_ms": 1000, "stats_turn_start_ms": 4000})
		for player: Dictionary in data["players"]:
			player.merge({"stats_deck_name": "Deck", "stats_decklist": {"main_entries": [], "monster_deck": []}})
	var envelope := {"v": 1, "bv": -1, "d": data}
	sync._rpc_receive_state(StateCodec.wrap_state_payload(var_to_bytes(envelope)))
	if host.match.current_seat() == viewer:
		var actions: Array = _tm.rules_engine.get_valid_actions(_tm.game_state)
		sync._rpc_receive_action_context(JSON.stringify(actions), JSON.stringify(host.match.playable()))
	return client


func test_both_adapters_show_every_seat_the_same_to_the_turn_seat() -> void:
	_assert_same_seats(0)


func test_both_adapters_show_every_seat_the_same_to_the_other_seat() -> void:
	_assert_same_seats(1)


func test_a_client_takes_an_older_hosts_broadcast_with_stats_fields() -> void:
	_assert_same_seats(1, true)


func _assert_same_seats(viewer: int, older_host: bool = false) -> void:
	var host := _host_session(_state())
	var client := _client_session(host, viewer, older_host)
	var host_view := host.match
	var client_view := client.match

	assert_bool(host_view != host.client_match).is_true() # the engine's
	assert_bool(client_view == client.client_match).is_true() # the broadcast's
	assert_bool(client_view.has_state()).is_true()
	assert_int(client_view.seat_count()).is_equal(host_view.seat_count())
	assert_int(client_view.current_seat()).is_equal(host_view.current_seat())
	assert_int(client_view.turn_number()).is_equal(host_view.turn_number())
	assert_int(client_view.phase()).is_equal(host_view.phase())
	var host_displays := host_view.seat_displays()
	var client_displays := client_view.seat_displays()
	assert_int(client_displays.size()).is_equal(host_displays.size())
	for seat in range(mini(host_displays.size(), client_displays.size())):
		assert_dict(_plain(client_displays[seat].values()) as Dictionary) \
				.is_equal(_plain(host_displays[seat].values()) as Dictionary)
		_assert_same_player(client_displays[seat].player, host_displays[seat].player, seat == viewer)
		assert_int(client_view.threat_mod(seat)).is_equal(host_view.threat_mod(seat))
	# Something to compare: the numbers moved.
	assert_int(host_displays[0].threat_mod).is_equal(5000)
	assert_int(int(host_displays[0].hand_rank_mods[0])).is_equal(-3)
	assert_int(int(host_displays[0].hand_power_mods[1])).is_equal(6000)
	assert_int(int(host_displays[0].zone_cp_mods[7])).is_equal(3000)


func test_both_adapters_offer_the_turn_seat_what_the_rules_allow() -> void:
	var host := _host_session(_state())
	var client := _client_session(host, 0)
	# The rules' own answer for the turn seat (seat 0).
	var state := _tm.game_state
	var rules := _tm.rules_engine
	var p := state.players[0]
	var opponent := RulesEngine.any_opponent(state, p)
	var battle := rules.get_playable_battle_cards(p, opponent)
	var zones: Dictionary = {}
	for idx in battle:
		zones[str(p.hand[idx].get("id", ""))] = rules.get_valid_zones_for_card(p.hand[idx], p, opponent)
	var expected := {
		"valid_actions": rules.get_valid_actions(state),
		"battle_cards": battle,
		"battle_zones": zones,
		"strategy_cards": rules.get_playable_strategy_cards(p),
		"monster_cards": rules.get_playable_monsters(p),
		"rage_cards": rules.get_monster_cards_for_rage(p),
		"invade_cards": rules.get_discardable_cards_for_invade(p, opponent),
	}

	assert_array(battle).is_not_empty()
	assert_dict(_plain(host.match.playable()) as Dictionary).is_equal(_plain(expected) as Dictionary)
	assert_dict(_plain(client.match.playable()) as Dictionary).is_equal(_plain(expected) as Dictionary)
	for card_id: String in zones:
		assert_array(_plain(host.match.battle_zones(0, card_id)) as Array).is_equal(_plain(zones[card_id]) as Array)
		assert_array(_plain(client.match.battle_zones(0, card_id)) as Array).is_equal(_plain(zones[card_id]) as Array)


## At an All Together table the wire still carries two seats (online All
## Together, hunterdurbin/godzilla-sim-issue-tracker#236), so the client
## takes a snapshot widened to every seat as such a wire would carry it,
## from the host's own per-seat queries; both adapters then answer the same
## for every seat, seat 2's counter labels the host's silent no-label values.
func test_both_adapters_show_every_seat_of_an_all_together_table_the_same() -> void:
	var state := States.make_table(3, {
		"p0": {"current_monster": Real.instance("EBP01-014", 1), "rage": 1,
			"hand": [Real.instance("EBP01-048"), Real.instance("EBP01-075")],
			"zone_cards": {7: Real.instance("EBP01-017")}},
		"p1": {"current_monster": Real.instance("EBP02-002"), "strategy_zones": [Real.instance("EBP02-039")]},
		"p2": {"current_monster": Real.instance("EBP01-014"), "rage": 2, "hand": [Real.instance("EBP01-046")],
			"zone_cards": {7: Real.instance("EBP01-017", 1)}},
	})
	var host := _host_session(state)
	var viewer := 0
	var host_sync: MultiplayerSync = host.get_node("MultiplayerSync")
	var data: Dictionary = host_sync._serialize_game_state(viewer)
	var q := _tm.effect_handler.queries
	var players: Array = []
	var zone_rank: Array = []
	var hand_rank: Array = []
	var hand_power: Array = []
	var breakdowns: Dictionary = data["modifier_breakdowns"]
	for seat in range(state.players.size()):
		var pd := StateCodec.serialize_player_state(state.players[seat])
		if seat != viewer:
			pd.erase("hand")
		players.append(pd)
		zone_rank.append(q.get_zone_rank_modifiers(seat))
		hand_rank.append(host.compute_hand_rank_mods(state.players[seat]))
		hand_power.append(host.compute_hand_power_mods(state.players[seat]))
		if seat >= 2:
			(breakdowns["zone_cp"] as Array).append(ModifierBreakdown.in_cp_view(q, seat,
					func() -> Array: return q.get_zone_cp_breakdown(seat)))
			(breakdowns["threat"] as Array).append(ModifierBreakdown.in_threat_view(q, seat,
					func() -> Array: return q.get_threat_level_breakdown(seat)))
			(breakdowns["zone_total_cp"] as Array).append(ModifierBreakdown.zone_total_cp(q, seat))
	data["players"] = players
	data["zone_rank_modifiers"] = zone_rank
	data["hand_rank_modifiers"] = hand_rank
	data["hand_power_modifiers"] = hand_power
	var client := ClientMatchView.new()
	client.apply_snapshot(bytes_to_var(var_to_bytes(data)), viewer)

	var host_displays := host.match.seat_displays()
	var client_displays := client.seat_displays()
	assert_int(host_displays.size()).is_equal(3)
	assert_int(client_displays.size()).is_equal(3)
	for seat in range(mini(host_displays.size(), client_displays.size())):
		assert_dict(_plain(client_displays[seat].values()) as Dictionary) \
				.is_equal(_plain(host_displays[seat].values()) as Dictionary)
		_assert_same_player(client_displays[seat].player, host_displays[seat].player, seat == viewer)
	# Seat 2's labels are the engine's too (hunterdurbin/godzilla-sim-issue-tracker#233):
	# its EBP01-017 in zone 8 counts.
	assert_int(host_displays[2].cp_mod).is_equal(3000)
	assert_int(host_displays[2].zone_cp_mods[7]).is_equal(3000)


func test_both_adapters_zoom_a_zone_card_the_same() -> void:
	var host := _host_session(_state())
	var client := _client_session(host, 1)

	assert_array(client.match.zoom_entries(0, "zone", 7)).is_not_empty()
	assert_array(_plain(client.match.zoom_entries(0, "zone", 7)) as Array) \
			.is_equal(_plain(host.match.zoom_entries(0, "zone", 7)) as Array)


func test_the_host_shows_counter_labels_for_every_seat() -> void:
	# All Together (hunterdurbin/godzilla-sim-issue-tracker#233): seat 2's
	# labels and badges come from the engine as seats 0 and 1's do.
	var state := States.make_table(3, {"p2": {"rage": 1}})
	var host := _host_session(state)
	var displays := host.match.seat_displays()

	assert_int(displays.size()).is_equal(3)
	assert_int(displays[2].cp_mod).is_equal(0)
	assert_int(displays[2].threat_mod).is_equal(0)
	assert_int(displays[2].zone_cp_mods.size()).is_equal(8)
	assert_object(displays[2].player).is_same(state.players[2])


func test_the_host_names_the_counter_opponent_and_the_isolated_seats() -> void:
	# Seat 0's counter phase against seat 2 at four seats: seats 1 and 3 sit
	# it out (AT-5.4.2; hunterdurbin/godzilla-sim-issue-tracker#233).
	var state := States.make_table(4)
	var host := _host_session(state)
	assert_int(host.match.counter_opponent()).is_equal(-1)
	state.current_phase = CardEnums.GamePhase.COUNTER
	state.counter_opponent_id = 2

	assert_int(host.match.counter_opponent()).is_equal(2)
	assert_array([0, 1, 2, 3].map(func(seat: int) -> bool: return host.match.is_isolated(seat))) \
			.is_equal([false, true, false, true])
	assert_bool(host.match.is_isolated(7)).is_false()


func test_a_client_names_no_counter_opponent_and_isolates_no_one() -> void:
	var view := ClientMatchView.new()
	assert_int(view.counter_opponent()).is_equal(-1)
	assert_bool(view.is_isolated(1)).is_false()


func test_the_client_sizes_itself_from_the_snapshot() -> void:
	var view := ClientMatchView.new()
	view.seat_blanks(2)
	var state := States.make_table(3)
	var players: Array = []
	for p in state.players:
		players.append(StateCodec.serialize_player_state(p))

	view.apply_snapshot({"current_player_id": 2, "players": players, "cp_modifiers": [1000, 0]}, 0)

	assert_int(view.seat_count()).is_equal(3)
	assert_int(view.current_seat()).is_equal(2)
	var displays := view.seat_displays()
	assert_int(displays.size()).is_equal(3)
	assert_int(displays[0].cp_mod).is_equal(1000)
	assert_int(displays[2].cp_mod).is_equal(0) # past the list: the host's no-label value
	assert_array(displays[2].zone_cp_mods).is_empty()


func test_the_client_view_resets_itself_on_match_reset() -> void:
	var host := _host_session(_state())
	var client := _client_session(host, 0)
	assert_dict(client.match.playable()).is_not_empty()

	client.reset_match()

	var view := client.client_match
	assert_int(view.seat_count()).is_equal(2) # blank seats until the next broadcast
	assert_array(view.player(0).hand).is_empty()
	assert_int(view.turn_number()).is_equal(1) # the last match's, until the next broadcast
	assert_dict(view.playable()).is_empty()
	assert_int(view.seat_displays()[0].threat_mod).is_equal(0)
	assert_bool(view.gradients_applied).is_false()


func test_a_snapshot_without_the_turn_keeps_the_last_turn_and_phase() -> void:
	var view := ClientMatchView.new()
	view.apply_snapshot({"current_player_id": 1, "turn_number": 7, "current_phase": int(CardEnums.GamePhase.COUNTER)}, 0)

	view.apply_snapshot({"current_player_id": 0}, 0)

	assert_int(view.turn_number()).is_equal(7)
	assert_int(view.phase()).is_equal(CardEnums.GamePhase.COUNTER)
	assert_int(view.current_seat()).is_equal(0)


func test_a_host_session_with_no_match_shows_none() -> void:
	var tree := SessionTree.new(self)
	auto_free(tree.board)

	assert_bool(tree.session.match == tree.session.client_match).is_true()
	assert_bool(tree.session.match.has_state()).is_false()
	assert_array(tree.session.match.seat_displays()).is_empty()


## What a client may see of `got` against the host's `want`: the public
## areas always, the hand's cards only for its own seat.
func _assert_same_player(got: PlayerState, want: PlayerState, own: bool) -> void:
	assert_object(got).is_not_null()
	if got == null:
		return
	assert_str(str(got.current_monster.get("id", ""))).is_equal(str(want.current_monster.get("id", "")))
	assert_int(got.monster_zone).is_equal(want.monster_zone)
	assert_int(got.rage).is_equal(want.rage)
	assert_int(got.hand.size()).is_equal(want.hand.size())
	assert_int(got.get_total_counter_power()).is_equal(want.get_total_counter_power())
	assert_int(got.get_threat_level()).is_equal(want.get_threat_level())
	for zone in range(8):
		assert_str(str(got.get_zone_top_card(zone).get("id", ""))).is_equal(str(want.get_zone_top_card(zone).get("id", "")))
	if own:
		assert_array(StateCodec.cards_to_ids(got.hand)).is_equal(StateCodec.cards_to_ids(want.hand))


## `value` with every array untyped and every number an int, so a typed
## host list and a decoded client list compare by their values.
static func _plain(value: Variant) -> Variant:
	if value is Array:
		var out: Array = []
		for v: Variant in value:
			out.append(_plain(v))
		return out
	if value is Dictionary:
		var out: Dictionary = {}
		for k: Variant in value:
			out[k] = _plain(value[k])
		return out
	if value is float:
		return int(value)
	return value
