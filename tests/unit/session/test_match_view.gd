extends GdUnitTestSuite

## MatchView (hunterdurbin/godzilla-sim-issue-tracker#277): the adapter
## contract. A host match's HostMatchView and the ClientMatchView a client
## fills from that match's state broadcast (StateCodec, through the client's
## real MultiplayerSync reception) answer the same for every seat: the
## display records, whose turn, the turn and phase, and the turn seat's
## playable data. Plus each adapter's own edges: the host's silent no-label
## seats past 1, the client sizing itself from the snapshot and resetting on
## match_reset.

const Cards := preload("res://tests/fixtures/cards.gd")
const States := preload("res://tests/fixtures/states.gd")
const Real := preload("res://tests/fixtures/real_cards.gd")
const SessionTree := preload("res://tests/fixtures/session_tree.gd")

var _host: SessionTree
var _tm: TurnManager


func after_test() -> void:
	if _host != null:
		_host.session.turn_manager = null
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
	_host.session.turn_manager = _tm
	return _host.session


## A client watching from `viewer`, after the host's state broadcast and (on
## the viewer's turn) its action context reached it, as MatchHost sends them.
func _client_session(host: GameSession, viewer: int) -> GameSession:
	# Its own parent: a second "GameBoard" beside the host's would be renamed.
	var screen: Node = auto_free(Node.new())
	add_child(screen)
	var tree := SessionTree.new(screen)
	var client := tree.session
	client.bind_seated_table(viewer)
	client.client_match.gradients_applied = true # no first-apply RPC to a host
	var host_sync: MultiplayerSync = host.get_node("MultiplayerSync")
	var sync: MultiplayerSync = client.get_node("MultiplayerSync")
	var envelope := {"v": 1, "bv": -1, "d": host_sync._serialize_game_state(viewer)}
	sync._rpc_receive_state(StateCodec.wrap_state_payload(var_to_bytes(envelope)))
	if host.match.current_seat() == viewer:
		var actions: Array = _tm.rules_engine.get_valid_actions(_tm.game_state)
		sync._rpc_receive_action_context(JSON.stringify(actions), JSON.stringify(host_sync.compute_playable_data()))
	return client


func test_both_adapters_show_every_seat_the_same_to_the_turn_seat() -> void:
	_assert_same_seats(0)


func test_both_adapters_show_every_seat_the_same_to_the_other_seat() -> void:
	_assert_same_seats(1)


func _assert_same_seats(viewer: int) -> void:
	var host := _host_session(_state())
	var client := _client_session(host, viewer)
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


func test_both_adapters_offer_the_turn_seat_the_same_plays() -> void:
	var host := _host_session(_state())
	var client := _client_session(host, 0)
	var host_play := host.match.playable()
	var client_play := client.match.playable()

	assert_dict(_plain(client_play) as Dictionary).is_equal(_plain(host_play) as Dictionary)
	assert_array(host_play.get("battle_cards", [])).is_not_empty()
	var hand := host.match.player(0).hand
	for card: Dictionary in hand:
		var card_id: String = card.get("id", "")
		if hand.find(card) in host_play.get("battle_cards", []):
			assert_array(client.match.battle_zones(0, card_id)).is_equal(host.match.battle_zones(0, card_id))


func test_both_adapters_zoom_a_zone_card_the_same() -> void:
	var host := _host_session(_state())
	var client := _client_session(host, 1)

	assert_array(client.match.zoom_entries(0, "zone", 7)).is_not_empty()
	assert_array(_plain(client.match.zoom_entries(0, "zone", 7)) as Array) \
			.is_equal(_plain(host.match.zoom_entries(0, "zone", 7)) as Array)


func test_the_host_shows_no_counter_labels_past_seat_1() -> void:
	var state := States.make_table(3, {"p2": {"rage": 1}})
	var host := _host_session(state)
	var displays := host.match.seat_displays()

	assert_int(displays.size()).is_equal(3)
	assert_int(displays[2].cp_mod).is_equal(0)
	assert_int(displays[2].threat_mod).is_equal(0)
	assert_array(displays[2].zone_cp_mods).is_empty()
	assert_array(displays[2].strategy_cp_mods).is_empty()
	assert_object(displays[2].player).is_same(state.players[2])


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
	assert_int(view.turn_number()).is_equal(0)
	assert_dict(view.playable()).is_empty()
	assert_int(view.seat_displays()[0].threat_mod).is_equal(0)
	assert_bool(view.gradients_applied).is_false()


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
