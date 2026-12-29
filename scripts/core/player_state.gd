class_name PlayerState
extends RefCounted

# Change signals: emitted only by this class, by the mutator that made the
# change, immediately (no batching). Subscribed through connect_area_changed
# by MatchHost (the host's one change source), the replay recorder and
# BoundLabel, and by TurnManager (hand_changed).
signal hand_changed()
signal zones_changed()
## The monster card, the cards under it, or the monster deck changed.
signal monster_changed()
signal rage_changed(new_rage: int)
signal strategy_zones_changed()
signal deck_changed()
signal discard_changed()
signal discard_reshuffled(moved_cards: Array)

var player_id: int = 0
var monster_deck: Array[Dictionary] = []  # Rank I-IV, ordered
var current_monster: Dictionary = {}
var monster_zone: int = 1  # Current zone number (1-8) of invading monster
var rage: int = 0
var main_deck: Array[Dictionary] = []
var hand: Array[Dictionary] = []
var discard_pile: Array[Dictionary] = []
var zones: Array = []  # 8 entries, each an Array of Dictionaries (card stack, index 0 = top)
var strategy_zones: Array = []  # Up to 2 entries, each {} or a strategy card dict
var strategy_zone_stacks: Array = []  # Parallel to strategy_zones: cards stacked under each strategy (e.g. EBP04-089)
## Battle-card stacks placed under a strategy card (GLOSSARY: Place under a
## strategy card, EBP05-058): strategy card instance id -> Array of stacks,
## each an Array of card dicts, top first. Keyed by the strategy card, not
## its strategy zone, so the stacks stay under it after it leaves the
## strategy area, until its ability plays them. Public to both players.
var stacks_under_strategy: Dictionary = {}
var has_invaded_this_turn: bool = false
var has_played_monster_this_turn: bool = false
var strategy_zone_turn_placed: Array[int] = [0, 0]  # Turn number when each was placed
var monster_stack: Array[Dictionary] = []  # Monsters stacked under current_monster (index 0 = directly below top)
var burst_monster: Dictionary = {}  # The Burst-played monster (empty if none active)
var pre_burst_monster: Dictionary = {}  # Monster that was active before Burst play
var last_invasion_card: Dictionary = {}  # Card discarded from the hand for the most recent invade action ({} when its cost was replaced, EBP03-004)
var invasion_zones_crossed: int = 0  # Zones actually crossed during invasion this turn
var cards_destroyed_this_turn: Array[Dictionary] = []  # Cards destroyed on this player's board this turn
## "This ability can only activate once per turn" (EBP05-013): ability key
## ("<card instance id>:<method>", with ":<N>" appended for ability N >= 1)
## -> the turn number it last activated in.
## Written by CheckTiming when it plays such an ability (note_ability_activated).
var abilities_activated: Dictionary = {}
# Transient claim bucket: holds RAGE-MARKER instances from a rage decrease
# until the check timing that resolves its triggers, so claiming effects
# (e.g. EBP04-089) can pop them. Populated by the rage-decrease site, drained
# by listeners; CheckTiming.resolve clears the leftovers once its pass ends.
var pending_rage_markers: Array = []
## Counter points scored at an All Together table (GLOSSARY: Counter point;
## AT-5.4.3): the rank of each monster this player countered. 10 wins
## (AT-5.4.4). Always 0 at Head-to-head.
var counter_points: int = 0


func _init(id: int = 0) -> void:
	player_id = id
	zones.resize(8)
	for i in range(8):
		zones[i] = []
	strategy_zones.resize(2)
	strategy_zones[0] = {}
	strategy_zones[1] = {}
	strategy_zone_stacks.resize(2)
	strategy_zone_stacks[0] = []
	strategy_zone_stacks[1] = []


# --- Zone stack helpers ---

func is_zone_empty(i: int) -> bool:
	return zones[i].is_empty() and i != monster_zone - 1


func zone_has_battle_card(i: int) -> bool:
	## Zone i's top card is a battle card. Only the top card is in the zone —
	## Q163: "Cards stacked underneath are not considered to be in the
	## zone." — so a lone strategy or monster card on top (an illegal card,
	## 11.4.1, until the next rule actions) is no battle card. Use
	## `zone_has_cards` for "the zone is not empty".
	return CardUtils.is_battle(get_zone_top_card(i))


func zone_has_cards(i: int) -> bool:
	return not zones[i].is_empty()


func get_zone_top_card(i: int) -> Dictionary:
	if zones[i].is_empty():
		return {}
	return zones[i][0]


func get_zone_stack(i: int) -> Array:
	return zones[i]


# --- Area change subscription ---

## The area signals that carry no argument; rage_changed carries the new
## rage.
const _AREA_SIGNALS: Array[StringName] = [
	&"hand_changed", &"zones_changed", &"monster_changed", &"discard_changed",
	&"deck_changed", &"strategy_zones_changed",
]


## Connect `callable` (no arguments) to every area signal: the hand, zones,
## rage, monster, discard, deck and strategy zones. rage_changed's value is
## dropped. For whatever follows "this player's areas changed" (a redraw, a
## broadcast, a replay snapshot). Undo with disconnect_area_changed.
func connect_area_changed(callable: Callable) -> void:
	for sig in _AREA_SIGNALS:
		connect(sig, callable)
	rage_changed.connect(callable.unbind(1))


## Disconnect what connect_area_changed connected; signals it is not
## connected to are skipped.
func disconnect_area_changed(callable: Callable) -> void:
	for sig in _AREA_SIGNALS:
		if is_connected(sig, callable):
			disconnect(sig, callable)
	var unbound := callable.unbind(1)
	if rage_changed.is_connected(unbound):
		rage_changed.disconnect(unbound)


# --- Mutators ---
# Engine code (scripts/core/, scripts/effects/) changes the player's areas only
# through these methods (and draw_cards / mill_cards / _reshuffle_discard).
# Each call emits its *_changed signal before returning; a bulk mutator
# (add_cards_to_*, put_cards_on_deck_*) emits once for its batch. Callers never
# emit by hand and never hold a signal back across calls
# (scripts/tools/check_card_mutations.py).

func push_zone_card(i: int, card: Dictionary) -> void:
	## Put a card on top of zone i's stack.
	zones[i].push_front(card)
	zones_changed.emit()


func add_card_under_zone(i: int, card: Dictionary) -> void:
	## Put a card at the bottom of zone i's stack.
	zones[i].append(card)
	zones_changed.emit()


func clear_zone(i: int) -> Array:
	## Empty zone i and return its stack (top first).
	var stack: Array = zones[i].duplicate()
	zones[i] = []
	zones_changed.emit()
	return stack


func remove_cards_under_top(i: int) -> Array:
	## Strip the cards under zone i's top card and return them (top first);
	## the top card stays. Emits nothing when there are none.
	if zones[i].size() <= 1:
		return []
	var under: Array = zones[i].slice(1)
	zones[i] = [zones[i][0]]
	zones_changed.emit()
	return under


func swap_zone_stacks(a: int, b: int) -> void:
	## Exchange the whole stacks of zones a and b.
	var stack_a: Array = zones[a]
	zones[a] = zones[b]
	zones[b] = stack_a
	zones_changed.emit()


func move_zone_stack(from_zone: int, to_zone: int) -> void:
	## Move zone from_zone's whole stack onto to_zone, replacing what is there
	## (the caller overloads the destination first).
	var stack: Array = zones[from_zone]
	zones[from_zone] = []
	zones[to_zone] = stack
	zones_changed.emit()


func add_to_hand(card: Dictionary) -> void:
	## Append a card to the end of the hand.
	hand.append(card)
	hand_changed.emit()


func add_cards_to_hand(cards: Array) -> void:
	if cards.is_empty():
		return
	hand.append_array(cards)
	hand_changed.emit()


func insert_into_hand(index: int, card: Dictionary) -> void:
	## Put a card back at a hand position (a cancelled play / cost).
	hand.insert(index, card)
	hand_changed.emit()


func remove_hand_card_at(index: int) -> Dictionary:
	## Take the card at a hand index out of the hand and return it.
	var card: Dictionary = hand.pop_at(index)
	hand_changed.emit()
	return card


func take_hand() -> Array[Dictionary]:
	## Take every card out of the hand and return them, in hand order.
	var cards: Array[Dictionary] = []
	cards.assign(hand)
	if cards.is_empty():
		return cards
	hand.clear()
	hand_changed.emit()
	return cards


func remove_from_hand(card: Dictionary) -> bool:
	## Remove the first hand card equal to `card`; false (no signal) if absent.
	var i: int = hand.find(card)
	if i < 0:
		return false
	hand.remove_at(i)
	hand_changed.emit()
	return true


func add_to_discard(card: Dictionary) -> void:
	discard_pile.append(card)
	discard_changed.emit()


func add_cards_to_discard(cards: Array) -> void:
	if cards.is_empty():
		return
	discard_pile.append_array(cards)
	discard_changed.emit()


func remove_discard_card_at(index: int) -> Dictionary:
	var card: Dictionary = discard_pile.pop_at(index)
	discard_changed.emit()
	return card


func remove_from_discard(card: Dictionary) -> bool:
	## Remove the first discard card equal to `card`; false (no signal) if absent.
	var i: int = discard_pile.find(card)
	if i < 0:
		return false
	discard_pile.remove_at(i)
	discard_changed.emit()
	return true


func set_main_deck(cards: Array) -> void:
	## Replace the main deck (match setup).
	main_deck.assign(cards)
	deck_changed.emit()


func take_deck_top_cards(count: int) -> Array[Dictionary]:
	## Take up to `count` cards off the top of the deck, top first (fewer if
	## it runs out; no reshuffle). Emits nothing when nothing was taken.
	var taken: Array[Dictionary] = []
	while taken.size() < count and not main_deck.is_empty():
		taken.append(main_deck.pop_front())
	if not taken.is_empty():
		deck_changed.emit()
	return taken


func remove_deck_card_at(index: int) -> Dictionary:
	var card: Dictionary = main_deck.pop_at(index)
	deck_changed.emit()
	return card


func put_on_deck_top(card: Dictionary) -> void:
	main_deck.push_front(card)
	deck_changed.emit()


func put_cards_on_deck_top(cards: Array) -> void:
	## Put cards on top of the deck so cards[0] ends up on top.
	if cards.is_empty():
		return
	for i in range(cards.size() - 1, -1, -1):
		main_deck.push_front(cards[i])
	deck_changed.emit()


func put_on_deck_bottom(card: Dictionary) -> void:
	main_deck.append(card)
	deck_changed.emit()


func put_cards_on_deck_bottom(cards: Array) -> void:
	if cards.is_empty():
		return
	main_deck.append_array(cards)
	deck_changed.emit()


func shuffle_deck() -> void:
	## Shuffle with the global RNG (seeded sims and replays rely on it).
	main_deck.shuffle()
	deck_changed.emit()


func set_monster_deck(cards: Array) -> void:
	## Replace the monster deck (match setup).
	monster_deck.assign(cards)
	monster_changed.emit()


func remove_from_monster_deck(card: Dictionary) -> bool:
	var i: int = monster_deck.find(card)
	if i < 0:
		return false
	monster_deck.remove_at(i)
	monster_changed.emit()
	return true


func set_current_monster(card: Dictionary) -> void:
	current_monster = card
	monster_changed.emit()


func push_under_monster(card: Dictionary) -> void:
	## Put a card directly under the monster card (monster_stack front).
	monster_stack.push_front(card)
	monster_changed.emit()


func add_cards_under_monster(cards: Array) -> void:
	## Put cards at the bottom of the monster stack.
	if cards.is_empty():
		return
	monster_stack.append_array(cards)
	monster_changed.emit()


func remove_from_monster_stack(card: Dictionary) -> bool:
	## Take `card` out of the cards under the monster card (false when it is
	## not there).
	var i: int = monster_stack.find(card)
	if i < 0:
		return false
	monster_stack.remove_at(i)
	monster_changed.emit()
	return true


func pop_under_monster() -> Dictionary:
	## Take the card directly under the monster card ({} when none).
	if monster_stack.is_empty():
		return {}
	var card: Dictionary = monster_stack.pop_front()
	monster_changed.emit()
	return card


func set_monster_zone(zone: int) -> void:
	## Move the monster card to a zone number (1-8, 9 = past zone 8). Only
	## MonsterMover calls this: it runs Crush and the advance / invasion
	## entries per step (scripts/tools/check_monster_zone_writers.py).
	monster_zone = zone
	monster_changed.emit()


func set_rage(value: int) -> void:
	## Set rage; emits rage_changed(value). In play only RageMover calls it
	## (scripts/tools/check_rage_writers.py); it owns the log line,
	## rage_gained and the Rage triggers.
	rage = value
	rage_changed.emit(rage)


func place_strategy(i: int, card: Dictionary, turn_number: int) -> void:
	## Occupy strategy zone i, stamping the turn it was placed (7.2.3).
	strategy_zones[i] = card
	strategy_zone_turn_placed[i] = turn_number
	strategy_zones_changed.emit()


func add_card_under_strategy(i: int, card: Dictionary) -> void:
	strategy_zone_stacks[i].append(card)
	strategy_zones_changed.emit()


func clear_strategy_zone(i: int) -> Dictionary:
	## Empty strategy zone i and drop the cards stacked under it (RAGE
	## markers never enter the discard pile). Returns the strategy card.
	var card: Dictionary = strategy_zones[i]
	strategy_zones[i] = {}
	if i < strategy_zone_stacks.size():
		strategy_zone_stacks[i] = []
	strategy_zones_changed.emit()
	return card


func place_stack_under_strategy(strategy_id: String, stack: Array) -> void:
	## Put a battle-card stack (top first) under the strategy card
	## `strategy_id`, keeping it stacked.
	if stack.is_empty():
		return
	if not stacks_under_strategy.has(strategy_id):
		stacks_under_strategy[strategy_id] = []
	stacks_under_strategy[strategy_id].append(stack.duplicate())
	strategy_zones_changed.emit()


func take_stacks_under_strategy(strategy_id: String) -> Array:
	## Take every stack placed under the strategy card `strategy_id` and
	## return them (each top first). Emits nothing when there are none.
	if not stacks_under_strategy.has(strategy_id):
		return []
	var stacks: Array = stacks_under_strategy[strategy_id]
	stacks_under_strategy.erase(strategy_id)
	strategy_zones_changed.emit()
	return stacks


func note_ability_activated(ability_key: String, turn_number: int) -> void:
	## Record that a once-per-turn ability of this player's activated in
	## `turn_number` (CheckTiming, when it plays the ability). No signal: no
	## area changes.
	abilities_activated[ability_key] = turn_number


# --- Effect predicate helpers (rule-text shorthands) ---

func ability_activated_in_turn(ability_key: String, turn_number: int) -> bool:
	## Whether the once-per-turn ability `ability_key` already activated in
	## `turn_number` (note_ability_activated).
	return int(abilities_activated.get(ability_key, -1)) == turn_number



func get_stacks_under_strategy(strategy_id: String) -> Array:
	## The stacks placed under the strategy card `strategy_id` ([] if none).
	return stacks_under_strategy.get(strategy_id, [])


func count_cards_under_strategy(strategy_id: String) -> int:
	var n: int = 0
	for stack: Array in get_stacks_under_strategy(strategy_id):
		n += stack.size()
	return n


func get_threat_level() -> int:
	return current_monster.get("threat_level", 0) + (rage * 5000)


func is_awakening(threshold: int) -> bool:
	## <Awakening N> (12.4.2) holds for this player.
	return awakening_holds(monster_zone, threshold)


static func awakening_holds(zone: int, threshold: int) -> bool:
	## <Awakening N> (12.4.2), the one definition: the zone number of your
	## invading monster is N or greater. is_awakening (continuous abilities,
	## bot hooks) and TriggerGate (automatic ones) read it.
	return zone >= threshold


func has_monster_stack(min_count: int) -> bool:
	return monster_stack.size() >= min_count


func has_rage() -> bool:
	return rage > 0


func push_pending_rage_markers(count: int) -> void:
	## Append `count` RAGE-MARKER instances to the transient claim bucket.
	## Called by RageMover on a decrease, before it fires
	## trigger_rage_changed, so claiming effects (EBP04-089) can pop_back()
	## markers as a true resource.
	if count <= 0:
		return
	var template: Dictionary = CardData.get_card_by_id("RAGE-MARKER")
	if template.is_empty():
		return
	for _i in range(count):
		pending_rage_markers.append(template.duplicate())


func clear_pending_rage_markers() -> void:
	## Drop the markers no claiming effect took (called by the check timing
	## once the triggers of the decrease have resolved).
	pending_rage_markers.clear()


func get_total_counter_power() -> int:
	var total: int = 0
	for i in range(8):
		var top_card := get_zone_top_card(i)
		if not top_card.is_empty():
			total += top_card.get("counter_power", 0)
	return total


func draw_cards(count: int) -> Array[Dictionary]:
	var drawn: Array[Dictionary] = []
	for i in range(count):
		if main_deck.is_empty():
			_reshuffle_discard()
			if main_deck.is_empty():
				break
		drawn.append(main_deck.pop_front())
	hand.append_array(drawn)
	if drawn.size() > 0:
		hand_changed.emit()
		deck_changed.emit()
	return drawn


func draw_up_to(target_count: int) -> Array[Dictionary]:
	var needed: int = target_count - hand.size()
	if needed <= 0:
		return []
	return draw_cards(needed)


func has_empty_zone() -> bool:
	for i in range(8):
		if is_zone_empty(i):
			return true
	return false


func get_empty_zone_indices() -> Array[int]:
	var indices: Array[int] = []
	for i in range(8):
		if is_zone_empty(i):
			indices.append(i)
	return indices


func get_battle_card_zone_indices() -> Array[int]:
	## Zones whose top card is a battle card (zone_has_battle_card). The
	## monster zone is included only if a battle card is also stacked there.
	## Use this for "battle cards in zones" semantics; use
	## `get_empty_zone_indices` for placement.
	var indices: Array[int] = []
	for i in range(8):
		if zone_has_battle_card(i):
			indices.append(i)
	return indices


# --- Card-scan helpers ---
# Rules "zones" = the 8 battle zones (incl. the monster card standing in one)
# plus the 2 strategy zones. The *_battle_card* helpers scan ONLY the top
# battle card of each of the 8 battle zones — use them for "battle card(s) in
# your zones" text. Use has_card_in_zones_matching for bare "a card ... in
# your zones" text, which also covers the monster and strategy cards.
# Filter signature: func(card: Dictionary) -> bool.

func _top_battle_card(i: int) -> Dictionary:
	## Zone i's top card when it is a battle card (zone_has_battle_card),
	## else {}.
	return get_zone_top_card(i) if zone_has_battle_card(i) else {}


func get_battle_card_zone_indices_matching(filter: Callable) -> Array[int]:
	## Indices (0-7) of battle zones whose top battle card matches the filter.
	var indices: Array[int] = []
	for i in range(8):
		var top: Dictionary = _top_battle_card(i)
		if not top.is_empty() and filter.call(top):
			indices.append(i)
	return indices


func get_battle_cards_matching(filter: Callable) -> Array[Dictionary]:
	## Top battle cards of the 8 battle zones that match the filter.
	var cards: Array[Dictionary] = []
	for i in range(8):
		var top: Dictionary = _top_battle_card(i)
		if not top.is_empty() and filter.call(top):
			cards.append(top)
	return cards


func count_battle_cards_matching(filter: Callable) -> int:
	## Count battle zones whose top battle card matches the filter.
	var n: int = 0
	for i in range(8):
		var top: Dictionary = _top_battle_card(i)
		if not top.is_empty() and filter.call(top):
			n += 1
	return n


func has_battle_card_matching(filter: Callable) -> bool:
	## True if any battle zone's top battle card matches the filter.
	for i in range(8):
		var top: Dictionary = _top_battle_card(i)
		if not top.is_empty() and filter.call(top):
			return true
	return false


func has_card_in_zones_matching(filter: Callable) -> bool:
	## True if any card in your zones matches the filter: a zone's top card
	## (any type), the monster card, or a strategy card. Cards stacked underneath (monster
	## stack, evolution stacks, strategy_zone_stacks) are not scanned.
	for i in range(8):
		var top: Dictionary = get_zone_top_card(i)
		if not top.is_empty() and filter.call(top):
			return true
	if not current_monster.is_empty() and filter.call(current_monster):
		return true
	for sz in strategy_zones:
		if not sz.is_empty() and filter.call(sz):
			return true
	return false


func mill_cards(count: int) -> Array[Dictionary]:
	## Send top N cards from deck to discard pile. Returns the milled cards.
	var milled: Array[Dictionary] = []
	for _i in range(count):
		if main_deck.is_empty():
			break
		var card: Dictionary = main_deck.pop_front()
		discard_pile.append(card)
		milled.append(card)
	if not milled.is_empty():
		deck_changed.emit()
		discard_changed.emit()
	return milled


func has_empty_strategy_zone() -> bool:
	for sz in strategy_zones:
		if sz.is_empty():
			return true
	return false


func get_empty_strategy_zone_indices() -> Array[int]:
	## The empty strategy zones: where a strategy card played by the Activate
	## action may go (rule 10.5.2.1.3).
	var empty: Array[int] = []
	for i in range(strategy_zones.size()):
		if strategy_zones[i].is_empty():
			empty.append(i)
	return empty


func get_strategy_zone_index_of(strategy_id: String) -> int:
	## The strategy zone holding the strategy card `strategy_id`, or -1.
	for i in range(strategy_zones.size()):
		if str(strategy_zones[i].get("id", "")) == strategy_id:
			return i
	return -1


func get_first_empty_strategy_zone_index() -> int:
	for i in range(strategy_zones.size()):
		if strategy_zones[i].is_empty():
			return i
	return -1


func ensure_strategy_zone_count(count: int) -> bool:
	## Grow the strategy zones to `count` (never shrinks), keeping the parallel
	## strategy_zone_stacks / strategy_zone_turn_placed arrays in step. New
	## zones start empty. Emits strategy_zones_changed and returns true when
	## zones were added.
	if strategy_zones.size() >= count:
		return false
	while strategy_zones.size() < count:
		strategy_zones.append({})
	while strategy_zone_stacks.size() < count:
		strategy_zone_stacks.append([])
	while strategy_zone_turn_placed.size() < count:
		strategy_zone_turn_placed.append(0)
	strategy_zones_changed.emit()
	return true


func count_strategies_in_play() -> int:
	var n: int = 0
	for sz in strategy_zones:
		if not sz.is_empty():
			n += 1
	return n


func has_any_strategy_in_play() -> bool:
	for sz in strategy_zones:
		if not sz.is_empty():
			return true
	return false


func get_cards_in_play() -> Array[Dictionary]:
	## Every card of each zone stack (covered ones included), the strategy
	## cards and the invading monster card — the cards that can carry
	## per-copy effect state (LastingModifier, ValueChange).
	var cards: Array[Dictionary] = []
	for zone_stack in zones:
		for card: Dictionary in zone_stack:
			cards.append(card)
	for strat in strategy_zones:
		if strat is Dictionary and not strat.is_empty():
			cards.append(strat)
	if not current_monster.is_empty():
		cards.append(current_monster)
	return cards


func has_strategy_in_play_matching(filter: Callable) -> bool:
	## "if you have a <Base> / a rank 1 strategy card in play": whether a
	## card in one of the strategy zones matches `filter` (never called with
	## an empty zone).
	for sz in strategy_zones:
		if not sz.is_empty() and filter.call(sz):
			return true
	return false


func get_monster_rank() -> int:
	return current_monster.get("rank", 1)


static func is_token(card: Dictionary) -> bool:
	## Returns true if the card is a token (has the TOKEN trait).
	var traits: Array = card.get("traits", [])
	return CardEnums.CardTrait.TOKEN in traits


func count_zone_tokens_by_id(token_id: String) -> int:
	## Count how many zones have a token with the given base ID as top card.
	## Compared via base_id: engine-created tokens carry the plain template id,
	## but deck-analysis boards stamp per-copy instance ids ("EBP02-T03_0_1").
	var count: int = 0
	for i in range(8):
		var top := get_zone_top_card(i)
		if not top.is_empty() and is_token(top) and CardUtils.base_id(top) == token_id:
			count += 1
	return count


func _reshuffle_discard() -> Array[Dictionary]:
	## Move the discard pile into the deck and shuffle. Returns the cards that were
	## moved (token/marker-filtered), so listeners can log/snapshot them. Returns an
	## empty array when there was nothing to reshuffle.
	if discard_pile.is_empty():
		return []
	# Safety: filter out tokens and engine-internal markers (e.g. RAGE-MARKER)
	# that leaked into the discard pile — they must never reach the deck.
	var deckable: Array[Dictionary] = []
	for card in discard_pile:
		if is_token(card):
			continue
		if card.get("card_type") == CardEnums.CardType.RAGE:
			continue
		deckable.append(card)
	main_deck.append_array(deckable)
	discard_pile.clear()
	main_deck.shuffle()
	deck_changed.emit()
	discard_changed.emit()
	discard_reshuffled.emit(deckable)
	return deckable
