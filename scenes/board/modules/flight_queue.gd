class_name FlightQueue
extends Node

## The board's card-flight queue (ADR 0012,
## hunterdurbin/godzilla-sim-issue-tracker#239 rows 3, 9–11, 13, 18): the
## engine emits flights and never waits; this module plays them behind it,
## in order.
##
## Sources: the engine's `GameEvents.card_flight` on a host or solo board
## (bound on GameSession.session_started, like BoardSfx; the multiplayer
## host also queues each one on MultiplayerSync for the clients), and on a
## client the flights of each state broadcast (`GameBoardClientPort
## .play_flights`, before that broadcast's state applies). Every flight is
## shown as this board's seat may see it (`CardFlight.for_viewer`).
##
## Playing: flights of one engine operation (`CardFlight.KEY_GROUP`) fly
## together, each card `STAGGER` after the one before; groups play one
## after another. A card in flight is hidden at its destination, and the
## pile it leaves keeps counting it until it takes off
## (`PlayerBoard.hold_count` / `claim_hand_arrivals`). Cards fly face down
## unless they leave a public area; a card this viewer may see flips face up
## as it lands in a face-up hand (row 9). Start and end points come from
## each seat's PlayerBoard geometry (row 18).
##
## Input (row 13): while the queue is busy BoardInputRouter holds the
## game-action intents (`holds`), and `busy_changed` re-derives the board's
## offers (`GameBoard.refresh_actions`). Looking stays live.

## The queue started or stopped playing.
signal busy_changed(busy: bool)

## Animation kinds. Every cause the engine emits needs one
## (tests/unit/board/test_flight_coverage.gd, row 7).
const KIND_DIRECT := "direct"
const KIND_SHOWCASE := "showcase"
const KIND_BY_CAUSE: Dictionary[String, String] = {
	CardFlight.CAUSE_DRAW: KIND_DIRECT,
}

## Seconds, at speed 1.0.
const FLIGHT_TIME := 0.35
const STAGGER := 0.08
const FLIP_TIME := 0.08
const FLY_Z := 200

const CARD_SCENE := preload("res://scenes/cards/Card.tscn")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## Animation speed multiplier; 0 plays nothing (every flight lands at once).
## The Animation speed option (row 6) sets it.
var speed: float = default_speed

## The speed a new board's queue starts at. The board UI tests set 0 (row 6:
## tests run with animations Off) before they build a board.
static var default_speed: float = 1.0

var _board: Node
var _session: GameSession
var _sync: MultiplayerSync
## Queued groups, oldest first: each {"group": int, "entries": Array} where
## an entry is {"flight": Dictionary, "cards": Array[Control]} (the
## destination hand cards, null for one not claimed).
var _groups: Array[Dictionary] = []
var _playing: bool = false
var _flying: Array[Control] = []
var _landings_left: int = 0
## Bumped by `clear`, so callbacks of a cleared flight do nothing.
var _epoch: int = 0


func _ready() -> void:
	_board = get_parent()
	_session = _board.get_node_or_null("GameSession") as GameSession
	if _session == null:
		push_error("[FlightQueue] No GameSession sibling — flights will not play.")
		return
	_sync = _session.get_node_or_null("MultiplayerSync") as MultiplayerSync
	_session.session_started.connect(_bind)


func _bind() -> void:
	clear()
	var tm: TurnManager = _session.turn_manager
	if tm == null:
		return # Client peer: flights arrive with the state broadcasts
	if not tm.events.card_flight.is_connected(_on_engine_flight):
		tm.events.card_flight.connect(_on_engine_flight)


func _on_engine_flight(flight: Dictionary) -> void:
	if _sync and _sync.is_multiplayer_match and _sync.net.is_host():
		_sync.queue_flight(flight)
	enqueue(CardFlight.for_viewer(flight, _board.acting_seat()))


## Whether flights are queued or playing.
func is_busy() -> bool:
	return _playing or not _groups.is_empty()


## Whether BoardInputRouter holds `intent` while the queue is busy: every
## game-action step and answer. Looking and conceding are never held, nor is
## a step confirmation (an engine pacing hook, which auto-skip answers too).
func holds(intent: BoardIntent) -> bool:
	return is_busy() and not intent.is_never_refused() \
			and intent.kind != BoardIntent.Kind.CONFIRM_STEP


## Queue flights received from the host, in order.
func enqueue_all(flights: Array[Dictionary]) -> void:
	for flight in flights:
		enqueue(flight)


## Queue one flight (already blanked for this board's seat). A cause with no
## animation kind yet, or speed 0, plays nothing.
func enqueue(flight: Dictionary) -> void:
	if speed <= 0.0 or not KIND_BY_CAUSE.has(str(flight.get(CardFlight.KEY_CAUSE, ""))):
		return
	var from: Dictionary = flight[CardFlight.KEY_FROM]
	var ids: Array = flight[CardFlight.KEY_CARD_IDS]
	var src := _player_board(LogPlace.side_of(from))
	if src:
		src.hold_count(LogPlace.area_of(from), ids.size())
	var entry := {"flight": flight, "cards": [] as Array[Control]}
	_claim(entry)
	if (entry["cards"] as Array).size() < ids.size():
		# A client's destination cards appear when the broadcast's state
		# applies, later this frame.
		_claim.call_deferred(entry)
	var group := int(flight.get(CardFlight.KEY_GROUP, -1))
	if not _groups.is_empty() and int(_groups.back()["group"]) == group and group >= 0:
		(_groups.back()["entries"] as Array).append(entry)
	else:
		_groups.append({"group": group, "entries": [entry]})
	if not _playing:
		_playing = true
		busy_changed.emit(true)
		_play_next.call_deferred(_epoch)


## Claim the destination hand cards not claimed yet.
func _claim(entry: Dictionary) -> void:
	var flight: Dictionary = entry["flight"]
	var to: Dictionary = flight[CardFlight.KEY_TO]
	var ids: Array = flight[CardFlight.KEY_CARD_IDS]
	var cards: Array[Control] = entry["cards"]
	if cards.size() >= ids.size() or LogPlace.area_of(to) != LogPlace.AREA_HAND:
		return
	var dest := _player_board(LogPlace.side_of(to))
	if dest == null:
		return
	var claimed := dest.claim_hand_arrivals(ids.slice(cards.size()))
	# Keep the claimed prefix only: a card not in the hand yet is retried.
	for card in claimed:
		if card == null:
			break
		cards.append(card)


## Drop everything queued or flying, show every held card and count
## (a rematch; the board going away).
func clear() -> void:
	_epoch += 1
	_groups.clear()
	for fly in _flying:
		if is_instance_valid(fly):
			fly.queue_free()
	_flying.clear()
	_landings_left = 0
	for pb in _player_boards():
		pb.release_flight_holds()
	if _playing:
		_playing = false
		busy_changed.emit(false)


func _play_next(epoch: int) -> void:
	if epoch != _epoch:
		return
	if _groups.is_empty():
		_playing = false
		busy_changed.emit(false)
		return
	var group: Dictionary = _groups.pop_front()
	var order := 0
	_landings_left = 0
	for entry: Dictionary in group["entries"]:
		var ids: Array = entry["flight"][CardFlight.KEY_CARD_IDS]
		_landings_left += ids.size()
		for k in range(ids.size()):
			_launch.call_deferred(entry, k, order * STAGGER / speed, epoch)
			order += 1
	if _landings_left == 0:
		_play_next.call_deferred(epoch)


func _launch(entry: Dictionary, k: int, delay: float, epoch: int) -> void:
	if delay > 0.0:
		get_tree().create_timer(delay).timeout.connect(_take_off.bind(entry, k, epoch))
	else:
		_take_off(entry, k, epoch)


func _take_off(entry: Dictionary, k: int, epoch: int) -> void:
	if epoch != _epoch:
		return
	var flight: Dictionary = entry["flight"]
	var from: Dictionary = flight[CardFlight.KEY_FROM]
	var src := _player_board(LogPlace.side_of(from))
	if src:
		src.hold_count(LogPlace.area_of(from), -1)
	var cards: Array[Control] = entry["cards"]
	var target: Control = cards[k] if k < cards.size() else null
	var start := src.flight_rect(LogPlace.area_of(from), LogPlace.index_of(from)) if src else Rect2()
	if target == null or not is_instance_valid(target) or not target.is_visible_in_tree() \
			or not start.has_area():
		_land(entry, target, null, epoch)
		return
	var id := str((flight[CardFlight.KEY_CARD_IDS] as Array)[k])
	var fly: Control = CARD_SCENE.instantiate()
	fly.top_level = true
	fly.z_index = FLY_Z
	_ignore_mouse(fly)
	_board.add_child(fly)
	if "card_data" in target:
		fly.set_card_data_dict(target.card_data)
	fly.set_face_down(id.is_empty() or LogPlace.is_hidden_area(from))
	_flying.append(fly)
	var natural: Vector2 = fly.size
	var from_xf := Transform2D(0.0, start.size / natural, 0.0, start.position)
	_place(0.0, fly, from_xf, target, natural)
	var tween := fly.create_tween()
	tween.tween_method(_place.bind(fly, from_xf, target, natural), 0.0, 1.0, FLIGHT_TIME / speed) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	var flips: bool = fly.is_face_down and not id.is_empty() and "is_face_down" in target \
			and not target.is_face_down
	if flips:
		tween.tween_method(_flip.bind(fly, from_xf, target, natural), 1.0, 0.0, FLIP_TIME / speed)
		tween.tween_callback(fly.set_face_down.bind(false))
		tween.tween_method(_flip.bind(fly, from_xf, target, natural), 0.0, 1.0, FLIP_TIME / speed)
	tween.tween_callback(_land.bind(entry, target, fly, epoch))


## Put `fly` at `t` of the way from `from_xf` to where `target` is drawn now
## (the hand fan may still be settling), squeezed to `flip` of its width
## about its middle (a flip turning it over).
func _place(t: float, fly: Control, from_xf: Transform2D, target: Control, natural: Vector2,
		flip: float = 1.0) -> void:
	if not is_instance_valid(target):
		return
	var to_xf := target.get_global_transform() * Transform2D(0.0, target.size / natural, 0.0, Vector2.ZERO)
	var xf := from_xf.interpolate_with(to_xf, t)
	if flip < 1.0:
		xf = xf * Transform2D(0.0, Vector2(maxf(flip, 0.001), 1.0), 0.0,
				Vector2(natural.x * (1.0 - flip) / 2.0, 0.0))
	fly.position = xf.origin
	fly.rotation = xf.get_rotation()
	fly.scale = xf.get_scale()


func _flip(flip: float, fly: Control, from_xf: Transform2D, target: Control, natural: Vector2) -> void:
	_place(1.0, fly, from_xf, target, natural, flip)


func _land(entry: Dictionary, target: Control, fly: Control, epoch: int) -> void:
	if epoch != _epoch:
		return
	if fly:
		_flying.erase(fly)
		fly.queue_free()
	var to: Dictionary = entry["flight"][CardFlight.KEY_TO]
	var dest := _player_board(LogPlace.side_of(to))
	if dest and target:
		dest.land_hand_card(target)
	_landings_left -= 1
	if _landings_left <= 0:
		_play_next(epoch)


static func _ignore_mouse(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_mouse(child)


func _player_boards() -> Array[PlayerBoardScript]:
	var out: Array[PlayerBoardScript] = []
	for pb: Variant in [_board.get("player1_board"), _board.get("player2_board")]:
		if pb is PlayerBoardScript:
			out.append(pb)
	return out


func _player_board(side: int) -> PlayerBoardScript:
	for pb in _player_boards():
		if pb.player_id == side:
			return pb
	return null
