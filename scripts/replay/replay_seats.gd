class_name ReplaySeats
extends RefCounted

## The replay viewer's seat questions, answered from the replay alone (pure;
## hunterdurbin/godzilla-sim-issue-tracker#346, part c of #235, spec Q252–Q255,
## Q259): whose seat a replay opens from, every seat's standing at a snapshot
## and the save Play From Here starts from. The viewer
## (scenes/replay/replay_viewer.gd) shows what these return; a unit test reads
## them without a scene (tests/unit/replay/test_replay_seats.gd).


## The seat a replay opens from: the recorder's. At an All Together table
## the human's: the recorded `human_seat` (Q292), else (a file recorded
## before it) the first seat no bot played (ReplayData.bot_difficulties,
## LocalTableSetup.NO_BOT), else seat 0; a Head-to-head replay's is seat 0,
## as before (ReplayViewer.REPLAY_VIEWER_SEAT).
static func recorder_seat(replay: ReplayData) -> int:
	if not replay.is_all_together():
		return 0
	if replay.human_seat >= 0 and replay.human_seat < seat_count(replay):
		return replay.human_seat
	var at := replay.bot_difficulties.find(LocalTableSetup.NO_BOT)
	return at if at >= 0 and at < seat_count(replay) else 0


## Seats the replay shows: two at Head-to-head; at an All Together table its
## seat count, or more if its first snapshot holds more seats.
static func seat_count(replay: ReplayData) -> int:
	if not replay.is_all_together():
		return 2
	var shown := 0
	if not replay.snapshots.is_empty():
		shown = (replay.snapshots[0].get("players", []) as Array).size()
	return maxi(maxi(replay.seat_count, shown), 2)


## Every seat's name as the viewer shows it, a clash told apart: at an All
## Together table every seat whose name another shares reads
## "<name> (<seat number>)" whichever seat is watched (GameLog.disambiguate
## for no viewer); a Head-to-head replay's names as recorded.
static func display_names(replay: ReplayData) -> Array[String]:
	var names: Array[String] = replay.player_names.duplicate()
	if not replay.is_all_together():
		return names
	while names.size() < seat_count(replay):
		names.append("Player %d" % (names.size() + 1))
	return GameLog.disambiguate(names, GameLog.NO_VIEWER)


## Whether `seat` is isolated at `snap` (AT-5.4.2): GameState.is_isolated
## on the snapshot's turn seat, phase and counter opponent. A snapshot taken
## before the counter opponent was chosen names none (-1): no one is.
static func is_isolated(replay: ReplayData, snap: Dictionary, seat: int) -> bool:
	if not replay.is_all_together():
		return false
	var state := GameState.new(seat_count(replay), GameState.Table.ALL_TOGETHER)
	state.current_player_id = int(snap.get("current_player_id", 0))
	state.current_phase = int(snap.get("phase", 0)) as CardEnums.GamePhase
	state.counter_opponent_id = int(snap.get("counter_opponent_id", -1))
	return state.is_isolated(seat)


## The standings at `snap`, one entry per seat in seat order, as the board's
## (TurnTrackerModule.refresh_table): `seat`, `name` (display_names),
## `points` (counter points, AT-3.2), `turn` (the turn seat), `first` (the
## first player), `counter_opponent` (the counter opponent's "VS", never the
## turn seat's own row; AT-5.4.1) and `isolated` (is_isolated). [] for a
## Head-to-head replay.
static func standings(replay: ReplayData, snap: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not replay.is_all_together():
		return out
	var names := display_names(replay)
	var players: Array = snap.get("players", [])
	var turn_seat := int(snap.get("current_player_id", 0))
	var counter_opponent := int(snap.get("counter_opponent_id", -1))
	for seat in range(seat_count(replay)):
		var player: Dictionary = players[seat] if seat < players.size() and players[seat] is Dictionary else {}
		out.append({
			"seat": seat,
			"name": names[seat],
			"points": int(player.get("counter_points", 0)),
			"turn": seat == turn_seat,
			"first": seat == replay.first_player_id,
			"counter_opponent": seat == counter_opponent and seat != turn_seat,
			"isolated": is_isolated(replay, snap, seat),
		})
	return out


## The save Play From Here resumes at `snap` (a boundary snapshot), you in
## `seat`. A Head-to-head replay's is the solo save it always was (you in
## seat 0). An All Together replay's is a full All Together save, as
## GameSerializer.serialize_game_state writes one: the table, the counter
## opponent, each seat's bot difficulty — `seat`'s none, as you sit there,
## and every other seat a bot: a seat no bot played (the recorder's, which
## you vacate) plays at `vacated_difficulty`, so exactly one seat has
## none —, `human_seat` = `seat` and the format, for
## LocalTableSetup.apply_save. A replay records no deck picks, so the save
## carries none and the menu's selections stay as they are (a rematch
## plays them).
static func play_from_here_save(replay: ReplayData, snap: Dictionary, seat: int,
		vacated_difficulty: int = BotConfig.Difficulty.NORMAL) -> Dictionary:
	var data := {
		"version": 1,
		"turn_number": snap.get("turn_number", 1),
		"current_player_id": snap.get("current_player_id", 0),
		"current_phase": snap.get("phase", 0),
		"current_sub_phase": snap.get("sub_phase", 0),
		"player_names": Array(replay.player_names),
		"first_player_id": replay.first_player_id,
		"mode": "solo",
		"bot_difficulty": "",
		"deck_names": Array(replay.deck_names),
		"game_seed": replay.game_seed,
		"players": snap.get("players", []),
	}
	if not replay.is_all_together():
		return data
	var seats := seat_count(replay)
	var difficulties: Array[int] = []
	for s in range(seats):
		var d: int = replay.bot_difficulties[s] if s < replay.bot_difficulties.size() else LocalTableSetup.NO_BOT
		if s == seat:
			d = LocalTableSetup.NO_BOT
		elif d == LocalTableSetup.NO_BOT:
			d = vacated_difficulty
		difficulties.append(d)
	data["mode"] = "solo_bot"
	data["bot_difficulty"] = BotConfig.Difficulty.keys()[vacated_difficulty]
	data["table"] = int(GameState.Table.ALL_TOGETHER)
	data["counter_opponent_id"] = int(snap.get("counter_opponent_id", -1))
	data["bot_difficulties"] = Array(difficulties)
	data["format"] = replay.format
	data["human_seat"] = seat
	return data
