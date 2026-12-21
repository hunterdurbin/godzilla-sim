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
## (`PlayerBoard.hold_count` / `claim_hand_arrivals`); the pile it lands on
## leaves it out of its count and top card until it lands
## (`PlayerBoard.hold_arrivals`, the discard pile and the deck). A card
## leaving a hand is stood in for at once where the hand card was
## (`claim_hand_departures`), and flies from there; so is a card leaving
## the field — a zone, a strategy zone, the monster — at its slot
## (`_stand_in_field`; hunterdurbin/godzilla-sim-issue-tracker#245): the
## board's state may already have taken it away. Cards fly face down unless
## they leave a public area; a card this viewer may see flips face up as it lands in a face-up
## hand, or as it leaves for a public pile (a discard) (row 9). Start and
## end points come from each seat's PlayerBoard geometry (row 18).
##
## Showcase (row 4): a play (battle card, Evolve, token, strategy card,
## monster card) flies to the middle of the board, large enough to read,
## holds there `showcase_hold_for` the mode (row 12: the same for every
## seat, bot and replay), then lands in its field place, hidden there until
## it lands (`PlayerBoard.hold_arrivals`, showing the card under it
## meanwhile). A play from a hand leaves
## from its stand-in. A token appears mid-board (it comes from nowhere). A
## resolving ability's card (`CAUSE_ACTIVATE`, from = to) leaves its place
## for the middle and comes back, hidden at its place while away — unless
## its card's own play set the ability off (its <Enter>, a strategy's
## placement text; `CardFlight.KEY_BY_PLAY`): a card's play is showcased
## once, whatever flies in between or however long a prompt takes, so that
## activation plays as no flight (hunterdurbin/godzilla-sim-issue-tracker#239
## row 24, replacing row 20). A strategy card is shown turned, as in its
## slot. The cards of one showcase group play one after another, never on
## top of each other. A card this board's player dropped on its place plays
## its play as no flight here (`play_as_dropped`, row 23).
##
## Field moves (a Move, a monster step, a stack placed under a strategy card;
## hunterdurbin/godzilla-sim-issue-tracker#246): a flight leaving the field
## flies its stack as one card, the top one (`Entry.is_stack`). It stands
## where the stack stood until it takes off (`_stand_in_stack`), and the
## card on top of the destination zone hides until it lands
## (`PlayerBoard.hold_arrivals`, per place: a card of the same id elsewhere,
## a mirror match's other monster, stays shown). The steps of a multi-zone advance are one
## group each: the next step takes the landed card on (`Entry.next`), so the
## monster is drawn once, zone by zone. A flight may land on the other
## seat's board (the victory step into the opponent's zone 8).
##
## Rage cards (GLOSSARY; hunterdurbin/godzilla-sim-issue-tracker#247;
## hunterdurbin/godzilla-sim-issue-tracker#239 row 5)
## fly between a seat's supply and its rage stack as rage-card faces, not
## cards (`_take_off_rage`): onto the stack fading in, each card of a group
## on its own place up the stack; off it fading out. The stack's badge
## counts them as they land or leave, like a pile.
##
## Deck and remaining flights (hunterdurbin/godzilla-sim-issue-tracker#248):
## a card added to a hand, put on or shuffled into a deck, refilling the deck
## from the discard pile or put under a card flies direct. A revealed card
## (CardFlight.KEY_REVEALED) flies face up for every seat; any card turns
## face down as it lands where it is not shown (a deck, a face-down hand).
## A reveal flips the card in place (KIND_FLIP: face down, turned up, held,
## gone; cards revealed together side by side). A shuffle jostles the deck
## (KIND_JOSTLE). A token removed from the game fades out where it stood
## (KIND_VANISH). The discard pile keeps the cards leaving it until each
## takes off (`PlayerBoard.hold_departures`).
##
## Input (row 13): while the queue is busy BoardInputRouter holds the
## game-action intents (`holds`), and `busy_changed` re-derives the board's
## offers (`GameBoard.refresh_actions`, BoardAsks). Looking stays live.
##
## Known limits: the boards are found by seat (`GameBoard.player_boards`;
## hunterdurbin/godzilla-sim-issue-tracker#231). A local
## flight is blanked for the acting seat when the engine emits it, so in
## hotseat a draw emitted just before the turn passes may flip (or not) for
## the previous player.

## The queue started or stopped playing.
signal busy_changed(busy: bool)
## A rage card took off for the stack place `to` (a global rect): where
## each card of a group lands, for the unit tests and verify scenarios.
signal rage_card_launched(to: Rect2)

## Animation kinds. Every cause the engine emits needs one
## (tests/unit/board/test_flight_coverage.gd, row 7).
const KIND_DIRECT := "direct"
const KIND_SHOWCASE := "showcase"
## The card turns face up where it is, and nothing travels (a reveal).
const KIND_FLIP := "flip"
## The deck jostles; no card travels (a shuffle).
const KIND_JOSTLE := "jostle"
## The card fades out where it stood (removed from the game).
const KIND_VANISH := "vanish"
const KIND_BY_CAUSE: Dictionary[String, String] = {
	CardFlight.CAUSE_DRAW: KIND_DIRECT,
	CardFlight.CAUSE_RAGE_DISCARD: KIND_DIRECT,
	CardFlight.CAUSE_INVADE_DISCARD: KIND_DIRECT,
	CardFlight.CAUSE_EFFECT_DISCARD: KIND_DIRECT,
	CardFlight.CAUSE_PLAY_BATTLE: KIND_SHOWCASE,
	CardFlight.CAUSE_PLAY_STRATEGY: KIND_SHOWCASE,
	CardFlight.CAUSE_PLAY_MONSTER: KIND_SHOWCASE,
	CardFlight.CAUSE_ACTIVATE: KIND_SHOWCASE,
	CardFlight.CAUSE_OVERLOAD: KIND_DIRECT,
	CardFlight.CAUSE_CRUSH: KIND_DIRECT,
	CardFlight.CAUSE_DESTROY: KIND_DIRECT,
	CardFlight.CAUSE_STRATEGY_CLEAR: KIND_DIRECT,
	CardFlight.CAUSE_BURST_DISCARD: KIND_DIRECT,
	CardFlight.CAUSE_MOVE: KIND_DIRECT,
	CardFlight.CAUSE_ADVANCE: KIND_DIRECT,
	CardFlight.CAUSE_RETREAT: KIND_DIRECT,
	CardFlight.CAUSE_MONSTER_MOVE: KIND_DIRECT,
	CardFlight.CAUSE_PLACE_UNDER_STRATEGY: KIND_DIRECT,
	CardFlight.CAUSE_RAGE_INCREASE: KIND_DIRECT,
	CardFlight.CAUSE_RAGE_DECREASE: KIND_DIRECT,
	CardFlight.CAUSE_RAGE_RESET: KIND_DIRECT,
	CardFlight.CAUSE_ADD_TO_HAND: KIND_DIRECT,
	CardFlight.CAUSE_DECK_MOVE: KIND_DIRECT,
	CardFlight.CAUSE_SHUFFLE_IN: KIND_DIRECT,
	CardFlight.CAUSE_DECK_REFILL: KIND_DIRECT,
	CardFlight.CAUSE_PLACE_UNDER: KIND_DIRECT,
	CardFlight.CAUSE_ILLEGAL_CARD: KIND_DIRECT,
	CardFlight.CAUSE_DECK_SHUFFLE: KIND_JOSTLE,
	CardFlight.CAUSE_REVEAL: KIND_FLIP,
	CardFlight.CAUSE_REMOVE_FROM_GAME: KIND_VANISH,
}

## The plays a drag may make (`play_as_dropped`).
const PLAY_CAUSES: Array[String] = [
	CardFlight.CAUSE_PLAY_BATTLE, CardFlight.CAUSE_PLAY_STRATEGY, CardFlight.CAUSE_PLAY_MONSTER,
]

## Areas on the field: a card leaving one is stood in for at once
## (`_stand_in_field`, or `_stand_in_stack` for a field move), and leaves or
## lands as a card fitted to its slot (`_card_xf`). A flight from one to
## another (a field move) flies its stack as one card, the top one
## (stacked cards move together, 3.2.4;
## hunterdurbin/godzilla-sim-issue-tracker#246).
const FIELD_AREAS: Array[String] = [
	LogPlace.AREA_ZONE, LogPlace.AREA_STRATEGY, LogPlace.AREA_MONSTER,
]

## Seconds, at speed 1.0.
const FLIGHT_TIME := 0.35
const STAGGER := 0.08
## On a flying card: where the Control it flies to last stood (`_place`),
## for when that Control is freed mid-flight.
const META_LAST_TO := &"flight_last_to"
const FLIP_TIME := 0.08
const FLY_Z := 200
## A card's width over its height (Card.tscn).
const CARD_ASPECT := 150.0 / 210.0
## A showcased card's height, as a fraction of the board's (a strategy
## card's drawn width, turned). The card zoom is the reference look.
const SHOWCASE_HEIGHT := 0.5
## How far a token grows into view mid-board, from this fraction of its size.
const TOKEN_APPEAR_SCALE := 0.6
## A shuffle's jostle, and a vanishing card's fade, in seconds at speed 1.0.
const JOSTLE_TIME := 0.4
const VANISH_TIME := 0.35
## How far a vanishing card shrinks as it fades.
const VANISH_SCALE := 0.7
## Cards one reveal flips at one place sit side by side, each this fraction
## of a card's width from the one before, toward the middle of the board.
const FLIP_SPREAD := 1.05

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
## Replay viewer: where the cards a flight takes out of a hand leave from,
## `(seat: int, card_ids: Array) -> Array[Dictionary]` in the form of
## `PlayerBoard.claim_hand_departures` (the hand panel as the step before
## showed it). Unset on a game board.
var claim_hand_departures: Callable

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
var _table: TableView
## Queued groups, oldest first.
var _groups: Array[Group] = []
## The group playing now, and its entries that have landed (stack flights a
## later one may take on: `_pending_to`).
var _current: Group = null
var _landed: Dictionary[Entry, bool] = {}
var _playing: bool = false
var _flying: Array[Control] = []
var _landings_left: int = 0
## Bumped by `clear`, so callbacks of a cleared flight do nothing.
var _epoch: int = 0
## Per seat, the rage cards flying onto its stack now: the next one lands
## above them (`_take_off_rage`).
var _rage_airborne: Dictionary[int, int] = {}
## The card this board's player just dropped on its place (`play_as_dropped`),
## "" for none.
var _dropped_id: String = ""


## The animation mode in force: the forced one, else the user's setting.
static func mode() -> int:
	return forced_mode if forced_mode >= 0 else GameSettings.animation_speed


## The duration multiplier of `animation_mode` (an unknown mode is Normal).
static func speed_for(animation_mode: int) -> float:
	return SPEED_BY_MODE.get(animation_mode, 1.0)


## The Showcase hold of `animation_mode`, in seconds (an unknown mode is Normal).
static func showcase_hold_for(animation_mode: int) -> float:
	return SHOWCASE_HOLD_BY_MODE.get(animation_mode, 0.7)


## One queued flight and the hand cards it leaves or lands as.
class Entry:
	var flight: Dictionary
	## One per card id: the destination hand card, null until claimed (or
	## for a destination that is not a hand).
	var cards: Array[Control] = []
	## One per card id, for a flight leaving a hand: the card already
	## standing where the hand card was (`_stand_in`), waiting to take off;
	## null when none was found (it leaves from the hand's middle).
	var stand_ins: Array[Control] = []
	## The flight that takes the same stack on from where this one lands
	## (the next step of a multi-zone advance): its flying card waits there
	## as that flight's stand-in instead of landing.
	var next: Entry = null
	## A cross-board flight leaving the monster zone (the victory step into
	## the opponent's zone 8): the monster's own board hides it too.
	var holds_source: bool = false

	func _init(queued: Dictionary) -> void:
		flight = queued
		cards.resize(ids().size())
		stand_ins.resize(ids().size())

	## Whether the cards fly as one stack, a field move (from and to
	## FIELD_AREAS): only the first (top) card is drawn, and the flight
	## lands once.
	## A Showcase (a play from under a strategy card, an activation) is not.
	func is_stack() -> bool:
		return not is_showcase() and FIELD_AREAS.has(LogPlace.area_of(from())) \
				and FIELD_AREAS.has(LogPlace.area_of(to()))

	## The cards drawn in flight: the top card of a stack, else every card;
	## a jostle plays once (the deck, no card).
	func flown() -> int:
		if kind() == KIND_JOSTLE:
			return 1
		return mini(1, ids().size()) if is_stack() else ids().size()

	func ids() -> Array:
		return flight[CardFlight.KEY_CARD_IDS]

	## The destination hand card of card `k`, or null: none claimed, or the
	## card has left the hand and been freed since (a draw still queued when
	## its card is played; hunterdurbin/godzilla-sim-issue-tracker#251).
	## Read it through here, as late as it is used, never bound into a
	## tween: a freed card in a Control-typed argument stops the call (and a
	## stopped `_take_off` or `_land` stalls the queue).
	func card(k: int) -> Control:
		return cards[k] if is_instance_valid(cards[k]) and not cards[k].is_queued_for_deletion() else null

	func from() -> Dictionary:
		return flight[CardFlight.KEY_FROM]

	func to() -> Dictionary:
		return flight[CardFlight.KEY_TO]

	func unclaimed() -> int:
		return cards.count(null)

	func is_showcase() -> bool:
		return kind() == KIND_SHOWCASE

	func kind() -> String:
		return KIND_BY_CAUSE.get(str(flight.get(CardFlight.KEY_CAUSE, "")), "")

	## Both players may see the cards: they fly face up (a reveal, a
	## revealed card's move).
	func is_revealed() -> bool:
		return bool(flight.get(CardFlight.KEY_REVEALED, false))

	## Cards of this flight that have landed.
	var landed: int = 0

	## A resolving ability's card: it leaves its place and comes back.
	func comes_back() -> bool:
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
	_table = BoardModule.find_table(self)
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
	enqueue(CardFlight.for_viewer(flight, _table.acting_seat()))


## Whether flights are queued or playing.
func is_busy() -> bool:
	return _playing or not _groups.is_empty()


## Whether BoardInputRouter holds `intent` while the queue is busy: every
## game-action step and answer. Looking and conceding are never held, nor is
## an advance confirmation (an engine pacing hook, which auto-skip answers too).
func holds(intent: BoardIntent) -> bool:
	return is_busy() and not intent.is_never_refused() \
			and intent.kind != BoardIntent.Kind.CONFIRM_ADVANCE


## Queue flights received from the host, in order.
func enqueue_all(flights: Array[Dictionary]) -> void:
	for flight in flights:
		enqueue(flight)


## This board's player dropped `card_id` on its place (a zone, a strategy
## slot, the monster; BoardInputRouter): the play flight that follows plays
## as no flight, so the card stays where it was dropped
## (hunterdurbin/godzilla-sim-issue-tracker#239 row 23). Only this board
## knows: the other seat and replays still showcase the play. The next play
## from a hand uses the drop up, whichever card it plays (one never sent,
## refused or cancelled is forgotten).
func play_as_dropped(card_id: String) -> void:
	_dropped_id = card_id


## Forget the drop `play_as_dropped` noted: the dropped card went back to
## the hand (a cancelled play), so its later play is showcased.
func forget_drop() -> void:
	_dropped_id = ""


## Queue one flight (already blanked for this board's seat). A cause with no
## animation kind yet, or speed 0, plays nothing.
func enqueue(flight: Dictionary) -> void:
	if _take_dropped_play(flight):
		return
	if speed <= 0.0 or not KIND_BY_CAUSE.has(str(flight.get(CardFlight.KEY_CAUSE, ""))):
		return
	if flight.get(CardFlight.KEY_BY_PLAY, false):
		return # its card's play was showcased already (row 24)
	var entry := Entry.new(flight)
	var src := _player_board(LogPlace.side_of(entry.from()))
	# A card that comes back (an activation) never leaves its place.
	if src and not entry.comes_back():
		var from_area := LogPlace.area_of(entry.from())
		if entry.is_stack():
			_stand_in_stack(entry, src)
		else:
			src.hold_count(from_area, entry.ids().size())
			src.hold_departures(from_area, entry.ids())
		if from_area == LogPlace.AREA_HAND:
			_stand_in(entry, src)
		elif FIELD_AREAS.has(from_area) and not entry.is_stack():
			_stand_in_field(entry, src)
		if from_area == LogPlace.AREA_MONSTER and LogPlace.side_of(entry.from()) != LogPlace.side_of(entry.to()):
			entry.holds_source = true
			src.hold_arrivals(LogPlace.AREA_MONSTER, entry.ids(), false, LogPlace.index_of(entry.from()))
	var dest := _player_board(LogPlace.side_of(entry.to()))
	# An activation's card hides at its place only once it takes off.
	if dest and not entry.comes_back():
		dest.hold_arrivals(LogPlace.area_of(entry.to()), entry.ids(), entry.is_showcase(),
				LogPlace.index_of(entry.to()))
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


## Use up the drop `play_as_dropped` noted on the first play from a hand
## (`flight`, or a later one); true when that play is the dropped card's.
func _take_dropped_play(flight: Dictionary) -> bool:
	if _dropped_id.is_empty() or not PLAY_CAUSES.has(str(flight.get(CardFlight.KEY_CAUSE, ""))) \
			or LogPlace.area_of(flight.get(CardFlight.KEY_FROM, {})) != LogPlace.AREA_HAND:
		return false
	var dropped := _dropped_id
	_dropped_id = ""
	return (flight.get(CardFlight.KEY_CARD_IDS, []) as Array).has(dropped)


## A flight leaving a hand: put a card where each hand card stood, as it
## looked there, so the hand card does not vanish before its flight takes
## off (it may wait behind earlier groups). It flies from there.
func _stand_in(entry: Entry, src: PlayerBoardScript) -> void:
	var departures: Array = claim_hand_departures.call(src.player_id, entry.ids()) \
			if claim_hand_departures.is_valid() else src.claim_hand_departures(entry.ids())
	for k in range(departures.size()):
		var departure: Dictionary = departures[k]
		if departure.is_empty():
			continue
		var fly := _spawn(str(entry.ids()[k]), departure["card_data"], departure["face_down"])
		var size: Vector2 = departure["size"]
		var xf: Transform2D = departure["xf"]
		var at := xf * Transform2D(0.0, size / fly.size, 0.0, Vector2.ZERO)
		_place(0.0, fly, at, at, fly.size)
		entry.stand_ins[k] = fly


## A flight leaving the field: its stack's top card stands where the stack
## stood until it takes off (on a host the board already shows it moved).
## A flight that takes on a stack an earlier queued flight is still taking
## there (the next zone of an advance) gets that flight's card when it lands
## instead (`Entry.next`), so the stack is drawn once.
func _stand_in_stack(entry: Entry, src: PlayerBoardScript) -> void:
	var before := _pending_to(entry.from(), str(entry.ids()[0]))
	if before:
		before.next = entry
		return
	var rect := src.flight_rect(LogPlace.area_of(entry.from()), LogPlace.index_of(entry.from()))
	if not rect.has_area():
		return
	var fly := _spawn(str(entry.ids()[0]), {}, false)
	var at := _card_xf(rect, fly.size)
	_place(0.0, fly, at, at, fly.size)
	entry.stand_ins[0] = fly


## The last queued or playing stack flight of `top_id` landing on `loc` with
## no flight taking it on yet, or null.
func _pending_to(loc: Dictionary, top_id: String) -> Entry:
	var groups: Array[Group] = []
	if _current:
		groups.append(_current)
	groups.append_array(_groups)
	for g in range(groups.size() - 1, -1, -1):
		var entries := groups[g].entries
		for e in range(entries.size() - 1, -1, -1):
			var entry := entries[e]
			if entry.is_stack() and entry.next == null and not _landed.has(entry) \
					and LogPlace.same(entry.to(), loc) and str(entry.ids()[0]) == top_id:
				return entry
	return null


## A flight leaving the field: put a card at its slot for each card, face
## up (the field is public), so the slot still shows it until its flight
## takes off — the state that took it away may apply first, and earlier
## groups may still be playing. The top card (the first id) is drawn on
## top, and a stack whose cards fly as several flights (a redirect: the top
## card to the deck, the rest to the discard pile) keeps its order: a later
## flight's cards are drawn under the ones already standing there. By
## z_index: a top_level card's draw order does not follow move_child.
func _stand_in_field(entry: Entry, src: PlayerBoardScript) -> void:
	var rect := src.flight_rect(LogPlace.area_of(entry.from()), LogPlace.index_of(entry.from()))
	if not rect.has_area():
		return
	var depth := _stand_ins_at(entry.from())
	for k in range(entry.ids().size()):
		var fly := _spawn(str(entry.ids()[k]), {}, false)
		fly.z_index = FLY_Z - depth - k
		var at := _card_xf(rect, fly.size)
		_place(0.0, fly, at, at, fly.size)
		entry.stand_ins[k] = fly


## How many cards of the group playing and the queued ones stand at `from`
## already.
func _stand_ins_at(from: Dictionary) -> int:
	var groups: Array[Group] = []
	if _current:
		groups.append(_current)
	groups.append_array(_groups)
	var count := 0
	for group in groups:
		for queued in group.entries:
			if LogPlace.same(queued.from(), from):
				for fly in queued.stand_ins:
					if is_instance_valid(fly):
						count += 1
	return count


## Where a card of `natural` size sits in a field slot's global `rect`:
## centred, as big as fits, turned -90° in a landscape slot as a strategy
## card is (Slot._fit_card_in_slot).
static func _card_xf(rect: Rect2, natural: Vector2) -> Transform2D:
	if rect.size.x > rect.size.y:
		var s := minf(rect.size.x / natural.y, rect.size.y / natural.x)
		var drawn := Vector2(natural.y, natural.x) * s
		var corner := rect.position + (rect.size - drawn) / 2.0
		return Transform2D(-PI / 2.0, Vector2(s, s), 0.0, corner + Vector2(0.0, drawn.y))
	var scale := minf(rect.size.x / natural.x, rect.size.y / natural.y)
	var size := natural * scale
	return Transform2D(0.0, Vector2(scale, scale), 0.0, rect.position + (rect.size - size) / 2.0)


## A flying card on top of the board, showing `id` (`card_data` when the
## board had it, else looked up), face down when `face_down`.
func _spawn(id: String, card_data: Dictionary, face_down: bool) -> Control:
	var fly: Control = CARD_SCENE.instantiate()
	fly.top_level = true
	# Card.tscn turns about its middle (hover); a flight's transforms place
	# its top-left corner.
	fly.pivot_offset = Vector2.ZERO
	fly.z_index = FLY_Z
	_ignore_mouse(fly)
	_board.add_child(fly)
	var data := card_data if not card_data.is_empty() else StateCodec.id_to_card(id)
	if not data.is_empty():
		fly.set_card_data_dict(data)
	fly.set_face_down(face_down or id.is_empty())
	_flying.append(fly)
	return fly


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
	forget_drop()
	_current = null
	_landed.clear()
	for fly in _flying:
		if is_instance_valid(fly):
			fly.queue_free()
	_flying.clear()
	_landings_left = 0
	_rage_airborne.clear()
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
	_current = group
	_landed.clear()
	_group_speed = speed
	_group_hold = _hold_now()
	# Each card waits for the ones before it, each by its own step: a
	# stagger after a direct card, the whole showcase after a showcased one
	# (showcased cards take turns mid-board).
	var delay := 0.0
	_landings_left = 0
	for entry in group.entries:
		_landings_left += entry.flown()
		var step := 0.0
		if _group_speed > 0.0:
			step = _showcase_time() if entry.is_showcase() else STAGGER / _group_speed
		for k in range(entry.flown()):
			_launch.call_deferred(entry, k, delay, epoch)
			delay += step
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
	match entry.kind():
		KIND_SHOWCASE:
			_take_off_showcase(entry, k, epoch)
			return
		KIND_FLIP:
			_take_off_flip(entry, k, epoch)
			return
		KIND_JOSTLE:
			_take_off_jostle(entry, epoch)
			return
	var from := entry.from()
	var src := _player_board(LogPlace.side_of(from))
	if src and not entry.is_stack():
		src.hold_count(LogPlace.area_of(from), -1)
		src.release_departure(LogPlace.area_of(from), str(entry.ids()[k]))
	if entry.kind() == KIND_VANISH:
		_take_off_vanish(entry, k, epoch)
		return
	if _is_rage(entry):
		_take_off_rage(entry, k, epoch)
		return
	var id := str(entry.ids()[k])
	var target := entry.card(k)
	var fly: Control = entry.stand_ins[k]
	var to: Variant = _landing(entry, target)
	var start := Rect2()
	if fly == null:
		start = src.flight_rect(LogPlace.area_of(from), LogPlace.index_of(from)) if src else Rect2()
		if LogPlace.area_of(from) == LogPlace.AREA_HAND:
			start = _one_card_of(start)
	# Off (also switched on mid-queue): everything still queued lands at once.
	if _group_speed <= 0.0 or to == null or (fly == null and not start.has_area()):
		_land(entry, k, fly, epoch, true)
		return
	var from_xf: Transform2D
	if fly == null:
		var data: Dictionary = target.card_data if target and "card_data" in target else {}
		fly = _spawn(id, data, LogPlace.is_hidden_area(from) and not entry.is_revealed())
		from_xf = Transform2D(0.0, start.size / fly.size, 0.0, start.position)
	else:
		from_xf = Transform2D(fly.rotation, fly.scale, 0.0, fly.position)
	var natural: Vector2 = fly.size
	if to is Rect2:
		var rect: Rect2 = to
		to = _card_xf(rect, natural) if FIELD_AREAS.has(LogPlace.area_of(entry.to())) \
				else Transform2D(0.0, rect.size / natural, 0.0, rect.position)
	_place(0.0, fly, from_xf, to, natural)
	var tween := fly.create_tween()
	var face_down: bool = fly.is_face_down
	# A card that lands face up in a public area (a discard) turns over as
	# it leaves (discards are public:
	# hunterdurbin/godzilla-sim-issue-tracker#239 row 9).
	if face_down and not id.is_empty() and not LogPlace.is_hidden_area(entry.to()):
		_tween_flip(tween, fly, 0.0, from_xf, to, natural)
		face_down = false
	tween.tween_method(_place.bind(fly, from_xf, to, natural), 0.0, 1.0, FLIGHT_TIME / _group_speed) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	# It turns to how it shows where it lands: face up in a face-up hand
	# (your draw), face down in a face-down hand or a deck.
	var lands_face_down := _lands_face_down(entry, target)
	if face_down != lands_face_down and (lands_face_down or not id.is_empty()):
		_tween_flip(tween, fly, 1.0, from_xf, to, natural)
	tween.tween_callback(_land.bind(entry, k, fly, epoch, true))


## Whether a card of `entry` shows face down where it lands: as its hand
## card `target` shows, else face down in a hidden pile (a deck), face up
## elsewhere.
static func _lands_face_down(entry: Entry, target: Control) -> bool:
	if target and "is_face_down" in target:
		return target.is_face_down
	return LogPlace.is_hidden_area(entry.to())


## A reveal (KIND_FLIP): the card turns face up where it is (a hand, a
## deck), held there as long as a Showcase holds, then goes; the cards of
## one place sit side by side toward the board's middle. Nothing travels,
## no count changes.
func _take_off_flip(entry: Entry, k: int, epoch: int) -> void:
	var at := entry.from()
	var pb := _player_board(LogPlace.side_of(at))
	var rect := pb.flight_rect(LogPlace.area_of(at), LogPlace.index_of(at)) if pb else Rect2()
	rect = _one_card_of(rect) if LogPlace.area_of(at) == LogPlace.AREA_HAND else _card_rect_in(rect)
	if _group_speed <= 0.0 or not rect.has_area():
		_land(entry, k, null, epoch)
		return
	var toward := signf((_board as Control).get_global_rect().get_center().x - rect.get_center().x)
	rect.position.x += toward * k * rect.size.x * FLIP_SPREAD
	var fly := _spawn(str(entry.ids()[k]), {}, true)
	var natural: Vector2 = fly.size
	var xf := _rect_xf(rect, natural)
	_place(0.0, fly, xf, xf, natural)
	var tween := fly.create_tween()
	_tween_flip(tween, fly, 0.0, xf, xf, natural)
	tween.tween_interval(maxf(_group_hold, FLIGHT_TIME / _group_speed))
	tween.tween_property(fly, "modulate:a", 0.0, FLIP_TIME / _group_speed)
	tween.tween_callback(_land.bind(entry, k, fly, epoch))


## A shuffle (KIND_JOSTLE): the deck jostles, then the group goes on.
func _take_off_jostle(entry: Entry, epoch: int) -> void:
	var pb := _player_board(LogPlace.side_of(entry.from()))
	var tween: Tween = pb.jostle_deck(JOSTLE_TIME / _group_speed) if pb and _group_speed > 0.0 else null
	if tween == null:
		_land(entry, 0, null, epoch)
		return
	tween.finished.connect(_land.bind(entry, 0, null, epoch))


## A card removed from the game (KIND_VANISH): it fades out and shrinks
## where it stood (its stand-in), going nowhere.
func _take_off_vanish(entry: Entry, k: int, epoch: int) -> void:
	var fly: Control = entry.stand_ins[k]
	if fly == null or _group_speed <= 0.0:
		_land(entry, k, fly, epoch)
		return
	var natural: Vector2 = fly.size
	var from_xf := Transform2D(fly.rotation, fly.scale, 0.0, fly.position)
	var to_xf := from_xf * Transform2D(0.0, Vector2.ONE * VANISH_SCALE, 0.0, natural * (1.0 - VANISH_SCALE) / 2.0)
	var duration := VANISH_TIME / _group_speed
	var tween := fly.create_tween().set_parallel()
	tween.tween_method(_place.bind(fly, from_xf, to_xf, natural), 0.0, 1.0, duration)
	tween.tween_property(fly, "modulate:a", 0.0, duration)
	tween.chain().tween_callback(_land.bind(entry, k, fly, epoch))


static func _is_rage(entry: Entry) -> bool:
	return LogPlace.area_of(entry.to()) == LogPlace.AREA_RAGE \
			or LogPlace.area_of(entry.from()) == LogPlace.AREA_RAGE


## A rage card of `entry` takes off: onto its seat's stack, at the place
## above the cards on it and those already flying there, fading in from the
## supply; or off the top of the stack (its held count already released, so
## the place just above what the stack still shows) to the supply, fading
## out.
func _take_off_rage(entry: Entry, k: int, epoch: int) -> void:
	var onto := LogPlace.area_of(entry.to()) == LogPlace.AREA_RAGE
	var seat := LogPlace.side_of(entry.to() if onto else entry.from())
	var pb := _player_board(seat)
	var places: Array[Rect2] = [Rect2(), Rect2()]
	if pb:
		places = pb.rage_flight_places(onto, _rage_airborne.get(seat, 0))
	if _group_speed <= 0.0 or not places[0].has_area():
		_land(entry, k, null, epoch)
		return
	# Onto the stack: supply → stack, fading in; off it: the reverse.
	var start := places[1] if onto else places[0]
	var end := places[0] if onto else places[1]
	var alpha_from := 0.0 if onto else 1.0
	var airborne_seat := -1
	if onto:
		airborne_seat = seat
		_rage_airborne[seat] = _rage_airborne.get(seat, 0) + 1
		rage_card_launched.emit(places[0])
	var fly := PlayerBoardScript.make_rage_face()
	fly.top_level = true
	fly.z_index = FLY_Z
	fly.size = start.size
	fly.modulate.a = alpha_from
	_board.add_child(fly)
	_flying.append(fly)
	var natural := start.size
	var from_xf := Transform2D(0.0, Vector2.ONE, 0.0, start.position)
	var to_xf := Transform2D(0.0, end.size / natural, 0.0, end.position)
	_place(0.0, fly, from_xf, to_xf, natural)
	var duration := FLIGHT_TIME / _group_speed
	var tween := fly.create_tween().set_parallel()
	tween.tween_method(_place.bind(fly, from_xf, to_xf, natural), 0.0, 1.0, duration) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(fly, "modulate:a", 1.0 - alpha_from, duration)
	tween.chain().tween_callback(_land_rage.bind(entry, k, fly, epoch, airborne_seat))


## A rage card landed (or faded out). `airborne_seat` is the seat whose
## stack it flew onto, one fewer flying there now; -1 for a card that left
## a stack. Then it lands like any card.
func _land_rage(entry: Entry, k: int, fly: Control, epoch: int, airborne_seat: int) -> void:
	if epoch != _epoch:
		return
	if airborne_seat >= 0:
		_rage_airborne[airborne_seat] = maxi(0, _rage_airborne.get(airborne_seat, 0) - 1)
	_land(entry, k, fly, epoch)


## Where a card of `entry` lands: its hand card (`target`, followed as the
## fan settles), or the destination pile's global rect; null when it is not
## shown (the card lands unanimated).
func _landing(entry: Entry, target: Control) -> Variant:
	if _claims_hand(entry):
		if is_instance_valid(target) and target.is_visible_in_tree():
			return target
		return null
	var to := entry.to()
	var dest := _player_board(LogPlace.side_of(to))
	var rect := dest.flight_rect(LogPlace.area_of(to), LogPlace.index_of(to)) if dest else Rect2()
	if rect.has_area():
		return rect
	return null


func _take_off_showcase(entry: Entry, k: int, epoch: int) -> void:
	var from := entry.from()
	var to := entry.to()
	var id := str(entry.ids()[k])
	var src := _player_board(LogPlace.side_of(from))
	var dest := _player_board(LogPlace.side_of(to))
	if src and not entry.comes_back():
		src.hold_count(LogPlace.area_of(from), -1)
		# A play from the discard pile: the pile stops showing it now.
		src.release_departure(LogPlace.area_of(from), id)
	if dest and entry.comes_back():
		dest.hold_arrivals(LogPlace.area_of(to), [id], false, LogPlace.index_of(to))
	var fly: Control = entry.stand_ins[k]
	if _group_speed <= 0.0:
		_land_showcase(entry, id, fly, epoch)
		return
	var target: Control = dest.flight_target(LogPlace.area_of(to), LogPlace.index_of(to)) if dest else null
	var data: Dictionary = dest.field_card(LogPlace.area_of(to), LogPlace.index_of(to)) if dest else {}
	if str(data.get("id", "")) != id:
		target = null # the place holds another card by now (e.g. overloaded later)
		data = StateCodec.id_to_card(id)
	var from_xf: Transform2D
	var appears := false
	if fly:
		from_xf = Transform2D(fly.rotation, fly.scale, 0.0, fly.position)
		if not id.is_empty():
			# The card is revealed as it leaves the hand.
			fly.set_card_data_dict(data)
			fly.set_face_down(false)
	else:
		fly = _spawn(id, data, false)
	var natural: Vector2 = fly.size
	var turned := int(fly.card_data.get("card_type", -1)) == CardEnums.CardType.STRATEGY \
			if "card_data" in fly else false
	var mid_xf := _showcase_xf(natural, turned)
	var land_rect := dest.flight_rect(LogPlace.area_of(to), LogPlace.index_of(to)) if dest else Rect2()
	var land_xf := _card_xf(land_rect, natural) if land_rect.has_area() else mid_xf
	if entry.stand_ins[k] == null:
		var start := Rect2()
		if entry.comes_back() and target:
			from_xf = _target_xf(target, natural)
		else:
			if src:
				start = _card_rect_in(src.flight_rect(LogPlace.area_of(from), LogPlace.index_of(from)))
			appears = not start.has_area()
			# A token comes from nowhere: it grows into view mid-board.
			from_xf = _rect_xf(start, natural) if not appears \
					else mid_xf * Transform2D(0.0, Vector2.ONE * TOKEN_APPEAR_SCALE, 0.0,
							natural * (1.0 - TOKEN_APPEAR_SCALE) / 2.0)
	if appears:
		fly.modulate.a = 0.0
	_place(0.0, fly, from_xf, from_xf, natural)
	var travel := FLIGHT_TIME / _group_speed
	var tween := fly.create_tween()
	tween.tween_method(_showcase_in.bind(fly, from_xf, mid_xf, natural), 0.0, 1.0, travel) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if _group_hold > 0.0:
		tween.tween_interval(_group_hold)
	tween.tween_method(_showcase_out.bind(fly, mid_xf, target, land_xf, natural), 0.0, 1.0, travel) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(_land_showcase.bind(entry, id, fly, epoch))


## Where a showcased card holds: the middle of the board, SHOWCASE_HEIGHT of
## its height tall; `turned` (a strategy card) a quarter turn left, as its
## slot draws it.
func _showcase_xf(natural: Vector2, turned: bool) -> Transform2D:
	var board_rect: Rect2 = (_board as Control).get_global_rect()
	return _centred_xf(board_rect.get_center(), board_rect.size.y * SHOWCASE_HEIGHT / natural.y,
			natural, turned)


static func _centred_xf(centre: Vector2, grow: float, natural: Vector2, turned: bool) -> Transform2D:
	var xf := Transform2D(-PI / 2.0 if turned else 0.0, Vector2(grow, grow), 0.0, Vector2.ZERO)
	xf.origin = centre - xf.basis_xform(natural / 2.0)
	return xf


## The portrait card rect centred in `rect`, as tall as fits: where a
## flight leaves or lands on a pile or an area that is not card-shaped.
static func _card_rect_in(rect: Rect2) -> Rect2:
	if not rect.has_area():
		return rect
	var h := minf(rect.size.y, rect.size.x / CARD_ASPECT)
	var size := Vector2(h * CARD_ASPECT, h)
	return Rect2(rect.get_center() - size / 2.0, size)


static func _rect_xf(rect: Rect2, natural: Vector2) -> Transform2D:
	return Transform2D(0.0, rect.size / natural, 0.0, rect.position)


static func _target_xf(target: Control, natural: Vector2) -> Transform2D:
	return target.get_global_transform() * Transform2D(0.0, target.size / natural, 0.0, Vector2.ZERO)


func _showcase_in(t: float, fly: Control, from_xf: Transform2D, mid_xf: Transform2D, natural: Vector2) -> void:
	_place(t, fly, from_xf, mid_xf, natural)
	if fly.modulate.a < 1.0:
		fly.modulate.a = t


## Fly from the middle to `target` as it is drawn now, or to `land_xf` when
## no card shows there. `target` is a Variant: the slot card bound at take-off
## may be freed before the tween ends (as `Entry.card`).
func _showcase_out(t: float, fly: Control, mid_xf: Transform2D, target: Variant, land_xf: Transform2D,
		natural: Vector2) -> void:
	# Freed on the way down: on to where it last stood (`_place`), no jump.
	var to: Variant = target if is_instance_valid(target) or fly.has_meta(META_LAST_TO) else land_xf
	_place(t, fly, mid_xf, to, natural)


func _land_showcase(entry: Entry, id: String, fly: Control, epoch: int) -> void:
	if epoch != _epoch:
		return
	entry.landed += 1
	if fly:
		_flying.erase(fly)
		fly.queue_free()
	var dest := _player_board(LogPlace.side_of(entry.to()))
	if dest:
		dest.land_arrival(LogPlace.area_of(entry.to()), id, LogPlace.index_of(entry.to()))
	_landings_left -= 1
	if _landings_left <= 0:
		_play_next(epoch)


## A card-sized rect in the middle of a hand's bounds: where a hand card the
## board could not find leaves from.
static func _one_card_of(hand: Rect2) -> Rect2:
	if not hand.has_area():
		return hand
	var size := Vector2(hand.size.y * CARD_ASPECT, hand.size.y)
	return Rect2(hand.get_center() - size / 2.0, size)


## Turn `fly` over at `t` of its way: squeeze it shut, show its other side,
## open it again.
func _tween_flip(tween: Tween, fly: Control, t: float, from_xf: Transform2D, to: Variant,
		natural: Vector2) -> void:
	tween.tween_method(_flip.bind(fly, t, from_xf, to, natural), 1.0, 0.0, FLIP_TIME / _group_speed)
	tween.tween_callback(fly.set_face_down.bind(not fly.is_face_down))
	tween.tween_method(_flip.bind(fly, t, from_xf, to, natural), 0.0, 1.0, FLIP_TIME / _group_speed)


## Put `fly` at `t` of the way from `from_xf` to `to`: a Transform2D, or a
## Control drawn where it is now (the hand fan may still be settling) —
## squeezed to `flip` of its width about its middle (a flip turning it
## over). A Control freed mid-flight (its card left the hand;
## hunterdurbin/godzilla-sim-issue-tracker#251) is flown to where it last
## stood.
func _place(t: float, fly: Control, from_xf: Transform2D, to: Variant, natural: Vector2,
		flip: float = 1.0) -> void:
	var to_xf: Transform2D
	if to is Transform2D:
		to_xf = to
	elif is_instance_valid(to) and to is Control:
		var target: Control = to
		to_xf = target.get_global_transform() * Transform2D(0.0, target.size / natural, 0.0, Vector2.ZERO)
		fly.set_meta(META_LAST_TO, to_xf)
	elif fly.has_meta(META_LAST_TO):
		to_xf = fly.get_meta(META_LAST_TO)
	else:
		return
	var xf := from_xf.interpolate_with(to_xf, t)
	if flip < 1.0:
		xf = xf * Transform2D(0.0, Vector2(maxf(flip, 0.001), 1.0), 0.0,
				Vector2(natural.x * (1.0 - flip) / 2.0, 0.0))
	fly.position = xf.origin
	fly.rotation = xf.get_rotation()
	fly.scale = xf.get_scale()


func _flip(flip: float, fly: Control, t: float, from_xf: Transform2D, to: Variant, natural: Vector2) -> void:
	_place(t, fly, from_xf, to, natural, flip)


## Card `k` of `entry` lands; `to_hand_card`: it flew to its destination
## hand card, which shows now if it is still there (read at landing: it may
## have been freed mid-flight; #251).
func _land(entry: Entry, k: int, fly: Control, epoch: int, to_hand_card: bool = false) -> void:
	if epoch != _epoch:
		return
	var target := entry.card(k) if to_hand_card else null
	_landed[entry] = true
	if fly and entry.next and entry.next.stand_ins[0] == null:
		entry.next.stand_ins[0] = fly # it takes the stack on from here
		fly.remove_meta(META_LAST_TO) # that flight's target is not this one's
	elif fly:
		_flying.erase(fly)
		fly.queue_free()
	var dest := _player_board(LogPlace.side_of(entry.to()))
	var src := _player_board(LogPlace.side_of(entry.from())) if entry.holds_source else null
	var landing: Array = entry.ids() if entry.is_stack() else entry.ids().slice(k, k + 1)
	for id: Variant in landing:
		if dest:
			dest.land_arrival(LogPlace.area_of(entry.to()), str(id), LogPlace.index_of(entry.to()))
		if src:
			src.land_arrival(LogPlace.AREA_MONSTER, str(id), LogPlace.index_of(entry.from()))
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
	var boards: Variant = _board.get("player_boards")
	if not boards is Array:
		return out
	for pb: Variant in boards:
		if pb is PlayerBoardScript:
			out.append(pb)
	return out


func _player_board(side: int) -> PlayerBoardScript:
	for pb in _player_boards():
		if pb.player_id == side:
			return pb
	return null
