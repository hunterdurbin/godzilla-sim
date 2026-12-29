class_name HandPlace
extends FlightPlace

## A hand as a flight place (docs/architecture/maintainability-patterns.md
## § T4, hunterdurbin/godzilla-sim-issue-tracker#265): its holds, its
## stand-ins and its pose fitting. Two adapters say where the hand's cards
## stood and which card a flight lands as; this base does the rest:
## BoardHandPlace (PlayerBoard's hand) and HandPanelPlace (the replay
## viewer's hand panel).
##
## Leaving: when the hold starts, each card the hand showed is stood in for
## where it stood, as it looked there (`FlightQueue.make_card` under the
## leg's stage), so it does not vanish while its flight waits behind earlier
## groups; `take_off` hands that stand-in over. While it waits it moves
## with the hand (`pose_following`; the base's `follow_layout`). A card the
## hand did not show poses unshown until it takes off, then as a card-sized
## rect in the middle of the hand (`middle_pose`), where it leaves from.
##
## Arriving: the hand card each card lands as is hidden until it lands
## (`PlayerBoard.hide_for_flight`), and its pose follows that card as the
## fan settles. A card that flew straight to it (KIND_DIRECT) shows it on
## landing.
##
## A card that comes back (a reveal) never leaves: nothing is stood in for.
## `reset` frees the stand-ins not taken off and shows every card hidden.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

## Hand cards hidden for a flight and not landed yet (`reset` shows them).
var _hidden: Array[Control] = []


func _leaving_hold(leg: FlightLeg) -> LeavingHold:
	return Leaving.new(self, leg)


func _arriving_hold(leg: FlightLeg) -> ArrivingHold:
	return Arriving.new(self, leg)


func _reset() -> void:
	for i in range(_hidden.size()):
		if is_instance_valid(_hidden[i]):
			PlayerBoardScript.show_after_flight(_hidden[i])
	_hidden.clear()


## Where each of `card_ids` stood in the hand, in the same order, as a
## flight leaving it is held: a pose per card, unshown for one the hand did
## not show. For an adapter.
func _find_departures(card_ids: Array) -> Array[FlightPose]:
	var out: Array[FlightPose] = []
	for _id: Variant in card_ids:
		out.append(FlightPose.new())
	return out


## The hand card a card `card_id` lands as, or null (none yet). For an
## adapter; the base hides it.
func _find_arrival(_card_id: String) -> Control:
	return null


## The global bounds of the hand's cards; empty when none shows. For an
## adapter.
func _bounds() -> Rect2:
	return Rect2()


## The node the hand's cards are laid out under (a stand-in made where a
## hand card stood moves with it: `pose_following`), or null when the hand
## does not move. For an adapter.
func _anchor() -> CanvasItem:
	return null


## Whether a card that found no hand card when its flight was held looks
## again later that frame. For an adapter.
func _claims_late() -> bool:
	return false


## The hand card card `card_id` lands as, hidden until it lands; null for
## none.
func claim(card_id: String) -> Control:
	var card := _find_arrival(card_id)
	if card:
		PlayerBoardScript.hide_for_flight(card)
		_hidden.append(card)
	return card


## Show `card`, hidden by `claim`, again.
func show_card(card: Control) -> void:
	PlayerBoardScript.show_after_flight(card)
	_hidden.erase(card)


## The instance id `card` shows ("" for none).
static func _id_of(card: Control) -> String:
	return str(card.card_data.get("id", "")) if "card_data" in card else ""


## `func() -> FlightPose`: where a card that stood at `stood` stands as
## the hand is laid out now: `stood` moved, turned and scaled as the hand's
## anchor (`_anchor`) has been since (an opponent's hand follows its board
## across the All Together row; hunterdurbin/godzilla-sim-issue-tracker#335),
## and its middle kept at its share of the fan's width as the fan narrows or
## widens (the anchor's `max_width`, a CardManager's widest fan: the board's
## width sets an opponent's; 0 or none = no limit). With no anchor, `stood`
## as it was. The Callable holds no reference to this place (a place's
## waiting stand-ins hold it: no cycle).
func pose_following(stood: FlightPose) -> Callable:
	var anchor := _anchor()
	if anchor == null:
		return func() -> FlightPose: return stood
	var in_hand := anchor.get_global_transform().affine_inverse() * stood.xf
	var middle := in_hand * (stood.size / 2.0)
	var spread_then := _spread_of(anchor)
	return func() -> FlightPose:
		if not is_instance_valid(anchor):
			return stood
		var spread_now := _spread_of(anchor)
		var at := in_hand
		if spread_then > 0.0 and spread_now > 0.0:
			at.origin.x += middle.x * (spread_now / spread_then - 1.0)
		var now := FlightPose.new()
		now.xf = anchor.get_global_transform() * at
		now.size = stood.size
		now.card_data = stood.card_data
		now.face_down = stood.face_down
		now.shown = stood.shown
		return now


## `anchor`'s widest fan (a CardManager's `max_width`), 0 for none.
static func _spread_of(anchor: CanvasItem) -> float:
	var width: Variant = anchor.get(&"max_width")
	return float(width) if width is float or width is int else 0.0


## A card-sized pose in the middle of the hand: where a card the hand did
## not show leaves from. Unshown when no hand card shows.
func middle_pose() -> FlightPose:
	return FlightPose.at_rect(FlightQueue.card_rect_in(_bounds(), true))


## A leaving end: where each card stood, claimed when the hold starts, and
## its stand-in.
class Leaving:
	extends LeavingHold

	## Where each card stood (unshown for one not found); empty for a card
	## that comes back.
	var _departures: Array[FlightPose] = []
	## Each card's stand-in until it takes off, or null (an element may be
	## freed: read it only after `is_instance_valid`, never into a typed
	## variable).
	var _stand_ins: Array[Control] = []

	## The HandPlace this hold is on.
	func _hand() -> HandPlace:
		return place as HandPlace

	func start() -> void:
		if leg.comes_back():
			return
		var hand := _hand()
		var ids := leg.ids()
		_departures = hand._find_departures(ids)
		_stand_ins.resize(_departures.size())
		if leg.stage == null:
			return
		for k in range(_departures.size()):
			var stood := _departures[k]
			if not stood.shown:
				continue
			var fly := FlightQueue.stand_in(leg, leg.id_at(k), stood.card_data, stood.face_down, stood)
			_stand_ins[k] = fly
			hand._wait(fly, hand.pose_following(stood))

	## Before it takes off, a card stands where it stood (unshown when the
	## hand had no such card); after, or for a card that comes back, in the
	## middle of the hand.
	func pose(k: int) -> FlightPose:
		if not _departures.is_empty() and not has_taken_off(k):
			return _departures[k] if k >= 0 and k < _departures.size() else FlightPose.new()
		return _hand().middle_pose()

	func _take_off(k: int) -> Control:
		if k < 0 or k >= _stand_ins.size() or not is_instance_valid(_stand_ins[k]):
			return null
		var fly := _stand_ins[k]
		_stand_ins[k] = null
		_hand()._stop_waiting(fly)
		return fly


## An arriving end: the hand card each card lands as, hidden until then.
class Arriving:
	extends ArrivingHold

	## The hand card each card lands as, null until claimed (an element may
	## be freed, #251: read it only after `is_instance_valid`).
	var _cards: Array[Control] = []

	func _init(at: FlightPlace, of_leg: FlightLeg) -> void:
		super(at, of_leg)
		_cards.resize(of_leg.ids().size())

	## The HandPlace this hold is on.
	func _hand() -> HandPlace:
		return place as HandPlace

	func start() -> void:
		_claim()
		if _hand()._claims_late() and _cards.has(null):
			# A client's destination cards appear when the broadcast's state
			# applies, later this frame. (A lambda holds this hold until then.)
			(func() -> void: _claim_late()).call_deferred()

	## Claim the hand cards not claimed yet; nothing once the place reset.
	func _claim() -> void:
		if is_stale():
			return
		var ids := leg.ids()
		for i in range(ids.size()):
			if _cards[i] == null:
				_cards[i] = _hand().claim(str(ids[i]))

	## The retry once this frame's state has applied. A card still missing
	## lands with no flight: say so, since the hand then never hid it (a
	## board hand only finds cards made this frame).
	func _claim_late() -> void:
		if is_stale():
			return
		_claim()
		var missing := _cards.count(null)
		if missing > 0:
			push_warning("[FlightQueue] %d %s card(s) flying to seat %d's hand found no new hand card; they land unanimated." % [
					missing, leg.cause(), leg.side()])

	## The hand card card `k` lands as, or null: none claimed, or the card
	## has left the hand and been freed since (a draw still queued when its
	## card is played; hunterdurbin/godzilla-sim-issue-tracker#251).
	func card(k: int) -> Control:
		if k < 0 or k >= _cards.size() or not is_instance_valid(_cards[k]) \
				or _cards[k].is_queued_for_deletion():
			return null
		return _cards[k]

	## Its card as it stands (FlightPose.of_card), followed as the fan
	## settles; with no card, or one that is not a Card, face down as the
	## hand's area shows cards. Unshown with no card.
	func pose(k: int) -> FlightPose:
		var target := card(k)
		var on_hand := FlightPose.of_card(target) if target else FlightPose.new()
		on_hand.follow = target
		if not (target is FlightPose.CardScript):
			on_hand.face_down = LogPlace.is_hidden_area(leg.location)
		return on_hand

	## Only a card that flew straight to its hand card shows it; the queue
	## never flew a flip or a Showcase there.
	func _land(k: int) -> void:
		var target := card(k) if leg.kind == FlightQueue.KIND_DIRECT else null
		if target:
			_hand().show_card(target)
