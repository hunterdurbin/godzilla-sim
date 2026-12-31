extends RefCounted
## What drawing the board costs, and how its deck piles look
## (hunterdurbin/godzilla-sim-issue-tracker#481, for the track
## hunterdurbin/godzilla-sim-issue-tracker#476): stages a full board, shoots
## it (`still`), shoots seat 0's deck mid-shuffle (`shuffle_1`, `shuffle_2`,
## stepped by hand so every run stops at the same instant), then times it
## with the board hidden, shown, and shown without its deck piles, in ROUNDS
## alternating rounds.
## Each `COST` line: the median, lowest and 90th percentile time of one
## forced draw plus the readback that waits for the GPU, the canvas draw
## calls of that frame, and the `clip_children` items shown.
## It forces its frames (RenderingServer.force_draw) because the frame
## monitors freeze when macOS hides the window. Compare numbers only between
## runs on one machine with nothing else running, and read `hidden` as the
## floor: no time decides PASS.
## Run: SCENARIO_SEED=7 SCENARIO_RES=1920x1080 [SCENARIO_MOBILE=1] [SCENARIO_SEATS=4] \
##   .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/board_draw_cost.gd <shots>

const BATTLE_CARDS: Array[String] = ["EBP01-010", "EBP01-012", "EBP01-014", "EBP01-016", "EBP01-018"]
const ROUNDS := 3
const FRAMES := 40
## The shuffle shot: how long it lasts, and the instants shot.
const SHUFFLE_TIME := 1.0
const SHUFFLE_SHOTS: Array[float] = [0.15, 0.35]


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GameSettings.turn_outline_effect = 6 # solid: no pulse between runs (in memory only)
	await v.until_turn(v.tm.first_player_id)
	for seat: int in range(v.gs.seat_count()):
		for zone in range(BATTLE_CARDS.size()):
			if zone + 1 != v.gs.players[seat].monster_zone:
				v.ed.add_to_zone(seat, zone, v.ed.mint_card(BATTLE_CARDS[zone]), true)
	v.board.sync_seat_boards()
	for seat: int in range(v.gs.seat_count()):
		v.board.board_for(seat).set_active_glow(seat == v.gs.current_player_id)
	await v.wait(3.0) # the turn banner gone
	v.note("%s, %s, window %s, mobile=%s, seats=%d" % [RenderingServer.get_video_adapter_name(),
		RenderingServer.get_current_rendering_method(), DisplayServer.window_get_size(),
		GameSettings.use_mobile_layout, v.gs.seat_count()])
	_shot(v, "still")
	await _shoot_shuffle(v)
	await _time(v)


## A shot of the board as it is now: drawn first, for a hidden window.
func _shot(v: Node, label: String) -> void:
	RenderingServer.force_draw(false)
	v.shot(label)


## Seat 0's deck stopped at SHUFFLE_SHOTS of its shuffle, played as
## FlightQueue plays it (the leaving pose's `animate`) on a paused tween.
func _shoot_shuffle(v: Node) -> void:
	var deck := LogPlace.location(0, LogPlace.AREA_DECK)
	var flight := CardFlight.make([], deck, deck, CardFlight.CAUSE_DECK_SHUFFLE, 1)
	var board: Control = v.board.board_for(0)
	var hold: FlightHold = board.flight_place(LogPlace.AREA_DECK).hold(
			FlightLeg.new(flight, deck, true, FlightQueue.KIND_JOSTLE, false, v.board))
	var tweens: Array[Tween] = []
	hold.pose(0).animate.call(SHUFFLE_TIME, func(node: Node) -> Tween:
		var tween := node.create_tween()
		tween.pause()
		tweens.append(tween)
		return tween)
	if tweens.is_empty():
		v.note("FAIL the deck did not jostle")
		return
	var at := 0.0
	for i in range(SHUFFLE_SHOTS.size()):
		tweens[0].custom_step(SHUFFLE_SHOTS[i] - at)
		at = SHUFFLE_SHOTS[i]
		await v.wait(0.2)
		_shot(v, "shuffle_%d" % (i + 1))
	board.reset_flight_places()
	await v.wait(0.2)


func _time(v: Node) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var piles: Array[Control] = []
	for seat: int in range(v.gs.seat_count()):
		var board: Control = v.board.board_for(seat)
		piles.append(board.deck_display())
		piles.append(board.monster_info_display)
	for i in range(ROUNDS):
		v.board.visible = false
		await _measure(v, "hidden")
		v.board.visible = true
		await _measure(v, "shown")
		for pile in piles:
			pile.visible = false
		await _measure(v, "no deck piles")
		for pile in piles:
			pile.visible = true


func _measure(v: Node, label: String) -> void:
	await v.wait(0.2)
	var viewport: Viewport = v.get_viewport()
	var times: Array[float] = []
	for i in range(FRAMES):
		var from := Time.get_ticks_usec()
		RenderingServer.force_draw(false)
		viewport.get_texture().get_image()
		times.append((Time.get_ticks_usec() - from) / 1000.0)
	times.sort()
	var draws := RenderingServer.viewport_get_render_info(viewport.get_viewport_rid(),
			RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
	v.note("COST %-13s median=%.2fms min=%.2f p90=%.2f draws=%d clips=%d" % [
		label, times[int(FRAMES * 0.5)], times[0], times[int(FRAMES * 0.9)], draws, _clips(v.board)])


## How many visible items under `node` clip their children (`clip_children`).
func _clips(node: Node) -> int:
	var count := 0
	var item := node as CanvasItem
	if item and item.clip_children != CanvasItem.CLIP_CHILDREN_DISABLED and item.is_visible_in_tree():
		count += 1
	for child in node.get_children():
		count += _clips(child)
	return count
