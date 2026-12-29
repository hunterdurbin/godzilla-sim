extends GdUnitTestSuite

## The replay viewer's CP and threat labels
## (hunterdurbin/godzilla-sim-issue-tracker#359): the totals each snapshot
## recorded, on every seat's board; the printed ones for a replay recorded
## before them. Only the labels: no badge appears on the cards.

const Real := preload("res://tests/fixtures/real_cards.gd")

const MONSTER := "ESD01-001"
const BATTLE := "ESD02-013"

var _viewer: Control
var _saved_names: Array[String] = []


func before_test() -> void:
	_saved_names = GameLog.player_names.duplicate()
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF


func after_test() -> void:
	FlightQueue.forced_mode = -1
	ReplayData.pending_replay = null
	GameLog.player_names = _saved_names


func _player(seat: int) -> PlayerState:
	var ps := PlayerState.new(seat)
	ps.current_monster = Real.instance(MONSTER, seat)
	ps.monster_zone = 2
	ps.rage = 1
	ps.zones[4] = [Real.instance(BATTLE, 10 + seat)]
	return ps


## One snapshot per entry of `totals` (null: recorded without them).
func _open(seats: int, totals: Array) -> void:
	var replay := ReplayData.new()
	if seats > 2:
		replay.table = GameState.Table.ALL_TOGETHER
		replay.seat_count = seats
	replay.player_names.assign(range(seats).map(func(seat: int) -> String: return "P%d" % seat))
	for entry: Variant in totals:
		var snap := {
			"turn_number": 1, "current_player_id": 0, "phase": 0, "is_boundary": true, "log_lines": [],
			"players": range(seats).map(func(seat: int) -> Dictionary:
				return GameSerializer.serialize_player_state(_player(seat))),
		}
		if entry != null:
			snap["totals"] = entry
		replay.snapshots.append(JSON.parse_string(JSON.stringify(snap)))
	ReplayData.pending_replay = replay
	_viewer = auto_free(load("res://scenes/replay/ReplayViewer.tscn").instantiate())
	add_child(_viewer)
	await get_tree().process_frame
	await get_tree().process_frame


func _shown(seat: int) -> Array:
	var board: Control = _viewer.board_for(seat)
	return [board.cp_label.text, board.threat_label.text]


func _printed(seat: int) -> Array:
	var ps := _player(seat)
	return [NumberFormat.thousands(ps.get_total_counter_power()), NumberFormat.thousands(ps.get_threat_level())]


func test_the_labels_show_each_snapshots_recorded_totals() -> void:
	await _open(2, [[[12000, 34000], [0, 56000]], [[1000, 2000], [3000, 4000]]])
	assert_array(_shown(0)).is_equal(["12,000", "34,000"])
	assert_array(_shown(1)).is_equal(["0", "56,000"])

	_viewer._on_next_pressed()
	assert_array(_shown(0)).is_equal(["1,000", "2,000"])
	assert_array(_shown(1)).is_equal(["3,000", "4,000"])


func test_every_all_together_board_shows_its_own_after_a_seat_switch_too() -> void:
	await _open(4, [[[1000, 11000], [2000, 12000], [3000, 13000], [4000, 14000]]])
	var expected := [["1,000", "11,000"], ["2,000", "12,000"], ["3,000", "13,000"], ["4,000", "14,000"]]
	assert_array(range(4).map(_shown)).is_equal(expected)

	_viewer.watch_seat(2)
	assert_array(range(4).map(_shown)).is_equal(expected)


func test_an_older_replay_shows_the_printed_totals() -> void:
	await _open(2, [null])
	assert_array(_shown(0)).is_equal(_printed(0))
	assert_array(_shown(1)).is_equal(_printed(1))


func test_recorded_totals_put_no_badge_on_the_cards() -> void:
	await _open(2, [null, [[90000, 90000], [90000, 90000]]])
	var badges_before := _badges()
	_viewer._on_next_pressed()
	assert_array(_shown(0)).is_equal(["90,000", "90,000"])
	assert_array(_badges()).is_equal(badges_before)


## The names of the badges showing on seat 0's monster and battle card.
func _badges() -> Array:
	var board: Control = _viewer.board_for(0)
	var out: Array = []
	for card: Control in [board.monster_card, board.zone_slots[4].get_card()]:
		for node: Node in card.find_children("*Badge*", "", true, false):
			if (node as CanvasItem).visible:
				out.append(node.name)
	return out
