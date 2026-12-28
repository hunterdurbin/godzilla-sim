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
## Places (docs/architecture/maintainability-patterns.md § T4,
## hunterdurbin/godzilla-sim-issue-tracker#265): the queue reaches each end
## of a flight only through its FlightPlace (`places`: a location → its
## place), which it holds in the frame the flight is queued
## (`FlightPlace.hold`), takes each card off (`LeavingHold.take_off`) and
## lands it on (`ArrivingHold.land`), reading where it stands from the
## holds' `pose`s; `clear` resets every board's places and every other
## place it used. The queue keeps the
## choreography; each place keeps its holds and counts. On a game board the
## places are each seat's `PlayerBoard.flight_place` (the hand's HandPlace,
## the piles' PilePlaces, the zones' and strategy zones' FieldPlaces, the
## monster's MonsterPlace and the monster deck's MonsterDeckPlace).
##
## Playing: flights of one engine operation (`CardFlight.KEY_GROUP`) fly
## together, each card `STAGGER` after the one before; groups play one
## after another. A card in flight is hidden at its destination, and the
## pile it leaves keeps counting it until it takes off; the pile it lands on
## leaves it out of its count and top card until it lands (the discard pile
## and the deck). A card leaving a hand is stood in for at once where the
## hand card was, by its place (HandPlace, which hands the stand-in over at
## `take_off`), and flies from there; so is a card leaving the field at its
## slot (hunterdurbin/godzilla-sim-issue-tracker#245) by its FieldPlace (a
## zone's, a strategy zone's, the monster's MonsterPlace): the board's state
## may already have taken it away. Cards fly face down unless
## they leave a public area; a card this viewer may see flips face up as it lands in a face-up
## hand, or as it leaves for a public pile (a discard) (row 9). Start and
## end points come from each seat's PlayerBoard geometry (row 18).
##
## Showcase (row 4): a play (battle card, Evolve, token, strategy card,
## monster card) flies to the middle of the board, large enough to read,
## holds there `showcase_hold_for` the mode (row 12: the same for every
## seat, bot and replay), then lands in its field place, hidden there until
## it lands (its place's arriving hold, showing the card under it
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
## where the stack stood until it takes off (its place's stand-in), and the
## card on top of the destination zone hides until it lands
## (its place's arriving hold, per place: a card of the same id elsewhere,
## a mirror match's other monster, stays shown). The steps of a multi-zone advance are one
## group each: the next step takes the landed card on (`Entry.next`; its
## leaving leg is `FlightLeg.taken_on`, so its place stands nothing in), so
## the monster is drawn once, zone by zone. A flight may land on the other
## seat's board (the victory step into the opponent's zone 8): its leaving
## place hears each landing too (`LeavingHold.landed`; the monster's hides
## it at its own place until then).
##
## Rage cards (GLOSSARY; hunterdurbin/godzilla-sim-issue-tracker#247;
## hunterdurbin/godzilla-sim-issue-tracker#239 row 5)
## fly between a seat's supply and its rage stack as rage-card faces, not
## cards (`_take_off_rage`): onto the stack fading in, each card of a group
## on its own place up the stack; off it fading out. The places (RagePlace,
## RageSupplyPlace) pose each end and stand each face in; the stack's badge
## counts them as they land or leave, like a pile.
##
## Deck and remaining flights (hunterdurbin/godzilla-sim-issue-tracker#248):
## a card added to a hand, put on or shuffled into a deck, refilling the deck
## from the discard pile or put under a card flies direct. A revealed card
## (CardFlight.KEY_REVEALED) flies face up for every seat; any card turns
## face down as it lands where it is not shown (a deck, a face-down hand).
## A reveal flips the card in place (KIND_FLIP: face down, turned up, held,
## gone; cards revealed together side by side). A shuffle jostles the deck
## (KIND_JOSTLE: the deck's own in-place motion, its pose's `animate`). A
## token removed from the game fades out where it stood (KIND_VANISH). The
## discard pile keeps the cards leaving it until each takes off.
##
## Input (row 13, as amended by hunterdurbin/godzilla-sim-issue-tracker#338):
## a person's game action is never held; the queue catches up instead. Every
## tween it plays (`_tween`: the flights, the stagger delays, a shuffle's
## jostle) runs at the user's speed (the group's `_group_speed`) times a
## live catch-up factor (`catch_up_factor`, set on every running tween's
## `speed_scale` whenever it changes: a group queued or started, `catch_up`,
## the drain): by
## the backlog (`backlog_factor`: the groups waiting behind the one playing;
## none waiting = 1), and at CATCH_UP_FACTOR from the moment a person acts
## while busy (`catch_up`, BoardInputRouter) until the queue drains — a
## Showcase's hold is cut short with the rest. The group playing with
## nothing waiting behind it plays at the user's speed, so the last card
## still visibly lands. A bot still waits for a Quiet board (#256: the
## PresentationGate watches `busy_changed`), and a step a player's setting
## confirms for this queue to drain (AutoSteps;
## hunterdurbin/godzilla-sim-issue-tracker#432).
##
## Layout (hunterdurbin/godzilla-sim-issue-tracker#335): the board may be
## laid out again while flights wait (an All Together turn change resizes
## the row's boards, a window resize reflows every board); the layout never
## waits for the queue. While busy, each frame every place used re-poses
## the stand-ins still waiting to take off (`FlightPlace.follow_layout`),
## and a card in flight is aimed at its ends as they stand now (`Aim`: each
## end's place pose read every frame it moves — a direct flight, a reveal's
## hold, a vanish, a rage face, a Showcase's start, middle and landing),
## as is a landed card parked for the next step of an advance (`_parked`).
## A frame after the queue drains, any flight card left under the stage
## (FLIGHT_CARD_GROUP) is loose: it is freed with a warning
## (`_sweep_loose`), so a place that forgets a stand-in never leaves a card
## hanging on the board.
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
## The Quiet board's safety net freed a loose flight card (`_sweep_loose`):
## `origin` says what made it (`note_origin`). For the unit tests and verify
## scenarios; a warning says the same.
signal loose_card_freed(origin: String)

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

## Seconds, at speed 1.0.
const FLIGHT_TIME := 0.35
const STAGGER := 0.08
## On a flying card: where the Control it flies to last stood (`_place`),
## for when that Control is freed mid-flight.
const META_LAST_TO := &"flight_last_to"
const FLIP_TIME := 0.08
## The group every card drawn for a flight is in (`make_card`, the rage
## places' faces): what the Quiet board's safety net looks for
## (`_sweep_loose`).
const FLIGHT_CARD_GROUP := &"flight_card"
## On a stand-in: what made it (`note_origin`), for the safety net's warning.
const META_ORIGIN := &"flight_origin"
## A card's size (Card.tscn), and its width over its height.
const CARD_SIZE := Vector2(150.0, 210.0)
const CARD_ASPECT := CARD_SIZE.x / CARD_SIZE.y
## A showcased card's height, as a fraction of the board's (a strategy
## card's drawn width, turned). The card zoom is the reference look.
const SHOWCASE_HEIGHT := 0.5
## How far a token grows into view mid-board, from this fraction of its size.
const TOKEN_APPEAR_SCALE := 0.6
## A shuffle's jostle, and a vanishing card's fade, in seconds at speed 1.0.
const JOSTLE_TIME := 0.4
const VANISH_TIME := 0.35
## Catching up (hunterdurbin/godzilla-sim-issue-tracker#338): the factor on
## the user's speed grows by BACKLOG_STEP per group waiting behind the one
## playing (`backlog_factor`: 1, 1.5, 2, … ), up to CATCH_UP_FACTOR, the
## top speed a person's action jumps the queue to (`catch_up`).
const BACKLOG_STEP := 0.5
const CATCH_UP_FACTOR := 4.0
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

## Where each end of a flight is: `(location: Dictionary) -> FlightPlace`
## (LogPlace location; null for none, e.g. a token's `from`). Injected by
## the replay viewer (its hand panels; it has no GameSession and feeds
## `enqueue` itself) and the tests; unset, `_ready` resolves each seat's
## `PlayerBoard.flight_place`.
var places: Callable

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
## Every place `places` gave since the last `clear`, which resets them.
var _places_used: Dictionary[FlightPlace, bool] = {}
## Cards landed and parked as the next flight's stand-in (a multi-zone
## advance's hand-off, `Entry.next`), each with where it stands: they follow
## their place until that flight takes off (`_process`).
var _parked: Dictionary[Control, Aim] = {}
## Whether a person acted while busy (`catch_up`): the queue plays at top
## speed until it drains.
var _catching_up: bool = false
## The catch-up factor every running tween plays at now (`_retime`).
var _factor: float = 1.0
## The tweens the queue started (flights and the stagger delays), whose
## `speed_scale` follows `_factor`.
var _tweens: Array[Tween] = []
## Whether the Quiet board's safety net is due next frame (`_sweep_loose`).
var _sweep_pending: bool = false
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


## The catch-up factor for `groups_waiting` groups queued behind the one
## playing: 1 with none, BACKLOG_STEP more per group, at most CATCH_UP_FACTOR
## (hunterdurbin/godzilla-sim-issue-tracker#338).
static func backlog_factor(groups_waiting: int) -> float:
	return minf(1.0 + BACKLOG_STEP * maxi(groups_waiting, 0), CATCH_UP_FACTOR)


## One queued flight and its places' holds on both ends (§ T4's Trip).
class Entry:
	var flight: Dictionary
	## The place it leaves holding it (null: no place, e.g. a token).
	var leaving: LeavingHold = null
	## The place it lands on holding it (null: no place).
	var arriving: ArrivingHold = null
	## One per card id, for a flight leaving a hand: the card already
	## standing where the hand card was (`_stand_in`), waiting to take off;
	## null when none was found (it leaves from the hand's middle).
	var stand_ins: Array[Control] = []
	## The flight that takes the same stack on from where this one lands
	## (the next step of a multi-zone advance): its flying card waits there
	## as that flight's stand-in instead of landing.
	var next: Entry = null

	## The flight read as a record: FlightLeg's accessors are the one
	## reading of a flight's keys (its location and end go unused here).
	var _record: FlightLeg

	func _init(queued: Dictionary) -> void:
		flight = queued
		_record = FlightLeg.new(queued, {}, true, "", false)
		stand_ins.resize(ids().size())

	## Whether the cards fly as one stack, a field move (from and to
	## field areas, `is_field_area`): only the first (top) card is drawn,
	## and the flight lands once.
	## A Showcase (a play from under a strategy card, an activation) is not.
	func is_stack() -> bool:
		return not is_showcase() and FlightQueue.is_field_area(LogPlace.area_of(from())) \
				and FlightQueue.is_field_area(LogPlace.area_of(to()))

	## The cards drawn in flight: the top card of a stack, else every card;
	## a jostle plays once (the deck, no card).
	func flown() -> int:
		if kind() == KIND_JOSTLE:
			return 1
		return mini(1, ids().size()) if is_stack() else ids().size()

	func ids() -> Array:
		return _record.ids()

	func from() -> Dictionary:
		return _record.from()

	func to() -> Dictionary:
		return _record.to()

	## End `at` of this flight, as its place is told it (`FlightPlace.hold`),
	## its stand-ins drawn under `stage`.
	func leg(at: Dictionary, leaving_end: bool, stage: Node) -> FlightLeg:
		return FlightLeg.new(flight, at, leaving_end, kind(), is_stack(), stage)

	func is_showcase() -> bool:
		return kind() == KIND_SHOWCASE

	func kind() -> String:
		return KIND_BY_CAUSE.get(_record.cause(), "")

	## Both players may see the cards: they fly face up (a reveal, a
	## revealed card's move).
	func is_revealed() -> bool:
		return bool(flight.get(CardFlight.KEY_REVEALED, false))

	## Cards of this flight that have landed.
	var landed: int = 0

	## A resolving ability's card: it leaves its place and comes back.
	func comes_back() -> bool:
		return _record.comes_back()


## The flights of one engine operation (CardFlight.KEY_GROUP): they fly
## together.
class Group:
	var id: int
	var entries: Array[Entry] = []

	func _init(group_id: int) -> void:
		id = group_id


## Where a flying card is aimed, read every frame it moves
## (hunterdurbin/godzilla-sim-issue-tracker#335): the board may be laid out
## again mid-flight (an All Together turn change), so each end of a flight
## follows its place rather than the transform it had at take-off. `xf()`
## is the global transform now; when the place no longer answers (not
## shown), the last one.
class Aim:
	extends RefCounted

	## `func() -> Variant`: a Transform2D, or null for "as last read".
	var _read: Callable
	var _last: Transform2D

	func _init(read: Callable, start: Transform2D) -> void:
		_read = read
		_last = start

	func xf() -> Transform2D:
		var now: Variant = _read.call()
		if now is Transform2D:
			_last = now
		return _last

	## Always `at`.
	static func fixed(at: Transform2D) -> Aim:
		return Aim.new(func() -> Variant: return null, at)

	## `start` moved as card `k`'s pose at `hold` has moved since: `start`
	## relative to the pose's card transform (for a card of `natural` size)
	## when made, kept relative to it as it moves and grows. Starts at the
	## pose itself for `start` = its card transform. A pose not shown when
	## made gives a fixed aim. The aim keeps `hold` (a parked card's outlives
	## its flight's entry).
	static func following(hold: FlightHold, k: int, natural: Vector2, start: Transform2D) -> Aim:
		var first: FlightPose = hold.pose(k)
		if not first.shown:
			return Aim.fixed(start)
		var rel := first.card_xf(natural).affine_inverse() * start
		return Aim.new(func() -> Variant:
			var now: FlightPose = hold.pose(k)
			if not now.shown:
				return null
			return now.card_xf(natural) * rel, start)


func _ready() -> void:
	_board = get_parent()
	# On while busy: the waiting stand-ins follow their places.
	set_process(is_busy())
	var injected := places.is_valid()
	if not injected:
		places = _board_place
	_session = _board.get_node_or_null("GameSession") as GameSession
	if _session == null:
		if injected:
			return # the replay viewer feeds `enqueue` itself
		push_error("[FlightQueue] No GameSession sibling — flights will not play.")
		return
	_sync = BoardModule.find_multiplayer_sync(self)
	_table = BoardModule.find_table(self)
	_session.session_started.connect(_bind)
	# A rematch, on every peer (hunterdurbin/godzilla-sim-issue-tracker#298):
	# a client's session_started fires once, so only match_reset clears it.
	_session.match_reset.connect(_on_match_reset)


## A rematch: drop the finished match's flights.
func _on_match_reset() -> void:
	clear()


## The match's start: a host or solo board takes the engine's flights. Clears
## nothing — match_reset does, once per rematch on every peer; and a client's
## first broadcast plays its flights like any other broadcast (they are
## queued just before mark_client_started runs).
func _bind() -> void:
	var tm: TurnManager = _session.turn_manager
	if tm == null:
		return # Client peer: flights arrive with the state broadcasts
	if not tm.events.card_flight.is_connected(_on_engine_flight):
		tm.events.card_flight.connect(_on_engine_flight)


func _on_engine_flight(flight: Dictionary) -> void:
	if _sync and _sync.is_multiplayer_match and _sync.net.is_host():
		_sync.queue_flight(flight)
	enqueue(CardFlight.for_viewer(flight, _table.acting_seat()))


## While busy, every frame: each place used re-poses the stand-ins still
## waiting to take off where it stands now (`FlightPlace.follow_layout`; an
## All Together turn change, a window resize;
## hunterdurbin/godzilla-sim-issue-tracker#335).
func _process(_delta: float) -> void:
	for place: FlightPlace in _places_used:
		place.follow_layout()
	# A key may be freed (a clear): read it only after is_instance_valid.
	for key: Variant in _parked.keys():
		if not is_instance_valid(key):
			_parked.erase(key)
		elif not (key as Control).is_queued_for_deletion():
			put_card(key as Control, _parked[key].xf())


## Whether flights are queued or playing.
func is_busy() -> bool:
	return _playing or not _groups.is_empty()


## A person acted while flights play (BoardInputRouter, on each game-action
## commit; hunterdurbin/godzilla-sim-issue-tracker#338 Q179): everything
## queued plays at CATCH_UP_FACTOR until the queue drains, the group playing
## included, but the last one (nothing waiting behind it) plays at the
## user's speed. Nothing when idle.
func catch_up() -> void:
	if not is_busy():
		return
	_catching_up = true
	_retime()


## The factor on the user's speed the queue plays at now: CATCH_UP_FACTOR
## while catching up with groups still waiting, else by the backlog
## (`backlog_factor`).
func catch_up_factor() -> float:
	if _catching_up and waiting() > 0:
		return CATCH_UP_FACTOR
	return backlog_factor(waiting())


## How many flight groups wait behind the one playing (or, before the first
## starts, are queued).
func waiting() -> int:
	return _groups.size()


## Set every running tween to the catch-up factor now (`catch_up_factor`).
func _retime() -> void:
	var factor := catch_up_factor()
	if is_equal_approx(factor, _factor):
		return
	_factor = factor
	var running: Array[Tween] = []
	for tween: Tween in _tweens:
		if tween.is_valid():
			tween.set_speed_scale(factor)
			running.append(tween)
	_tweens = running


## A tween on `node` that plays at the catch-up factor and follows it.
func _tween(node: Node) -> Tween:
	var tween := node.create_tween()
	tween.set_speed_scale(_factor)
	if _tweens.size() > 64:
		_tweens = _tweens.filter(func(t: Tween) -> bool: return t.is_valid())
	_tweens.append(tween)
	return tween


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
	var taken_on := _take_on(entry)
	# A card that comes back (an activation, a reveal) never leaves its
	# place: its places hold nothing (an activation's card hides at its
	# place only once it takes off).
	entry.leaving = _hold(entry, entry.from(), true, taken_on) as LeavingHold
	entry.arriving = _hold(entry, entry.to(), false) as ArrivingHold
	var group_id := int(flight.get(CardFlight.KEY_GROUP, -1))
	if _groups.is_empty() or _groups.back().id != group_id or group_id < 0:
		_groups.append(Group.new(group_id))
	_groups.back().entries.append(entry)
	_retime()
	if not _playing:
		_playing = true
		set_process(true)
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


## The place at `at` holding end `at` of `entry` (`FlightPlace.hold`), or
## null when no place is there; `taken_on`, its leg's (`FlightLeg.taken_on`).
func _hold(entry: Entry, at: Dictionary, leaving_end: bool, taken_on: bool = false) -> FlightHold:
	var place := _place_at(at)
	if place == null:
		return null
	var leg := entry.leg(at, leaving_end, _board)
	leg.taken_on = taken_on
	leg.is_viewers_side = place.is_viewers_side()
	return place.hold(leg)


## The place at location `loc` (`places`), noted for `clear`; null for none.
func _place_at(loc: Dictionary) -> FlightPlace:
	if not places.is_valid():
		return null
	var place: FlightPlace = places.call(loc)
	if place:
		_places_used[place] = true
	return place


## The default `places`: seat `loc.side`'s PlayerBoard place.
func _board_place(loc: Dictionary) -> FlightPlace:
	var pb := _player_board(LogPlace.side_of(loc))
	return pb.flight_place(LogPlace.area_of(loc), LogPlace.index_of(loc)) if pb else null


## A field move that takes on a stack an earlier queued flight is still
## taking to where this one leaves (the next zone of an advance): that
## flight's card, when it lands, flies on as this one's (`Entry.next`), so
## the stack is drawn once. True when it does: its places stand nothing in
## (`FlightLeg.taken_on`).
func _take_on(entry: Entry) -> bool:
	if not entry.is_stack():
		return false
	var before := _pending_to(entry.from(), str(entry.ids()[0]))
	if before == null:
		return false
	before.next = entry
	return true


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


## A flying card on top of the board, showing `id` (`card_data` when the
## board had it, else looked up), face down when `face_down`; the viewer's
## card when `is_viewers` (`make_card`; `_is_viewers_entry`).
func _spawn(id: String, card_data: Dictionary, face_down: bool, is_viewers: bool) -> Control:
	var fly := make_card(_board, id, card_data, face_down, is_viewers)
	fly.z_index = BoardZ.FLIGHT
	fly.set_meta(META_ORIGIN, "a flying card id=%s" % id)
	_flying.append(fly)
	return fly


## A card drawn on top of `stage` (the queue's board) for a flight: what the
## queue flies, and what a place stands in for a card it holds
## (`LeavingHold.take_off` hands it over). It is drawn as a waiting card
## (BoardZ.FLIGHT_STAND_IN) and lifted as it takes off (BoardZ.FLIGHT, or
## BoardZ.SHOWCASE): a top_level card's tie goes to the later one, so the
## layer, not the order cards are made in, keeps a card on its way over the
## cards still waiting (hunterdurbin/godzilla-sim-issue-tracker#255).
## Shows `id` (`card_data` when the place had it, else looked up), face
## down when `face_down` or the id is hidden; it ignores the mouse. `is_viewers` is its `Card.is_viewers_card`:
## whether the place it flies for is on the viewer's side
## (`FlightPlace.is_viewers_side`), so custom card-back mode 1 shows the
## custom back only on the viewer's cards
## (hunterdurbin/godzilla-sim-issue-tracker#302).
static func make_card(stage: Node, id: String, card_data: Dictionary, face_down: bool,
		is_viewers: bool) -> Control:
	var fly: Control = CARD_SCENE.instantiate()
	fly.is_viewers_card = is_viewers
	fly.top_level = true
	# Card.tscn turns about its middle (hover); a flight's transforms place
	# its top-left corner.
	fly.pivot_offset = Vector2.ZERO
	fly.z_index = BoardZ.FLIGHT_STAND_IN
	fly.add_to_group(FLIGHT_CARD_GROUP)
	_ignore_mouse(fly)
	stage.add_child(fly)
	var data := card_data if not card_data.is_empty() else StateCodec.id_to_card(id)
	if not data.is_empty():
		fly.set_card_data_dict(data)
	fly.set_face_down(face_down or id.is_empty())
	return fly


## A place's stand-in for a card it holds (`LeavingHold.take_off` hands it
## over) of leaving end `leg`: `make_card` under the leg's stage, the
## viewer's card when its place is on the viewer's side
## (`FlightLeg.is_viewers_side`), standing where `pose` says, scaled to its
## size. The caller checks the leg has a stage.
static func stand_in(leg: FlightLeg, id: String, card_data: Dictionary, face_down: bool,
		pose: FlightPose) -> Control:
	var fly := make_card(leg.stage, id, card_data, face_down, leg.is_viewers_side)
	put_card(fly, pose.card_xf(fly.size))
	note_origin(fly, leg)
	return fly


## Note on stand-in `card` the leg it stands in for (its cause, area,
## index and seat): what the Quiet board's safety net says of it if it is
## left behind (`_sweep_loose`).
static func note_origin(card: Control, leg: FlightLeg) -> void:
	card.set_meta(META_ORIGIN, "a stand-in cause=%s area=%s index=%d side=%d ids=%s" % [
			leg.cause(), leg.area(), leg.index(), leg.side(), leg.ids()])


## Put `fly`, a top_level card, at global transform `xf` (its top-left
## corner, turn and scale).
static func put_card(fly: Control, xf: Transform2D) -> void:
	fly.position = xf.origin
	fly.rotation = xf.get_rotation()
	fly.scale = xf.get_scale()


## Card `k` of `entry` takes off its leaving place (`LeavingHold.take_off`).
## A stand-in the place hands over is the queue's from now on; a leg taken
## on (`FlightLeg.taken_on`) has its card handed on by the flight before it
## (`Entry.next`), and its place hands nothing over (one that does breaks
## the place contract: its stand-in is freed). At speed Off (switched to
## mid-queue) the card lands with no flight and no pose asked: its leg loses
## its stage first, so the place stands nothing in (`FlightLeg.stage`).
func _take_off_place(entry: Entry, k: int) -> void:
	if entry.leaving == null:
		return
	if _group_speed <= 0.0:
		entry.leaving.leg.stage = null
	var handed := entry.leaving.take_off(k)
	if handed == null:
		return
	if entry.stand_ins[k] != null:
		push_error("FlightQueue: a place handed over a stand-in for a card already handed on")
		handed.queue_free()
		return
	entry.stand_ins[k] = handed
	_flying.append(handed)


## Drop everything queued or flying, show every held card and count
## (a rematch: GameSession.match_reset; the replay viewer, before each
## snapshot; the board going away).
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
	_parked.clear()
	_landings_left = 0
	for tween: Tween in _tweens:
		if tween.is_valid():
			tween.kill()
	_tweens.clear()
	_catching_up = false
	_factor = 1.0
	# Every board resets, touched or not (as before the seam), then every
	# other place used (the replay viewer's hand panels, the tests' fakes).
	for pb in _player_boards():
		pb.reset_flight_places()
	for place: FlightPlace in _places_used:
		place.reset()
	_places_used.clear()
	set_process(false)
	if _playing:
		_playing = false
		busy_changed.emit(false)


func _play_next(epoch: int) -> void:
	if epoch != _epoch:
		return
	if _groups.is_empty():
		_playing = false
		_catching_up = false
		_retime()
		set_process(false)
		busy_changed.emit(false)
		# The safety net, a frame on (frees and dying cards settle first).
		if is_inside_tree() and not _sweep_pending:
			_sweep_pending = true
			get_tree().process_frame.connect(_sweep_loose.bind(epoch), CONNECT_ONE_SHOT)
		return
	var group: Group = _groups.pop_front()
	_current = group
	_retime()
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
		# A tween, not a timer: the stagger keeps pace with the catch-up.
		var wait := _tween(self)
		wait.tween_interval(delay)
		wait.tween_callback(_take_off.bind(entry, k, epoch))
	else:
		_take_off(entry, k, epoch)


func _take_off(entry: Entry, k: int, epoch: int) -> void:
	if epoch != _epoch:
		return
	if k < entry.stand_ins.size() and entry.stand_ins[k] != null:
		_parked.erase(entry.stand_ins[k]) # the hand-off flies on from here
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
	_take_off_place(entry, k)
	if entry.kind() == KIND_VANISH:
		_take_off_vanish(entry, k, epoch)
		return
	if _is_rage(entry):
		_take_off_rage(entry, k, epoch)
		return
	var id := str(entry.ids()[k])
	var fly: Control = entry.stand_ins[k]
	# Off (also switched on mid-queue): everything still queued lands at
	# once, no pose asked.
	if _group_speed <= 0.0:
		_land(entry, k, fly, epoch)
		return
	# Nowhere shown to land, or with no stand-in nowhere shown to leave
	# from: it lands with no flight.
	var landing: FlightPose = entry.arriving.pose(k) if entry.arriving else null
	var stood: FlightPose = null
	if fly == null and entry.leaving:
		stood = entry.leaving.pose(k)
	if landing == null or not landing.shown or (fly == null and (stood == null or not stood.shown)):
		_land(entry, k, fly, epoch)
		return
	var from_xf: Transform2D
	if fly == null:
		fly = _spawn(id, landing.card_data, LogPlace.is_hidden_area(from) and not entry.is_revealed(),
				_is_viewers_entry(entry))
		from_xf = stood.card_xf(fly.size)
	else:
		from_xf = _xf_of(fly)
	fly.z_index = BoardZ.FLIGHT
	var natural: Vector2 = fly.size
	var from_aim := _leaving_aim(entry, k, natural, from_xf)
	# A hand card it lands as, followed as the fan settles; else its pose,
	# followed as the board is laid out.
	var to: Variant = landing.follow
	if not is_instance_valid(to):
		to = Aim.following(entry.arriving, k, natural, landing.card_xf(natural))
	_place(0.0, fly, from_aim, to, natural)
	var tween := _tween(fly)
	var face_down: bool = fly.is_face_down
	# A card that lands face up in a public area (a discard) turns over as
	# it leaves (discards are public:
	# hunterdurbin/godzilla-sim-issue-tracker#239 row 9).
	if face_down and not id.is_empty() and not LogPlace.is_hidden_area(entry.to()):
		_tween_flip(tween, fly, 0.0, from_aim, to, natural)
		face_down = false
	tween.tween_method(_place.bind(fly, from_aim, to, natural), 0.0, 1.0, FLIGHT_TIME / _group_speed) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	# It turns to how it shows where it lands (its pose): face up in a
	# face-up hand (your draw), face down in a face-down hand or a deck.
	var lands_face_down := landing.face_down
	if face_down != lands_face_down and (lands_face_down or not id.is_empty()):
		_tween_flip(tween, fly, 1.0, from_aim, to, natural)
	tween.tween_callback(_land.bind(entry, k, fly, epoch))


## A reveal (KIND_FLIP): the card turns face up where it is (a hand, a
## deck), held there as long as a Showcase holds, then goes; the cards of
## one place sit side by side toward the board's middle. Nothing travels,
## no count changes.
func _take_off_flip(entry: Entry, k: int, epoch: int) -> void:
	if _group_speed <= 0.0:
		_land(entry, k, null, epoch)
		return
	var rect := _flip_rect(entry, k)
	if not rect.has_area():
		_land(entry, k, null, epoch)
		return
	var fly := _spawn(str(entry.ids()[k]), {}, true, _is_viewers_entry(entry))
	var natural: Vector2 = fly.size
	# Held where its place is now, as the board is laid out.
	var at := Aim.new(func() -> Variant:
		var now := _flip_rect(entry, k)
		if not now.has_area():
			return null
		return _rect_xf(now, natural), _rect_xf(rect, natural))
	_place(0.0, fly, at, at, natural)
	var tween := _tween(fly)
	_tween_flip(tween, fly, 0.0, at, at, natural)
	tween.tween_method(_place.bind(fly, at, at, natural), 0.0, 1.0, maxf(_group_hold, FLIGHT_TIME / _group_speed))
	tween.tween_property(fly, "modulate:a", 0.0, FLIP_TIME / _group_speed)
	tween.parallel().tween_method(_place.bind(fly, at, at, natural), 0.0, 1.0, FLIP_TIME / _group_speed)
	tween.tween_callback(_land.bind(entry, k, fly, epoch))


## Where card `k` of a reveal (`entry`) shows now: a card in its place's
## rect, side by side with the cards before it toward the board's middle;
## empty when the place is not shown.
func _flip_rect(entry: Entry, k: int) -> Rect2:
	var rect := card_rect_in(entry.leaving.pose(k).rect() if entry.leaving else Rect2())
	if not rect.has_area():
		return rect
	var toward := signf((_board as Control).get_global_rect().get_center().x - rect.get_center().x)
	rect.position.x += toward * k * rect.size.x * FLIP_SPREAD
	return rect


## A shuffle (KIND_JOSTLE): the deck moves in place, its leaving pose's
## `animate` played for JOSTLE_TIME at the group's speed, then the group
## goes on once the motion's signal reports its end. At speed Off (no pose
## asked), or with no motion to play, it lands at once. A motion `clear`
## cuts short lands nothing (the epoch).
func _take_off_jostle(entry: Entry, epoch: int) -> void:
	if _group_speed > 0.0 and entry.leaving:
		var pose := entry.leaving.pose(0)
		if pose.shown and pose.animate.is_valid():
			var ended: Signal = pose.animate.call(JOSTLE_TIME / _group_speed, _tween)
			if not ended.is_null():
				await ended
	_land(entry, 0, null, epoch)


## A card removed from the game (KIND_VANISH): it fades out and shrinks
## where it stood (its stand-in), going nowhere.
func _take_off_vanish(entry: Entry, k: int, epoch: int) -> void:
	var fly: Control = entry.stand_ins[k]
	if fly == null or _group_speed <= 0.0:
		_land(entry, k, fly, epoch)
		return
	fly.z_index = BoardZ.FLIGHT
	var natural: Vector2 = fly.size
	var from_aim := _leaving_aim(entry, k, natural, _xf_of(fly))
	var shrunk := Transform2D(0.0, Vector2.ONE * VANISH_SCALE, 0.0, natural * (1.0 - VANISH_SCALE) / 2.0)
	var to_aim := Aim.new(func() -> Variant: return from_aim.xf() * shrunk, from_aim.xf() * shrunk)
	var duration := VANISH_TIME / _group_speed
	var tween := _tween(fly).set_parallel()
	tween.tween_method(_place.bind(fly, from_aim, to_aim, natural), 0.0, 1.0, duration)
	tween.tween_property(fly, "modulate:a", 0.0, duration)
	tween.chain().tween_callback(_land.bind(entry, k, fly, epoch))


static func _is_rage(entry: Entry) -> bool:
	return LogPlace.area_of(entry.to()) == LogPlace.AREA_RAGE \
			or LogPlace.area_of(entry.from()) == LogPlace.AREA_RAGE


## A rage card of `entry` takes off: its leaving place's stand-in, a
## rage-card face (RagePlace.stand_in_face), flies to its arriving pose and
## fades to that pose's opacity — onto the stack from the supply, fading in
## on its own slot (RagePlace); off it to the supply, fading out. A face has
## no back, so nothing flips. With no stand-in (speed Off, the stack not
## shown) or no shown pose to land on, it lands at once.
func _take_off_rage(entry: Entry, k: int, epoch: int) -> void:
	var fly: Control = entry.stand_ins[k]
	if _group_speed <= 0.0 or fly == null or entry.arriving == null:
		_land(entry, k, fly, epoch)
		return
	var landing := entry.arriving.pose(k)
	if not landing.shown:
		_land(entry, k, fly, epoch)
		return
	if LogPlace.area_of(entry.to()) == LogPlace.AREA_RAGE:
		rage_card_launched.emit(landing.rect())
	fly.z_index = BoardZ.FLIGHT
	var natural := fly.size
	var from_aim := _leaving_aim(entry, k, natural, _xf_of(fly))
	var to_aim := Aim.following(entry.arriving, k, natural, landing.card_xf(natural))
	_place(0.0, fly, from_aim, to_aim, natural)
	var duration := FLIGHT_TIME / _group_speed
	var tween := _tween(fly).set_parallel()
	tween.tween_method(_place.bind(fly, from_aim, to_aim, natural), 0.0, 1.0, duration) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(fly, "modulate:a", landing.alpha, duration)
	tween.chain().tween_callback(_land.bind(entry, k, fly, epoch))


## Whether `area` is on the field: a card leaving one is stood in for at
## once by its place, and leaves or lands as a card fitted to its slot
## (FieldPlace.fitted_xf: a zone's, a strategy zone's and the monster's
## place pose it so). A flight from one to another (a field move) flies its
## stack as one card, the top one (stacked cards move together, 3.2.4;
## hunterdurbin/godzilla-sim-issue-tracker#246). They are the field's
## flight holds' areas (FieldHolds.areas: FieldPlace's and MonsterPlace's).
## A function, not a const: GDScript folds no array concatenation into a
## constant.
static func is_field_area(area: String) -> bool:
	return FieldHolds.areas().has(area)


func _take_off_showcase(entry: Entry, k: int, epoch: int) -> void:
	var id := str(entry.ids()[k])
	# A play from the discard pile: the pile stops showing it now; an
	# activation's card hides at its place now.
	_take_off_place(entry, k)
	var fly: Control = entry.stand_ins[k]
	if _group_speed <= 0.0:
		_land_showcase(entry, k, fly, epoch)
		return
	var landing: FlightPose = entry.arriving.pose(k) if entry.arriving else null
	var target: Control = landing.follow if landing else null
	var data: Dictionary = landing.card_data if landing else {}
	if str(data.get("id", "")) != id:
		target = null # the place holds another card by now (e.g. overloaded later)
		data = StateCodec.id_to_card(id)
	var from_xf: Transform2D
	var appears := false
	if fly:
		from_xf = _xf_of(fly)
		if not id.is_empty():
			# The card is revealed as it leaves the hand.
			fly.set_card_data_dict(data)
			fly.set_face_down(false)
	else:
		fly = _spawn(id, data, false, _is_viewers_entry(entry))
	# Over every other flight card, the follow-ups' stand-ins queued after
	# it included (hunterdurbin/godzilla-sim-issue-tracker#255).
	fly.z_index = BoardZ.SHOWCASE
	var natural: Vector2 = fly.size
	var turned := int(fly.card_data.get("card_type", -1)) == CardEnums.CardType.STRATEGY \
			if "card_data" in fly else false
	var mid_xf := _showcase_xf(natural, turned)
	# Its place's pose carries the fit (a field place's, a card-shaped pile's).
	var land_xf := landing.card_xf(natural) if landing and landing.shown else mid_xf
	if entry.stand_ins[k] == null:
		var stood: FlightPose = entry.leaving.pose(k) if entry.leaving else null
		if entry.comes_back() and target:
			from_xf = _target_xf(target, natural)
		elif stood and stood.shown and is_field_area(LogPlace.area_of(entry.from())):
			from_xf = stood.card_xf(natural) # a field place's pose carries its fit
		else:
			var start := card_rect_in(stood.rect()) if stood else Rect2()
			appears = not start.has_area()
			# A token comes from nowhere: it grows into view mid-board.
			from_xf = _rect_xf(start, natural) if not appears \
					else mid_xf * Transform2D(0.0, Vector2.ONE * TOKEN_APPEAR_SCALE, 0.0,
							natural * (1.0 - TOKEN_APPEAR_SCALE) / 2.0)
	if appears:
		fly.modulate.a = 0.0
	# Each end follows its place as the board is laid out (a token's start
	# is mid-board's).
	var mid_aim := Aim.new(func() -> Variant: return _showcase_xf(natural, turned), mid_xf)
	var from_aim := Aim.fixed(from_xf) if appears else _leaving_aim(entry, k, natural, from_xf)
	var land_aim := Aim.following(entry.arriving, k, natural, land_xf) \
			if landing and landing.shown else mid_aim
	_place(0.0, fly, from_aim, from_aim, natural)
	var travel := FLIGHT_TIME / _group_speed
	var tween := _tween(fly)
	tween.tween_method(_showcase_in.bind(fly, from_aim, mid_aim, natural), 0.0, 1.0, travel) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if _group_hold > 0.0:
		tween.tween_method(_place.bind(fly, mid_aim, mid_aim, natural), 0.0, 1.0, _group_hold)
	tween.tween_method(_showcase_out.bind(fly, mid_aim, target, land_aim, natural), 0.0, 1.0, travel) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(_land_showcase.bind(entry, k, fly, epoch))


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


## The portrait card rect centred in `rect`: where a flight leaves or lands
## on a pile or an area that is not card-shaped. As big as fits (its smaller
## side), or, `fit_height`, as tall as `rect` however wide that makes it (the
## middle of a hand's cards, HandPlace.middle_pose).
static func card_rect_in(rect: Rect2, fit_height: bool = false) -> Rect2:
	if not rect.has_area():
		return rect
	var h := rect.size.y if fit_height else minf(rect.size.y, rect.size.x / CARD_ASPECT)
	var size := Vector2(h * CARD_ASPECT, h)
	return Rect2(rect.get_center() - size / 2.0, size)


## `fly`'s global transform as `put_card` set it.
static func _xf_of(fly: Control) -> Transform2D:
	return Transform2D(fly.rotation, fly.scale, 0.0, fly.position)


## Where card `k` of `entry` (of `natural` size) leaves from, `start` now:
## following its leaving place's pose as the board is laid out; fixed with
## no leaving place.
static func _leaving_aim(entry: Entry, k: int, natural: Vector2, start: Transform2D) -> Aim:
	if entry.leaving == null:
		return Aim.fixed(start)
	return Aim.following(entry.leaving, k, natural, start)


static func _rect_xf(rect: Rect2, natural: Vector2) -> Transform2D:
	return Transform2D(0.0, rect.size / natural, 0.0, rect.position)


static func _target_xf(target: Control, natural: Vector2) -> Transform2D:
	return target.get_global_transform() * Transform2D(0.0, target.size / natural, 0.0, Vector2.ZERO)


func _showcase_in(t: float, fly: Control, from_aim: Aim, mid_aim: Aim, natural: Vector2) -> void:
	_place(t, fly, from_aim, mid_aim, natural)
	if fly.modulate.a < 1.0:
		fly.modulate.a = t


## Fly from the middle to `target` as it is drawn now, or to `land_aim` when
## no card shows there. `target` is a Variant: the slot card bound at take-off
## may be freed before the tween ends (as `Entry.card`).
func _showcase_out(t: float, fly: Control, mid_aim: Aim, target: Variant, land_aim: Aim,
		natural: Vector2) -> void:
	# Freed on the way down: on to where it last stood (`_place`), no jump.
	var to: Variant = target if is_instance_valid(target) or fly.has_meta(META_LAST_TO) else land_aim
	_place(t, fly, mid_aim, to, natural)


func _land_showcase(entry: Entry, k: int, fly: Control, epoch: int) -> void:
	if epoch != _epoch:
		return
	entry.landed += 1
	if fly:
		_flying.erase(fly)
		fly.queue_free()
	_land_places(entry, k)
	_landings_left -= 1
	if _landings_left <= 0:
		_play_next(epoch)


## The Quiet board's safety net (hunterdurbin/godzilla-sim-issue-tracker#335;
## the flights' share of a Quiet board,
## hunterdurbin/godzilla-sim-issue-tracker#256): a frame after the queue
## drains, every flight card still under the stage (FLIGHT_CARD_GROUP) and
## not dying is loose — no place or flight will free it — so it is freed,
## with a warning naming what made it (`note_origin`). Nothing when the
## queue was cleared or is busy again since (the cards then may be waiting
## legitimately; the next Quiet board looks again).
func _sweep_loose(epoch: int) -> void:
	_sweep_pending = false
	if epoch != _epoch or is_busy() or not is_inside_tree():
		return
	for node: Node in get_tree().get_nodes_in_group(FLIGHT_CARD_GROUP):
		if node.is_queued_for_deletion() or not _board.is_ancestor_of(node):
			continue
		var origin := str(node.get_meta(META_ORIGIN, "a flight card"))
		push_warning("[FlightQueue] a loose flight card on a Quiet board, freed: %s" % origin)
		node.queue_free()
		loose_card_freed.emit(origin)


## Turn `fly` over at `t` of its way: squeeze it shut, show its other side,
## open it again.
func _tween_flip(tween: Tween, fly: Control, t: float, from: Aim, to: Variant,
		natural: Vector2) -> void:
	tween.tween_method(_flip.bind(fly, t, from, to, natural), 1.0, 0.0, FLIP_TIME / _group_speed)
	tween.tween_callback(fly.set_face_down.bind(not fly.is_face_down))
	tween.tween_method(_flip.bind(fly, t, from, to, natural), 0.0, 1.0, FLIP_TIME / _group_speed)


## Put `fly` at `t` of the way from `from` (read now) to `to`: a
## Transform2D, an Aim (read now: its place as the board is laid out now),
## or a Control drawn where it is now (the hand fan may still be settling) —
## squeezed to `flip` of its width about its middle (a flip turning it
## over). A Control freed mid-flight (its card left the hand;
## hunterdurbin/godzilla-sim-issue-tracker#251) is flown to where it last
## stood.
func _place(t: float, fly: Control, from: Aim, to: Variant, natural: Vector2,
		flip: float = 1.0) -> void:
	var to_xf: Transform2D
	if to is Transform2D:
		to_xf = to
	elif is_instance_valid(to) and to is Aim:
		to_xf = (to as Aim).xf()
	elif is_instance_valid(to) and to is Control:
		var target: Control = to
		to_xf = target.get_global_transform() * Transform2D(0.0, target.size / natural, 0.0, Vector2.ZERO)
		fly.set_meta(META_LAST_TO, to_xf)
	elif fly.has_meta(META_LAST_TO):
		to_xf = fly.get_meta(META_LAST_TO)
	else:
		return
	var xf := from.xf().interpolate_with(to_xf, t)
	if flip < 1.0:
		xf = xf * Transform2D(0.0, Vector2(maxf(flip, 0.001), 1.0), 0.0,
				Vector2(natural.x * (1.0 - flip) / 2.0, 0.0))
	put_card(fly, xf)


func _flip(flip: float, fly: Control, t: float, from: Aim, to: Variant, natural: Vector2) -> void:
	_place(t, fly, from, to, natural, flip)


## Card `k` of `entry` lands: its place shows it (`ArrivingHold.land`; a
## stack lands whole).
func _land(entry: Entry, k: int, fly: Control, epoch: int) -> void:
	if epoch != _epoch:
		return
	_landed[entry] = true
	if fly and entry.next and entry.next.stand_ins[0] == null:
		entry.next.stand_ins[0] = fly # it takes the stack on from here
		fly.remove_meta(META_LAST_TO) # that flight's target is not this one's
		fly.z_index = BoardZ.FLIGHT_STAND_IN # waiting again, until that flight takes off
		# Parked where it landed until that flight takes off, following
		# the place it landed on (`_process`).
		if entry.arriving:
			_parked[fly] = Aim.following(entry.arriving, k, fly.size, _xf_of(fly))
	elif fly:
		_flying.erase(fly)
		fly.queue_free()
	_land_places(entry, k)
	_landings_left -= 1
	if _landings_left <= 0:
		_play_next(epoch)


## Card `k` of `entry` landed: its arriving place shows it
## (`ArrivingHold.land`), then its leaving place hears it
## (`LeavingHold.landed`: the monster shows again at its own place after
## the victory step).
static func _land_places(entry: Entry, k: int) -> void:
	if entry.arriving:
		entry.arriving.land(k)
	if entry.leaving:
		entry.leaving.landed(k)


static func _ignore_mouse(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_mouse(child)


## Whether the card `entry` spawns (no place stood it in) is the viewer's:
## its leaving place's answer (`FlightPlace.is_viewers_side`), else, with no
## place where it leaves (a token's `from`), its arriving place's; true with
## neither (`Card.is_viewers_card`'s default). A flight onto another seat's
## board (the victory step) keeps the sleeve of the side it left on
## purpose: the card is still its owner's.
func _is_viewers_entry(entry: Entry) -> bool:
	if entry.leaving:
		return entry.leaving.leg.is_viewers_side
	if entry.arriving:
		return entry.arriving.leg.is_viewers_side
	return true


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
