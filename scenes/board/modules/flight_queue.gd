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
## Showcase (row 4): a play (battle card, Evolve, token, strategy card,
## monster card) flies to the middle of the board, large enough to read,
## holds there `showcase_hold_for` the mode (row 12: the same for every
## seat, bot and replay), then lands in its field place, hidden there until
## it lands (`PlayerBoard.expect_field_arrival`). A token appears mid-board (it
## comes from nowhere). A resolving ability's card (`CAUSE_ACTIVATE`, from =
## to) leaves its place for the middle and comes back, hidden at its place
## while away. A strategy card is shown turned, as in its slot. The cards of
## one showcase group play one after another, never on top of each other.
##
## Input (row 13): while the queue is busy BoardInputRouter holds the
## game-action intents (`holds`), and `busy_changed` re-derives the board's
## offers (`GameBoard.refresh_actions`). Looking stays live.
##
## Known limits: the boards are found as `player1_board` / `player2_board`
## (3–4 seat tables: hunterdurbin/godzilla-sim-issue-tracker#211). A local
## flight is blanked for the acting seat when the engine emits it, so in
## hotseat a draw emitted just before the turn passes may flip (or not) for
## the previous player.

## The queue started or stopped playing.
signal busy_changed(busy: bool)

## Animation kinds. Every cause the engine emits needs one
## (tests/unit/board/test_flight_coverage.gd, row 7).
const KIND_DIRECT := "direct"
const KIND_SHOWCASE := "showcase"
const KIND_BY_CAUSE: Dictionary[String, String] = {
	CardFlight.CAUSE_DRAW: KIND_DIRECT,
	CardFlight.CAUSE_PLAY_BATTLE: KIND_SHOWCASE,
	CardFlight.CAUSE_PLAY_STRATEGY: KIND_SHOWCASE,
	CardFlight.CAUSE_PLAY_MONSTER: KIND_SHOWCASE,
	CardFlight.CAUSE_ACTIVATE: KIND_SHOWCASE,
}

## Seconds, at speed 1.0.
const FLIGHT_TIME := 0.35
const STAGGER := 0.08
const FLIP_TIME := 0.08
const FLY_Z := 200
## A showcased card's height, as a fraction of the board's (a strategy
## card's drawn width, turned). The card zoom is the reference look.
const SHOWCASE_HEIGHT := 0.5
## How far a token grows into view mid-board, from this fraction of its size.
const TOKEN_APPEAR_SCALE := 0.6

const CARD_SCENE := preload("res://scenes/cards/Card.tscn")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## Multiplier on every duration and stagger at each mode (row 6); 0 = Off.
const SPEED_BY_MODE: Dictionary[int, float] = {
	GameSettings.AnimationSpeed.OFF: 0.0,
	GameSettings.AnimationSpeed.FAST: 2.0,
	GameSettings.AnimationSpeed.NORMAL: 1.0,
}
## Seconds a Showcase holds the card mid-board at each mode (row 12).
const SHOWCASE_HOLD_BY_MODE: Dictionary[int, float] = {
	GameSettings.AnimationSpeed.OFF: 0.0,
	GameSettings.AnimationSpeed.FAST: 0.3,
	GameSettings.AnimationSpeed.NORMAL: 0.7,
}

## A GameSettings.AnimationSpeed that wins over the user's setting, or -1 to
## follow it. Unit tests, the board UI tests and the multiplayer pilot set
## Off (row 6), so no run depends on the user's settings.cfg.
static var forced_mode: int = -1

## Per-instance speed that wins over the mode, or -1 (tests).
var speed_override: float = -1.0

## Replay viewer (#249): the queue has no GameSession and its hand is the
## viewer's hand panels, so it finds the cards a flight lands as through
## this, `(seat: int, card_ids: Array) -> Array[Control]` (null for a card
## not shown), each hidden with `PlayerBoard.hide_for_flight`. Unset on a
## game board (PlayerBoard.claim_hand_arrivals).
var claim_hand: Callable

## The speed flights play at right now: the forced mode, else the user's
## setting, read live. 0 = Off: nothing flies and the queue drains at once.
var speed: float:
	get:
		return speed_override if speed_override >= 0.0 else speed_for(mode())

## The speed the group now playing runs at, fixed when it starts so a change
## in Options applies from the next group.
var _group_speed: float = 1.0
## The Showcase hold of the group now playing, in seconds, fixed with
## `_group_speed`.
var _group_hold: float = 0.0

var _board: Node
var _session: GameSession
var _sync: MultiplayerSync
## Queued groups, oldest first.
var _groups: Array[Group] = []
var _playing: bool = false
var _flying: Array[Control] = []
var _landings_left: int = 0
## Bumped by `clear`, so callbacks of a cleared flight do nothing.
var _epoch: int = 0


## The animation mode in force: the forced one, else the user's setting.
static func mode() -> int:
	return forced_mode if forced_mode >= 0 else GameSettings.animation_speed


## The duration multiplier of `animation_mode` (an unknown mode is Normal).
static func speed_for(animation_mode: int) -> float:
	return SPEED_BY_MODE.get(animation_mode, 1.0)


## The Showcase hold of `animation_mode`, in seconds (an unknown mode is Normal).
static func showcase_hold_for(animation_mode: int) -> float:
	return SHOWCASE_HOLD_BY_MODE.get(animation_mode, 0.7)


## One queued flight and the hand cards it lands as.
class Entry:
	var flight: Dictionary
	## One per card id: the destination hand card, null until claimed (or
	## for a destination that is not a hand).
	var cards: Array[Control] = []
	## One per card id: where a showcased card leaving the hand was drawn
	## when it was queued (the hand re-fans before it takes off); empty
	## otherwise.
	var starts: Array[Rect2] = []

	func _init(queued: Dictionary) -> void:
		flight = queued
		cards.resize(ids().size())
		starts.resize(ids().size())

	func ids() -> Array:
		return flight[CardFlight.KEY_CARD_IDS]

	func from() -> Dictionary:
		return flight[CardFlight.KEY_FROM]

	func to() -> Dictionary:
		return flight[CardFlight.KEY_TO]

	func unclaimed() -> int:
		return cards.count(null)

	func is_showcase() -> bool:
		return KIND_BY_CAUSE.get(str(flight.get(CardFlight.KEY_CAUSE, ""))) == KIND_SHOWCASE

	## A resolving ability's card: it leaves its place and comes back.
	func returns() -> bool:
		return LogPlace.same(from(), to())


## The flights of one engine operation (CardFlight.KEY_GROUP): they fly
## together.
class Group:
	var id: int
	var entries: Array[Entry] = []

	func _init(group_id: int) -> void:
		id = group_id


func _ready() -> void:
	_board = get_parent()
	_session = _board.get_node_or_null("GameSession") as GameSession
	if _session == null:
		if claim_hand.is_valid():
			return # the replay viewer feeds `enqueue` itself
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
	var entry := Entry.new(flight)
	var src := _player_board(LogPlace.side_of(entry.from()))
	if src:
		src.hold_count(LogPlace.area_of(entry.from()), entry.ids().size())
	if entry.is_showcase():
		_expect_showcase(entry, src)
	_claim(entry)
	if _claims_hand(entry) and entry.unclaimed() > 0 and not claim_hand.is_valid():
		# A client's destination cards appear when the broadcast's state
		# applies, later this frame.
		_claim_late.call_deferred(entry)
	var group_id := int(flight.get(CardFlight.KEY_GROUP, -1))
	if _groups.is_empty() or _groups.back().id != group_id or group_id < 0:
		_groups.append(Group.new(group_id))
	_groups.back().entries.append(entry)
	if not _playing:
		_playing = true
		busy_changed.emit(true)
		_play_next.call_deferred(_epoch)


## A queued showcase: note where each card leaving the hand is drawn now,
## and hide each played card at its destination until it lands (an
## activation's card hides only once it takes off).
func _expect_showcase(entry: Entry, src: PlayerBoardScript) -> void:
	var ids := entry.ids()
	if src and LogPlace.area_of(entry.from()) == LogPlace.AREA_HAND:
		for i in range(ids.size()):
			entry.starts[i] = src.hand_card_rect(str(ids[i]))
	var dest := _player_board(LogPlace.side_of(entry.to()))
	if dest == null or entry.returns():
		return
	for id: Variant in ids:
		dest.expect_field_arrival(LogPlace.area_of(entry.to()), LogPlace.index_of(entry.to()), str(id))


func _claims_hand(entry: Entry) -> bool:
	return LogPlace.area_of(entry.to()) == LogPlace.AREA_HAND \
			and _player_board(LogPlace.side_of(entry.to())) != null


## Claim the destination hand cards not claimed yet (PlayerBoard
## .claim_hand_arrivals hides each one it finds).
func _claim(entry: Entry) -> void:
	if not _claims_hand(entry):
		return
	var dest := _player_board(LogPlace.side_of(entry.to()))
	var ids := entry.ids()
	for i in range(ids.size()):
		if entry.cards[i] == null:
			var claimed: Array = claim_hand.call(dest.player_id, [ids[i]]) if claim_hand.is_valid() \
					else dest.claim_hand_arrivals([ids[i]])
			entry.cards[i] = claimed[0]


## The retry once this frame's state has applied. A card still missing
## lands with no flight: say so, since the board then never hid it
## (PlayerBoard.claim_hand_arrivals only finds cards made this frame).
func _claim_late(entry: Entry) -> void:
	_claim(entry)
	var missing := entry.unclaimed()
	if missing > 0:
		push_warning("[FlightQueue] %d %s card(s) flying to seat %d's hand found no new hand card; they land unanimated." % [
				missing, entry.flight.get(CardFlight.KEY_CAUSE, ""), LogPlace.side_of(entry.to())])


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
	var group: Group = _groups.pop_front()
	_group_speed = speed
	_group_hold = _hold_now()
	var order := 0
	_landings_left = 0
	for entry in group.entries:
		var ids := entry.ids()
		_landings_left += ids.size()
		# Showcased cards take turns mid-board.
		var step := _showcase_time() if entry.is_showcase() else STAGGER / _group_speed if _group_speed > 0.0 else 0.0
		for k in range(ids.size()):
			var delay := order * step if _group_speed > 0.0 else 0.0
			_launch.call_deferred(entry, k, delay, epoch)
			order += 1
	if _landings_left == 0:
		_play_next.call_deferred(epoch)


## The Showcase hold now: the mode's (row 12), or, under a test's
## `speed_override`, Normal's at that speed.
func _hold_now() -> float:
	if speed_override >= 0.0:
		return showcase_hold_for(GameSettings.AnimationSpeed.NORMAL) / speed_override \
				if speed_override > 0.0 else 0.0
	return showcase_hold_for(mode())


## Seconds one showcased card takes, from take-off to landing, in the group
## now playing.
func _showcase_time() -> float:
	return 2.0 * FLIGHT_TIME / _group_speed + _group_hold if _group_speed > 0.0 else 0.0


func _launch(entry: Entry, k: int, delay: float, epoch: int) -> void:
	if delay > 0.0:
		get_tree().create_timer(delay).timeout.connect(_take_off.bind(entry, k, epoch))
	else:
		_take_off(entry, k, epoch)


func _take_off(entry: Entry, k: int, epoch: int) -> void:
	if epoch != _epoch:
		return
	if entry.is_showcase():
		_take_off_showcase(entry, k, epoch)
		return
	var from := entry.from()
	var src := _player_board(LogPlace.side_of(from))
	if src:
		src.hold_count(LogPlace.area_of(from), -1)
	var target: Control = entry.cards[k]
	var start := src.flight_rect(LogPlace.area_of(from), LogPlace.index_of(from)) if src else Rect2()
	# Off (also switched on mid-queue): everything still queued lands at once.
	if _group_speed <= 0.0 or target == null or not is_instance_valid(target) \
			or not target.is_visible_in_tree() or not start.has_area():
		_land(entry, target, null, epoch)
		return
	var id := str(entry.ids()[k])
	var fly: Control = CARD_SCENE.instantiate()
	fly.top_level = true
	fly.z_index = FLY_Z
	# Placed by whole transforms (`_place`, `_set_xf`): Card.tscn's centre
	# pivot would shift a scaled card off its rect.
	fly.pivot_offset = Vector2.ZERO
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
	tween.tween_method(_place.bind(fly, from_xf, target, natural), 0.0, 1.0, FLIGHT_TIME / _group_speed) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	var flips: bool = fly.is_face_down and not id.is_empty() and "is_face_down" in target \
			and not target.is_face_down
	if flips:
		tween.tween_method(_flip.bind(fly, from_xf, target, natural), 1.0, 0.0, FLIP_TIME / _group_speed)
		tween.tween_callback(fly.set_face_down.bind(false))
		tween.tween_method(_flip.bind(fly, from_xf, target, natural), 0.0, 1.0, FLIP_TIME / _group_speed)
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


func _take_off_showcase(entry: Entry, k: int, epoch: int) -> void:
	var from := entry.from()
	var to := entry.to()
	var id := str(entry.ids()[k])
	var src := _player_board(LogPlace.side_of(from))
	var dest := _player_board(LogPlace.side_of(to))
	if src:
		src.hold_count(LogPlace.area_of(from), -1)
	if dest and entry.returns():
		dest.expect_field_arrival(LogPlace.area_of(to), LogPlace.index_of(to), id)
	if _group_speed <= 0.0:
		_land_showcase(entry, id, null, epoch)
		return
	var target: Control = dest.flight_target(LogPlace.area_of(to), LogPlace.index_of(to)) if dest else null
	if target and not ("card_data" in target and str(target.card_data.get("id", "")) == id):
		target = null # the place shows another card by now (e.g. overloaded later)
	var fly: Control = CARD_SCENE.instantiate()
	fly.top_level = true
	fly.z_index = FLY_Z
	# Placed by whole transforms (`_place`, `_set_xf`): Card.tscn's centre
	# pivot would shift a scaled card off its rect.
	fly.pivot_offset = Vector2.ZERO
	_ignore_mouse(fly)
	_board.add_child(fly)
	var data := _showcase_data(id, target)
	if not data.is_empty():
		fly.set_card_data_dict(data)
	fly.set_face_down(id.is_empty())
	_flying.append(fly)
	var natural: Vector2 = fly.size
	var turned := int(data.get("card_type", -1)) == CardEnums.CardType.STRATEGY
	var mid_xf := _showcase_xf(natural, turned)
	var land_xf := _rect_xf(_card_rect_in(dest.flight_rect(LogPlace.area_of(to), LogPlace.index_of(to))), natural) \
			if dest else mid_xf
	var from_xf: Transform2D
	if entry.returns() and target:
		from_xf = _target_xf(target, natural)
	else:
		var start: Rect2 = entry.starts[k]
		if not start.has_area() and src:
			start = _card_rect_in(src.flight_rect(LogPlace.area_of(from), LogPlace.index_of(from)))
		# A token comes from nowhere: it grows into view mid-board.
		from_xf = _rect_xf(start, natural) if start.has_area() \
				else mid_xf * Transform2D(0.0, Vector2.ONE * TOKEN_APPEAR_SCALE, 0.0,
						natural * (1.0 - TOKEN_APPEAR_SCALE) / 2.0)
		if not start.has_area():
			fly.modulate.a = 0.0
	_set_xf(fly, from_xf)
	var travel := FLIGHT_TIME / _group_speed
	var tween := fly.create_tween()
	tween.tween_method(_showcase_in.bind(fly, from_xf, mid_xf), 0.0, 1.0, travel) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if _group_hold > 0.0:
		tween.tween_interval(_group_hold)
	tween.tween_method(_showcase_out.bind(fly, mid_xf, target, land_xf, natural), 0.0, 1.0, travel) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(_land_showcase.bind(entry, id, fly, epoch))


## The card a showcase shows: its destination card's data when that is the
## card, else the card database's (a card no place shows any more).
func _showcase_data(id: String, target: Control) -> Dictionary:
	if id.is_empty():
		return {}
	if target and "card_data" in target:
		return target.card_data
	var template: Dictionary = CardData.get_card_by_id(CardUtils.base_id({"id": id}))
	if template.is_empty():
		return {}
	var data := template.duplicate()
	data["id"] = id
	return data


## Where a showcased card holds: the middle of the board, SHOWCASE_HEIGHT of
## its height tall; `turned` (a strategy card) a quarter turn left, as its
## slot draws it.
func _showcase_xf(natural: Vector2, turned: bool) -> Transform2D:
	var board_rect: Rect2 = (_board as Control).get_global_rect()
	var k := board_rect.size.y * SHOWCASE_HEIGHT / natural.y
	var xf := Transform2D(-PI / 2.0 if turned else 0.0, Vector2(k, k), 0.0, Vector2.ZERO)
	xf.origin = board_rect.get_center() - xf.basis_xform(natural / 2.0)
	return xf


## The portrait card rect (5:7) centred in `rect`, as tall as fits: where a
## flight leaves a pile or an area that is not card-shaped.
static func _card_rect_in(rect: Rect2) -> Rect2:
	if not rect.has_area():
		return rect
	var h := minf(rect.size.y, rect.size.x * 7.0 / 5.0)
	var size := Vector2(h * 5.0 / 7.0, h)
	return Rect2(rect.get_center() - size / 2.0, size)


static func _rect_xf(rect: Rect2, natural: Vector2) -> Transform2D:
	return Transform2D(0.0, rect.size / natural, 0.0, rect.position)


static func _target_xf(target: Control, natural: Vector2) -> Transform2D:
	return target.get_global_transform() * Transform2D(0.0, target.size / natural, 0.0, Vector2.ZERO)


static func _set_xf(fly: Control, xf: Transform2D) -> void:
	fly.position = xf.origin
	fly.rotation = xf.get_rotation()
	fly.scale = xf.get_scale()


func _showcase_in(t: float, fly: Control, from_xf: Transform2D, mid_xf: Transform2D) -> void:
	_set_xf(fly, from_xf.interpolate_with(mid_xf, t))
	if fly.modulate.a < 1.0:
		fly.modulate.a = t


## Fly from the middle to `target` as it is drawn now, or to `land_xf` when
## no card shows there.
func _showcase_out(t: float, fly: Control, mid_xf: Transform2D, target: Control, land_xf: Transform2D,
		natural: Vector2) -> void:
	var to_xf := _target_xf(target, natural) if is_instance_valid(target) else land_xf
	_set_xf(fly, mid_xf.interpolate_with(to_xf, t))


func _land_showcase(entry: Entry, id: String, fly: Control, epoch: int) -> void:
	if epoch != _epoch:
		return
	if fly:
		_flying.erase(fly)
		fly.queue_free()
	var dest := _player_board(LogPlace.side_of(entry.to()))
	if dest:
		dest.land_field_arrival(LogPlace.area_of(entry.to()), LogPlace.index_of(entry.to()), id)
	_landings_left -= 1
	if _landings_left <= 0:
		_play_next(epoch)


func _flip(flip: float, fly: Control, from_xf: Transform2D, target: Control, natural: Vector2) -> void:
	_place(1.0, fly, from_xf, target, natural, flip)


func _land(entry: Entry, target: Control, fly: Control, epoch: int) -> void:
	if epoch != _epoch:
		return
	if fly:
		_flying.erase(fly)
		fly.queue_free()
	var dest := _player_board(LogPlace.side_of(entry.to()))
	if dest and is_instance_valid(target):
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
