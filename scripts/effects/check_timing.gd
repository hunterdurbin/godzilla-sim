class_name CheckTiming
extends RefCounted

## The single owner of check timing (10.4.3): rule actions, the standby pool,
## and which ability is currently resolving.
##
## A check timing (10.4.3.1–10.4.3.4) performs every rule action until none
## remain — the crush rule first (11.3, interrupt, 11.1.2.1), then illegal
## cards (11.4) — and then resolves the abilities in standby as ONE pool:
## after every ability rule actions run again; the turn player, if they have
## any abilities in standby, picks one of ALL of theirs (10.4.3.2), otherwise
## the non-turn player picks one of theirs (10.4.3.3); repeat until none
## remain (10.4.3.4). Abilities triggered while one resolves join the pool.
## At an All Together table "turn player, then non-turn player" — here and
## for the crush — is clockwise from the turn player (AT-6.3.1,
## hunterdurbin/godzilla-sim-issue-tracker#211 row 15).
##
## An effect that reaches "Then," performs the same rule actions once at that
## point (5.20.1.1, `perform_rule_actions` via EffectHandler.reach_then);
## its standby still waits for the check timing.
##
## Overload (11.5) has no step here: the engine performs it when a card is
## placed (docs/adr/0001-overload-at-placement.md) — a known deviation from
## 11.1.2.2, which performs it at the check timing. It only ever concerns
## battle-card zones: the engine never places a strategy card into a taken
## strategy zone (EnterZone.play_strategy refuses it), so the strategy-zone
## half of 11.5.1 cannot arise.
##
## Operations report what happened to TriggerDispatcher, which submits the
## watching abilities here (`submit`); nothing resolves on the spot. Each
## entry gets a submission sequence number, and the order-choice prompt
## lists a player's abilities in that order. Entries resolve at the next
## check timing — after the current action or phase step (TurnManager calls
## resolve, 10.4.4.1 / 7.x), or between two abilities of a running pass. Per 10.6.7 an entry resolves even after its
## card changes areas; only its still_applies gate drops it (10.6.3.2).
##
## Running an ability goes through run_effect: it marks the ability active
## (read-only via active_player_id / active_card).
##
## Dependencies (wired by EffectHandler.setup): game_state, the destroy
## module (crush), the leave module (11.4 illegal cards), and the facade
## `h` for what it owns — the order-choice prompt, the highlight signals,
## the GameEvents bus and the change finish (`h.change_finish`: the
## activation flight, an illegal strategy-zone card).

## open_ability_entry's `cause` for an ability resolved on the spot: the
## cause scope open now.
const CAUSE_OPEN := -2

var game_state: GameState
var destruction: DestructionEngine
var leave_zone: LeaveZone
var h: EffectHandler

## Player whose ability is currently resolving (-1 = none).
var active_player_id: int:
	get: return _active_player_id
## Card whose ability is currently resolving ({} = none).
var active_card: Dictionary:
	get: return _active_card

var _active_player_id: int = -1
var _active_card: Dictionary = {}

## The effect controller scope (hunterdurbin/godzilla-sim-issue-tracker#49):
## the player whose card's code is running now, and that card (-1 / {} =
## none: a rule, or no card code). Who caused a destroy, a discard from the
## hand, a monster move or a Rage reduction is read here — the
## "caused_by_opponent" gates (EBP03-004's Rage prevention included,
## hunterdurbin/godzilla-sim-issue-tracker#144), the effect log lines and
## EBP05-020's discard-return gate judge it
## (hunterdurbin/godzilla-sim-issue-tracker#141). Every engine site that runs
## card code opens it: run_effect (an ability resolving, so a standby entry
## resolves under its own controller) and each hook the engine calls outside it (an
## on_destroy resolved on the spot, a play cost, a Rage-reset replacement, a
## strategy-discard intercept, a destroy replacement; enforced by
## scripts/tools/check_effect_controller_scope.py; docs/adr/0008). Unlike active_player_id
## it is the innermost card code, not the innermost ability resolution. Rule
## operations (Crush, Overload, the Gain Rage / invasion cost discard, the
## start-phase Rage reset) are never an effect's, whatever scope is open:
## they name no controller.
var effect_controller_id: int:
	get: return _controller_id
var effect_controller_card: Dictionary:
	get: return _controller_card

var _controller_id: int = -1
var _controller_card: Dictionary = {}
## True while a standby pass is running.
var _in_resolution: bool = false
## Abilities submitted while a pass or an ability was running (10.4.3).
var _pending: Array = []

## Next submission sequence number (StandbyEntry.seq).
var _next_seq: int = 0

## The eid of the ability resolution entry run_effect last closed (-1 =
## none): the rule actions after it take its scope (hunterdurbin/godzilla-sim-issue-tracker#123 row 5).
var _last_resolution_eid: int = -1
## note_passive_stopped's lines this turn ("cause|card|kind"), one per cause.
var _stops_logged: Dictionary[String, bool] = {}
var _stops_turn: int = -1

## Snapshot state for the effect_stack_changed notification: the entry whose
## callback is executing and the rest of the live pool (alias of the live
## array — rows are composed fresh at each publish).
var _stack_active: StandbyEntry = null
var _stack_pool: Array = []
## True when submissions changed the stack since the last publish. submit
## only marks it; resolve() publishes once when it starts and the pass
## publishes between abilities.
var _stack_dirty: bool = false


func teardown() -> void:
	## Break the cycle back to the facade. Pending entries hold Callables that
	## capture effects/contexts. Idempotent.
	_pending.clear()
	_stack_pool = []
	_stack_active = null
	h = null
	destruction = null
	leave_zone = null
	game_state = null


# --- Active ability ---

## Announce that card_data's ability starts resolving (GameEvents.effect_resolving).
## Call at every site that STARTS a card-script resolution — not where an
## outer effect is restored after a nested one.
## scripts/tools/check_effect_resolution_notes.py enforces this.
func note_effect_resolving(player_id: int, card_data: Dictionary) -> void:
	if h != null and h.events != null and not card_data.is_empty():
		h.events.effect_resolving.emit(player_id, card_data)


## "Can only activate once per turn": record that `player_id`'s ability
## `once_per_turn_key` (TriggerMatch / StandbyEntry; "" = not such an
## ability) activates now. Playing a standby entry is the activation; so is
## an ability the engine resolves on the spot (Rage reset, a destroyed card's
## own on_destroy), so those paths call it too.
func note_ability_activated(player_id: int, once_per_turn_key: String) -> void:
	if not once_per_turn_key.is_empty():
		game_state.players[player_id].note_ability_activated(once_per_turn_key, game_state.turn_number)


## Announce that card_data's passive effect was applied and changed an
## outcome (GameEvents.passive_applied; `kind` is a GameEvents.PASSIVE_*
## constant). Call where the engine ACTS on the passive — a refused move, a
## kept discard pile, a term of the counter being resolved — never from a
## query: EffectQueries stays side-effect-free.
func note_passive_applied(player_id: int, card_data: Dictionary, kind: String) -> void:
	if passives_watched() and not card_data.is_empty():
		h.events.passive_applied.emit(player_id, CardUtils.base_id(card_data), kind)


## A continuous effect of card_data's stopped something: its line
## (GameLog.continuous_stop, in the cause scope open now — inside the action
## or ability it stopped; hunterdurbin/godzilla-sim-issue-tracker#123 row 22),
## then note_passive_applied. `kind` is one of GameEvents.STOP_KINDS. Call
## it where the engine applies the stop, never from a query. One line per
## card and kind within one cause: a prompt that leaves out three protected
## cards names their protector once. (A stop before a player action's own
## line, during its cost, sits at the level it is emitted at, like the cost
## lines: CauseScope.) `rank` > 0 names the original rank a per-card
## strategy lock stopped (EBP05-045; GameLog.continuous_stop).
func note_passive_stopped(player_id: int, card_data: Dictionary, kind: String, rank: int = 0) -> void:
	if card_data.is_empty():
		return
	if h != null:
		var cause := h.log_scope.current_cause()
		var key := "%d|%s|%s" % [cause, card_data.get("id", ""), kind]
		if _stops_turn != game_state.turn_number:
			_stops_turn = game_state.turn_number
			_stops_logged.clear()
		if cause < 0 or not _stops_logged.has(key):
			if cause >= 0:
				_stops_logged[key] = true
			h.log_message.emit(GameLog.continuous_stop(player_id, str(card_data.get("id", "")), kind, rank))
	note_passive_applied(player_id, card_data, kind)


## note_passive_applied for each passive term, {owner, source (base id),
## kind}: EffectQueries.get_counter_passive_terms / get_play_passive_terms.
func note_passive_terms(terms: Array) -> void:
	if not passives_watched():
		return
	for term: Dictionary in terms:
		h.events.passive_applied.emit(int(term["owner"]), str(term["source"]), str(term["kind"]))


## Whether anything listens to GameEvents.passive_applied (the bot sim):
## sites that must recompute a breakdown to name the sources skip that work
## otherwise (KAIJU rollouts run their own unwatched bus).
func passives_watched() -> bool:
	return h != null and h.events != null and h.events.passive_applied.get_connections().size() > 0


## {card_id, label} for the ability currently resolving ({} if none) — the
## UI shows this above effect prompt overlays. card_id is the base id; label
## matches the resolution-order choice option text.
func get_active_effect_summary() -> Dictionary:
	if _active_card.is_empty():
		return {}
	return {
		"card_id": CardUtils.base_id(_active_card),
		"label": CheckTiming.card_location_label(game_state, _active_player_id, _active_card),
	}


func has_active_effect() -> bool:
	return not _active_card.is_empty()


func has_pending() -> bool:
	## Abilities wait in standby for the next check timing. Not the whole
	## question while a pass runs: it holds the rest of its pool itself
	## (has_unresolved).
	return not _pending.is_empty()


func has_unresolved() -> bool:
	## Whether any ability is in standby or resolving, a running pass and its
	## pool included. False whenever the turn player may act: every action's
	## check timing drains the standby (10.4.4.1), and nothing outside an
	## action or a phase step submits to it, except the F4 board editor's
	## monster move (its crush waits for the next check timing). A victory
	## through invasion leaves its abilities in standby for good.
	return _in_resolution or has_active_effect() or has_pending()


func run_effect(player_id: int, card: Dictionary, callback: Callable, method: String = "") -> void:
	## Resolve one ability, logged inside the cause scope open now.
	await _run_ability(player_id, card, callback, method, CAUSE_OPEN, -1)


func _run_ability(player_id: int, card: Dictionary, callback: Callable, method: String,
		cause: int, from: int, keywords: Dictionary = {}, by_play: bool = false) -> void:
	## Resolve one ability: mark it active, open its ability resolution entry
	## (in `cause`, open_ability_entry; `by_play`: StandbyEntry.by_play),
	## announce it, await it, then restore
	## the ability that was active before (or clear). Abilities submitted
	## meanwhile queue for the next check timing.
	var saved_player_id: int = _active_player_id
	var saved_card: Dictionary = _active_card
	_active_player_id = player_id
	_active_card = card
	var eid := open_ability_entry(player_id, card, method, cause, from, keywords, by_play)
	note_effect_resolving(player_id, card)
	var saved_controller := open_controller(player_id, card)
	await callback.call()
	close_controller(saved_controller)
	close_ability_entry(eid)
	_last_resolution_eid = eid
	if saved_card.is_empty():
		_clear_active()
	else:
		_active_player_id = saved_player_id
		_active_card = saved_card


func open_controller(player_id: int, card: Dictionary) -> Dictionary:
	## `player_id`'s `card` starts running card code: open the effect
	## controller scope on it (effect_controller_id). Returns the scope it
	## replaces, for close_controller once the code returns — scopes nest.
	var saved := {"player_id": _controller_id, "card": _controller_card}
	_controller_id = player_id
	_controller_card = card
	return saved


func close_controller(saved: Dictionary) -> void:
	## The card code open_controller scoped returned: reopen `saved`.
	_controller_id = saved["player_id"]
	_controller_card = saved["card"]


func open_ability_entry(player_id: int, card: Dictionary, method: String, cause: int = CAUSE_OPEN,
		from: int = -1, keywords: Dictionary = {}, by_play: bool = false) -> int:
	## An ability of `card` starts resolving: open its ability resolution
	## entry (GameLog.ability_resolved, GLOSSARY) and its cause scope
	## (ADR 0007). `cause` is the scope it belongs in — a standby entry's
	## captured StandbyEntry.cause, or CAUSE_OPEN for an ability resolved on
	## the spot — and `from` the entry that triggered it; `keywords` the
	## condition keywords that gated it (TriggerMatch.keywords). Returns the
	## entry's eid for close_ability_entry (-1 without a handler).
	## Settles a Change.activation first (ChangeFinish, ADR 0013): its card
	## flight, CardFlight.CAUSE_ACTIVATE from = to = where `card` sits, marked
	## KEY_BY_PLAY when `by_play`: its card's own play set the ability off
	## (`_settle_activation`).
	if h == null:
		return -1
	_settle_activation(player_id, card, by_play)
	var scope := h.log_scope
	return scope.open_resolution(GameLog.ability_resolved(player_id, str(card.get("id", "")), method, keywords),
			scope.current_cause() if cause == CAUSE_OPEN else cause, from)


func _settle_activation(player_id: int, card: Dictionary, by_play: bool) -> void:
	## The resolving ability's card is showcased where it sits and returns
	## there: one ACTIVATION change settled (Change.activation, a
	## CAUSE_ACTIVATE flight from = to;
	## hunterdurbin/godzilla-sim-issue-tracker#239 row 4). Its master's side
	## is looked at first: monster cards carry no per-copy id, so both seats
	## may hold the same one. A card on no board place (in the resolution
	## area) or in a hidden area (a hand, a deck) flies nothing.
	if game_state == null or h.change_finish == null:
		return
	var id := str(card.get("id", ""))
	var at: Dictionary = {}
	if player_id >= 0 and player_id < game_state.players.size():
		at = LogPlace.index_all([game_state.players[player_id]]).get(id, {})
	if at.is_empty():
		at = LogPlace.index_all(game_state.players).get(id, {})
	if LogPlace.is_hidden_area(at):
		return # a card in a hand or deck shows nothing on the board
	if not at.is_empty():
		h.change_finish.settle(ChangeFinish.Change.activation(card, at, by_play))


func close_ability_entry(eid: int, drop_if_empty: bool = false) -> void:
	## The ability open_ability_entry opened finished resolving
	## (`drop_if_empty`: CauseScope.close_resolution).
	if h != null and eid >= 0:
		h.change_finish.log_waiting_shuffle(eid)
		h.log_scope.close_resolution(eid, drop_if_empty)


func _clear_active() -> void:
	# Defensive: emit unhighlight when clearing, in case the leaf function that
	# emitted the matching highlight didn't reach its own unhighlight call.
	# UI side is idempotent — clearing an already-clear highlight is a no-op.
	if _active_player_id >= 0:
		var card_id: String = _active_card.get("id", "")
		if not card_id.is_empty():
			h.effect_card_unhighlighted.emit(_active_player_id, card_id)
	_active_player_id = -1
	_active_card = {}


# --- Check timing: rule actions (10.4.3.1, 11.x) ---

func resolve() -> void:
	## Perform a check timing (10.4.3): resolve all rule actions (10.4.3.1,
	## 11.1.2 — interrupt crush first, repeated until none remain), then play
	## every ability in standby as one pool (10.4.3.2–10.4.3.4).
	## When a standby pass is already running (this check timing sits between
	## two of its abilities) or an ability is resolving, only the rule actions
	## run: their abilities join the standby the running pass drains.
	perform_rule_actions()
	if _in_resolution or has_active_effect():
		return
	_last_resolution_eid = -1
	if _stack_dirty:
		_publish_stack()
	await _run_pass()
	# Rage markers a decrease left for its triggers to claim (EBP04-089) last
	# only until those triggers resolved: drop the unclaimed ones.
	for player in game_state.players:
		player.clear_pending_rage_markers()


func perform_rule_actions() -> void:
	## 10.4.3.1: every rule action until none remain; the abilities they
	## trigger enter standby. Runs at each check timing (resolve, and before
	## every ability of a pass) and when an effect reaches "Then,"
	## (5.20.1.1, EffectHandler.reach_then) — the one point mid-effect where
	## the non-interrupt rule actions (11.1.2.2) are performed.
	var changed := true
	while changed:
		changed = false
		# Interrupt rule actions first (11.1.2.1): crush rule (11.3)
		if not _crush_every_player().is_empty():
			changed = true
		# Non-interrupt rule actions, performed simultaneously (10.4.3.1):
		# every seat, in seat order.
		for pid in range(game_state.seat_count()):
			if _resolve_illegal_cards(game_state.players[pid]):
				changed = true


func crush_now(player_id: int = -1) -> Dictionary[int, DestructionEngine.Outcome]:
	## Perform the crush rule (11.3, an interrupt rule action, 11.1.2.1) now:
	## destroy the battle card sharing a zone with the monster, for one
	## player, or for every player with the turn player first (11.1.2.1.1;
	## clockwise at All Together, _crush_every_player) when player_id < 0.
	##
	## The zone-write hook: every engine operation that writes a player's
	## zones or monster position (EnterZone, CardMover, MonsterMover,
	## DestructionEngine) ends with crush_now(<that player>) — a monster
	## step with crush_now() (both, turn player first) — after it has
	## reported its own event to TriggerDispatcher, whether or not an
	## ActionHandler is wired. 11.1.2.1: "Interrupt type rule actions are
	## performed regardless of the check timing when any player fulfills the
	## conditions at any point of the game. If that point is in the middle of
	## performing another process, supend that process, perform the rule
	## action, and then continue with performing that process." 11.3.2: "The
	## crush and destroy process is performed when there is a battle card in
	## the same zone as any invading monster." The hook runs after the
	## operation's report, not inside the PlayerState mutator, because the
	## move's own abilities trigger on the move itself: the "monster
	## advances" abilities of a card about to be crushed see the zone before
	## the crush.
	## scripts/tools/check_zone_write_crush.py holds every engine zone write
	## to this hook. State restores (GameSerializer, StateCodec), hypothetical
	## states (MaxCounterState, bot planning) and the F4 board editor write
	## PlayerState fields outside play and do not crush (the board editor
	## calls this for a monster move only).
	##
	## The crushed cards' leave-play, crush and <Revenge> abilities
	## enter standby and wait for the next check timing.
	## Returns each crushed player's destroy outcome, by player id — a
	## player missing had nothing crushed; `replaced` marks a card a
	## replacement effect saved (left the zone, not <Destroy>ed, 10.2.1.3).
	## MonsterMover reads it for <When invading>'s crush_destroyed_battle_card.
	## Emits battle_card_crushed (GameEvents).
	if player_id < 0:
		return _crush_every_player()
	var crushed: Dictionary[int, DestructionEngine.Outcome] = {}
	var outcome := _check_crush_for_player(player_id)
	if outcome:
		crushed[player_id] = outcome
	return crushed


func _crush_every_player() -> Dictionary[int, DestructionEngine.Outcome]:
	## Crush for the turn player, then the non-turn player (11.1.2.1.1); at
	## an All Together table, clockwise from the turn player (AT-6.3.1,
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 15).
	## Returns each crushed player's destroy outcome (empty: no card left
	## the field).
	var crushed: Dictionary[int, DestructionEngine.Outcome] = {}
	for pid in game_state.seat_order_from(game_state.current_player_id):
		var outcome := _check_crush_for_player(pid)
		if outcome:
			crushed[pid] = outcome
	return crushed


func _check_crush_for_player(player_id: int) -> DestructionEngine.Outcome:
	## Crush this player's battle card sharing a zone with their monster: the
	## zone's top card, when it is a battle card (11.3.3). Returns the
	## destroy's outcome, or null when nothing was crushed.
	var player := game_state.players[player_id]

	# Monsters and battle cards occupy the SAME player's zones.
	# 11.3.2: "The crush and destroy process is performed when there is a
	# battle card in the same zone as any invading monster." 11.3.3: "if a
	# battle card you are the master of occupies the same zone as any
	# invading monster, destroy (5.12) that battle card." Only the top card
	# of the stack is in the zone — Q163: "Cards stacked underneath are not
	# considered to be in the zone." — so the zone crushes when that card is
	# a battle card. A strategy or monster card on top is not crushed: it is
	# an illegal card (11.4.1), discarded by _resolve_illegal_cards with the
	# stack under it.
	var monster_zone_idx: int = player.monster_zone - 1  # 0-indexed
	if monster_zone_idx < 0 or monster_zone_idx >= 8:
		return null
	if not player.zone_has_battle_card(monster_zone_idx):
		return null
	# Crush is <Destroy> (11.3.3): the destroy module applies replacements
	# and submits the abilities it triggers (leave-play, on_destroy, crush,
	# <Revenge>, destroyed watchers).
	return destruction.destroy(player, monster_zone_idx, DestructionEngine.Cause.CRUSH)


func _resolve_illegal_cards(player: PlayerState) -> bool:
	## Rule 11.4 - Illegal Cards (non-interrupt rule action).
	## A strategy or monster card on top of a zone's stack → discard, with
	## the stack under it (a Leave, its line handed to the Leave's settle).
	## Non-strategy cards in strategy zones → discard (Change.stack_discarded:
	## no Leave, nothing reported, settled after the write: ChangeFinish, ADR
	## 0013). Each flies there (CardFlight.CAUSE_ILLEGAL_CARD).
	var changed := false

	# 11.4.1: "If any zone has strategy cards that are not stacked under
	# another card or monster cards that are not a part of an invading
	# monster, ... place that card in its owner's discard pile." Only the top
	# card is not stacked under another card (the invading monster is the
	# monster stack, never a zone card).
	for i in range(8):
		if player.is_zone_empty(i):
			continue
		var top_card := player.get_zone_top_card(i)
		if CardUtils.is_strategy(top_card) or CardUtils.is_monster(top_card):
			leave_zone.leave(player.player_id, i, LeaveZone.Destination.DISCARD, CardFlight.CAUSE_ILLEGAL_CARD,
					GameLog.illegal_card_discarded(player.player_id, top_card.get("id", ""), i))
			changed = true

	# Check strategy zones: non-strategy cards are illegal
	for i in range(2):
		if player.strategy_zones[i].is_empty():
			continue
		if player.strategy_zones[i].get("card_type") != CardEnums.CardType.STRATEGY:
			var illegal := player.clear_strategy_zone(i)
			CardMover.banish_or_discard(player, [illegal])
			# A token is banished (9.1.4.2): stack_discarded logs no line for it.
			h.change_finish.settle(ChangeFinish.Change.stack_discarded(player.player_id, [illegal],
					LogPlace.location(player.player_id, LogPlace.AREA_STRATEGY, i), CardFlight.CAUSE_ILLEGAL_CARD,
					GameLog.strategy_left(player.player_id, illegal.get("id", ""))))
			changed = true

	return changed


# --- Standby (10.4.3.2–10.4.3.4, 10.6) ---

func submit(entries: Array) -> void:
	## Submit StandbyEntry abilities to standby (10.6.2). Callers:
	## TriggerDispatcher's trigger_* functions (and tests). Nothing resolves
	## on the spot: they wait for the next check timing — the one after the
	## current action or phase step (resolve), or, inside a running pass, the
	## one after the ability now resolving. Per 10.6.7 an entry still resolves
	## after its card changes areas; only its still_applies gate can drop it
	## (10.6.3.2). Stamps each entry's submission sequence number and marks
	## the stack changed; GameEvents.effect_stack_changed is published when
	## resolve() starts and between abilities, not here.
	if entries.is_empty():
		return
	# Cause scope (ADR 0007): the entry belongs to the action or resolution
	# open now, triggered by the last entry emitted inside it.
	var cause := h.log_scope.standby_cause() if h != null else -1
	var from := h.log_scope.trigger_entry() if h != null else -1
	for e: StandbyEntry in entries:
		e.seq = _next_seq
		_next_seq += 1
		e.cause = cause
		e.from = from
	_pending.append_array(entries)
	_stack_dirty = true


func _run_pass() -> void:
	## Play the abilities in standby as one pool until none remain
	## (10.4.3.2–10.4.3.4), performing rule actions before each one
	## (10.4.3.1). May prompt (choose_option via select_choice) when a player
	## has 2+ abilities in the pool.
	if _pending.is_empty():
		return
	_in_resolution = true
	var pool: Array = []
	_stack_pool = pool

	while true:
		# 10.4.3.1: perform rule actions. Abilities they trigger (crush) join
		# the pool below, with everything submitted meanwhile. After an
		# ability they take its scope: they follow from its effect
		# (hunterdurbin/godzilla-sim-issue-tracker#123 row 5, ADR 0005).
		var rule_scope := _last_resolution_eid
		if rule_scope >= 0 and h != null:
			h.log_scope.push(rule_scope)
		perform_rule_actions()
		if rule_scope >= 0 and h != null:
			h.log_scope.pop(rule_scope)
		_merge_pending(pool)

		# 10.6.3.2: an ability in standby that can no longer be played ceases
		# to exist — drop it before the order prompt so it never shows as a no-op.
		_drop_inapplicable(pool)
		if pool.is_empty():
			break

		# 10.4.3.2 / 10.4.3.3: turn player first, else non-turn player.
		var entry: StandbyEntry = await _choose_entry(_next_chooser(pool), pool)

		# Keep the chosen entry visible as "resolving" through any nested
		# prompts its callback opens.
		_stack_active = entry
		_publish_stack()

		# "Can only activate once per turn": playing it is the activation.
		note_ability_activated(entry.player_id, entry.once_per_turn_key)
		await _run_ability(entry.player_id, entry.card, entry.callback, entry.method,
				entry.cause, entry.from, entry.keywords, entry.by_play)

		_stack_active = null
		_publish_stack()

	_in_resolution = false
	_stack_active = null
	_stack_pool = []
	_publish_stack()


static func card_location_label(state: GameState, player_id: int, card_data: Dictionary) -> String:
	## Return a display label like "Card Name (Zone 3)" for standby choice prompts.
	return card_location_ref(state, player_id, card_data)["label"]


static func card_location_ref(state: GameState, player_id: int, card_data: Dictionary) -> Dictionary:
	## Locate a card's current position as a structured ref for the UI:
	## { player_id, kind: "monster"|"zone"|"strategy"|"discard"|"", index,
	##   instance_id, base_id, label, covered }. index is 0-based (-1 when kind
	## has no index). covered = the card sits under its zone's top card (an
	## ability already in standby still resolves after its card is evolved
	## over, 10.6.7). Uses a temporary marker key to find the exact dictionary
	## reference, since multiple cards can share the same ID (e.g. tokens).
	var player := state.players[player_id]
	var card_name: String = card_data.get("name", "Unknown")
	var ref := {
		"player_id": player_id,
		"kind": "",
		"index": -1,
		"instance_id": card_data.get("id", ""),
		"base_id": CardUtils.base_id(card_data),
		"label": card_name,
		"covered": false,
	}
	if not player.current_monster.is_empty() and player.current_monster.get("id", "") == card_data.get("id", ""):
		ref["kind"] = "monster"
		ref["label"] = card_name + " (Monster)"
		return ref
	var _marker := "__ref_marker"
	card_data[_marker] = true
	for i in range(8):
		var top := player.get_zone_top_card(i)
		if not top.is_empty() and top.has(_marker):
			card_data.erase(_marker)
			ref["kind"] = "zone"
			ref["index"] = i
			ref["label"] = card_name + " (Zone %d)" % (i + 1)
			return ref
	for i in range(8):
		for under in player.get_zone_stack(i).slice(1):
			if under.has(_marker):
				card_data.erase(_marker)
				ref["kind"] = "zone"
				ref["index"] = i
				ref["covered"] = true
				ref["label"] = card_name + " (Zone %d, covered)" % (i + 1)
				return ref
	for i in range(player.strategy_zones.size()):
		if not player.strategy_zones[i].is_empty() and player.strategy_zones[i].has(_marker):
			card_data.erase(_marker)
			ref["kind"] = "strategy"
			ref["index"] = i
			ref["label"] = card_name + " (Strategy %d)" % (i + 1)
			return ref
	for discard_card in player.discard_pile:
		if discard_card.has(_marker):
			card_data.erase(_marker)
			ref["kind"] = "discard"
			ref["label"] = card_name + " (Discard)"
			return ref
	card_data.erase(_marker)
	return ref


func _choose_entry(player_id: int, pool: Array) -> StandbyEntry:
	## Remove and return the ability `player_id` resolves next. Playing is
	## compulsory (10.6.3.1); with several, the player chooses which. The
	## options list them in submission order (StandbyEntry.seq). Copies of
	## one ability (shared copy_key, Q381) are listed once; picking it
	## resolves its earliest copy, and the pool is offered again after, so
	## another ability can still go between copies. Only copies of one
	## ability pending → no prompt. Copies whose copy_variant differs (a
	## <When Invading> copy that plays differently on its step) are listed
	## apart.
	var indices: Array[int] = []
	var listed_keys: Dictionary = {}
	var by_seq: Array[int] = []
	for i in range(pool.size()):
		if pool[i].player_id == player_id:
			by_seq.append(i)
	by_seq.sort_custom(func(a: int, b: int) -> bool: return pool[a].seq < pool[b].seq)
	for i in by_seq:
		var key: String = pool[i].copy_key
		if not key.is_empty():
			key += "|" + _variant_of(pool[i])
		if not key.is_empty():
			if listed_keys.has(key):
				continue
			listed_keys[key] = true
		indices.append(i)
	if indices.size() == 1:
		return pool.pop_at(indices[0])

	# Publish the pool as pending so the stack UI shows it during the prompt.
	_stack_active = null
	_publish_stack()

	var options: Array[String] = []
	var option_card_ids: Array[String] = []
	var source_refs: Array[Dictionary] = []
	for i in indices:
		var e: StandbyEntry = pool[i]
		var ref := card_location_ref(game_state, e.player_id, e.card)
		options.append(_entry_label(e, ref["label"], pool))
		option_card_ids.append(CardUtils.base_id(e.card))
		source_refs.append(ref)
	h.choice_source_refs = source_refs
	var chosen: int = await h.select_choice(player_id, options, "STR_EFF_CHOOSE_ABILITY", option_card_ids)
	if chosen < 0 or chosen >= indices.size():
		chosen = 0
	return pool.pop_at(indices[chosen])


func _entry_label(entry: StandbyEntry, label: String, pool: Array) -> String:
	## `label` plus an ability marker when `pool` holds an entry of the same
	## card instance for a DIFFERENT printed ability (a card with several
	## abilities triggering at once), so the player can tell them apart.
	## Copies of one ability (Q381) get none: the marker would not help.
	## Copies of one ability listed apart because they play differently
	## (another entry shares the copy_key with a different copy_variant)
	## get their variant appended ("other step" for the one with none).
	for other: StandbyEntry in pool:
		if other.ability != entry.ability and other.card.get("id", "") == entry.card.get("id", "") \
				and other.player_id == entry.player_id:
			label = PromptText.of("STR_EFF_ABILITY_LABEL_FMT", [label, entry.ability + 1])
			break
	if entry.copy_key.is_empty():
		return label
	var variant := _variant_of(entry)
	for other: StandbyEntry in pool:
		if other != entry and other.player_id == entry.player_id \
				and other.copy_key == entry.copy_key and _variant_of(other) != variant:
			var shown: String = variant if not variant.is_empty() else "STR_EFF_COPY_VARIANT_OTHER"
			return PromptText.of("STR_EFF_COPY_VARIANT_FMT", [label, shown])
	return label


static func _variant_of(entry: StandbyEntry) -> String:
	## What sets this copy's play apart from its ability's other copies
	## (CardEffect.when_invading_copy_variant): "" when it plays alike.
	return str(entry.copy_variant.call()) if entry.copy_variant.is_valid() else ""


func _merge_pending(pool: Array) -> void:
	## Move abilities that entered standby while the pool was busy into it.
	if _pending.is_empty():
		return
	pool.append_array(_pending)
	_pending = []


func _next_chooser(pool: Array) -> int:
	## The player who plays the next ability of the non-empty `pool`: the
	## turn player if they have one (10.4.3.2), else the non-turn player
	## (10.4.3.3); at an All Together table, the first seat with one,
	## clockwise from the turn player (AT-6.3.1,
	## hunterdurbin/godzilla-sim-issue-tracker#211 row 15). Within that
	## player's abilities, they choose (_choose_entry).
	for pid in game_state.seat_order_from(game_state.current_player_id):
		if _has_entries_for(pool, pid):
			return pid
	push_error("CheckTiming: no seat has an ability in the pool")
	return (pool[0] as StandbyEntry).player_id


static func _has_entries_for(pool: Array, player_id: int) -> bool:
	for e: StandbyEntry in pool:
		if e.player_id == player_id:
			return true
	return false


func _publish_stack() -> void:
	## Emit the current pending-effect stack (resolving entry first) via
	## GameEvents so the UI can keep the player informed mid-resolution.
	## Pure notification — nothing awaits it; no-op without a wired bus.
	_stack_dirty = false
	if h == null or h.events == null:
		return
	var rows: Array = []
	if _stack_active != null:
		rows.append(_stack_row(_stack_active, "resolving"))
	for e: StandbyEntry in _stack_pool:
		rows.append(_stack_row(e, "pending"))
	for e: StandbyEntry in _pending:
		rows.append(_stack_row(e, "pending"))
	h.events.effect_stack_changed.emit(rows)


func _stack_row(entry: StandbyEntry, status: String) -> Dictionary:
	var loc := card_location_ref(game_state, entry.player_id, entry.card)
	var all: Array = _stack_pool + _pending
	if _stack_active != null:
		all.append(_stack_active)
	return {
		"player_id": entry.player_id,
		"base_id": loc["base_id"],
		"label": _entry_label(entry, loc["label"], all),
		"status": status,
		"location": loc,
	}


static func _drop_inapplicable(entries: Array) -> void:
	## Remove (in place) entries whose still_applies gate reports false at
	## resolution time (10.6.3).
	for i in range(entries.size() - 1, -1, -1):
		if not (entries[i] as StandbyEntry).applies():
			entries.remove_at(i)
