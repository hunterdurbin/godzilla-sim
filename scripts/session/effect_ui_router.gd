class_name EffectUIRouter
extends Node

## Owns the dispatch of the gallery prompts (deck search, card select, deck
## arrange, rank-up, reveal) from SignalPlayerInput to whatever overlay the
## scene registers.
##
## Workflow:
##   1. The scene registers a handler per gallery key BEFORE the session
##      starts: effect_router.register_handler("deck_search", overlay.show_prompt)
##      and installs `answer_sink`.
##   2. The router self-binds on GameSession.session_started, for the keys
##      that have a registered handler.
##   3. For local-player prompts the handler is called with the request args
##      plus a resolve callback as the LAST arg. The resolve callback turns the
##      overlay's answer into an ANSWER BoardIntent (`seat` = the prompted
##      seat, `prompt` = the key's MatchCommands `resolve_<kind>` name,
##      `value` = the payload) and hands it to `answer_sink` — the board's
##      BoardInputRouter, which asks its IntentPolicy and sends it through
##      MatchCommands (ADR 0009,
##      hunterdurbin/godzilla-sim-issue-tracker#183). The overlay passes,
##      after its answer, a `close` Callable that hides it: the router runs it
##      (and hides the ability banner) only once the policy accepts the
##      answer, so a refused answer leaves the overlay and banner up
##      (hunterdurbin/godzilla-sim-issue-tracker#184).
##      The callback returns whether the answer was accepted.
##   4. Automated-seat prompts are skipped (GameSession.is_automated_seat:
##      the bot answers via its own listeners, a lesson's scripted seat via
##      the lesson script);
##      remote-player prompts are RPC'd to the right peer via MultiplayerSync.
##
## The board prompts (choice, hand discard, hand card, zone(s), strategy)
## are BoardAsks asks on a GameBoard (hunterdurbin/godzilla-sim-issue-tracker#259),
## bound here on every board with `board_asks`: a remote seat's goes to its
## peer, a local seat's to `open_board_ask`, which plays the off-turn cue
## when the kind cues and hands the key to `board_asks.open_kind` (BoardAsks
## builds the ask); the client port opens one RPC'd to this peer through it
## too (hunterdurbin/godzilla-sim-issue-tracker#278).
## The dedicated server (`bind_all_prompts`) has no UI and forwards every
## prompt to the seat's peer (§ Board-prompt forwarders).
##
## Handler signatures (resolve callback always last) and ANSWER values; every
## resolve_cb also takes the overlay's `close: Callable` last and returns bool:
##   "deck_search":    (matching, all_cards, prompt, allow_skip, decline, resolve_cb)
##                      resolve_cb takes (Dictionary selected card ({} = skip,
##                      PlayerInput.DECLINED_SEARCH = "don't evolve"), close)
##                      value: that Dictionary
##   "deck_arrange":   (cards, prompt, resolve_cb)
##                      resolve_cb takes (Array keep, Array discard, close)
##                      value: {"keep": Array[Dictionary], "discard": Array[Dictionary]}
##   "card_select":    (matching, all_cards, prompt, min, max, resolve_cb)
##                      resolve_cb takes (Array selected cards ([] = skip), close)
##                      value: Array[Dictionary]
##   "cards_revealed": (cards, title, resolve_cb)
##                      resolve_cb takes (close) — call on dismiss
##                      value: null
##   "monster_rankup": (monsters, valid_indices, prompt, resolve_cb)
##                      resolve_cb takes (int chosen index, close)
##                      value: that int
## A board ask (`_BOARD_ASK_KEYS`) has no handler and no resolve callback:
## `open_board_ask(key, seat, args)` has BoardAsks build and open it
## (`open_kind`), and the ask answers through BoardInputRouter itself.
## `args`, after the seat:
##   "strategy_target": (target_player_id, valid_indices, prompt, source_id)
##   "zone_target": (target_player_id, valid_zones, prompt, allow_skip,
##                   card_id, source_id)
##   "zones_target": (target_player_id, valid_zones, count, up_to, prompt,
##                    source_id, constraints)
##   "hand_card_selection": (valid_indices, prompt, allow_skip, source_id)
##   "hand_discard": (count, source_id)
##   "choice": (options, prompt, card_ids, source_refs)

const _GALLERY_KEYS := ["deck_search", "deck_arrange", "card_select", "cards_revealed", "monster_rankup"]
## Board prompts served by the board's asks (no ability banner RPC): the
## keys bound here and opened with `open_board_ask`. Each is a kind of
## `board_asks` (its `open_kind` builds the ask, its `cues_off_turn` says
## whether the kind cues; hunterdurbin/godzilla-sim-issue-tracker#278).
const _BOARD_ASK_KEYS := ["strategy_target", "zone_target", "zones_target",
		"hand_card_selection", "hand_discard", "choice"]

## BoardIntent.source of each gallery answer (diagnostic only).
const _ANSWER_SOURCES := {
	&"deck_search": &"deck_search_overlay",
	&"deck_arrange": &"deck_arrange_overlay",
	&"card_select": &"card_select_overlay",
	&"cards_revealed": &"reveal_overlay",
	&"monster_rankup": &"rankup_overlay",
}

var session: GameSession
var multiplayer_sync: MultiplayerSync

## Connection context (host identity + seat map). Defaults to the
## NetworkManager-backed singleton view; a dedicated-server room injects its
## own per-room context before the node enters the tree.
var net: NetContext = NetContext.new()

## Set by the scene to its card-zoom display function. Overlays use this for
## right-click / long-press / double-click zoom.
## Signature: (card_data: Dictionary, play_cost_modifier: int) -> void
var card_zoom_request: Callable = Callable()

## Pre-RPC hook — flush the buffered state broadcast so the remote peer has
## fresh state before the prompt shows.
var on_pre_remote_dispatch: Callable = Callable()

## Records the in-flight prompt for reconnect/resync replay.
## Signature: (method: String, args: Array, player_id: int) -> void
var on_pending_interaction: Callable = Callable()

## Optional translator for prompt text (defaults to TranslationServer).
var translate_prompt: Callable = Callable()

## View-board hook: the overlay calls this with itself so the scene can stash
## it, hide it, and re-show it later. Signature: (overlay: Control) -> void
var on_view_board_request: Callable = Callable()

## Active-ability banner hooks: shown above gallery prompts while an ability
## resolves. Signatures: show(card_id: String, label: String), hide().
var ability_banner_show: Callable = Callable()
var ability_banner_hide: Callable = Callable()

## Banner data for the prompt currently shown on THIS peer when it arrived
## via RPC (client peers have no effect handler to ask).
var _remote_banner: Dictionary = {}

## Where a gallery answer goes: the scene installs its BoardInputRouter's
## `submit`. Signature: (intent: BoardIntent, before_run: Callable) -> bool —
## `before_run` (the overlay's close) runs only when the intent is accepted.
var answer_sink: Callable = Callable()

## In-game "stacked" gallery preference, shared by all card-grid overlays
## (initialized from GameSettings by the scene, remembered for the match).
var match_stacked_view: bool = true

var is_multiplayer: bool = false

## Dedicated server: connect every prompt signal even without registered
## handlers (there is no local UI — every prompt routes to a remote peer).
var bind_all_prompts: bool = false

## The board's open ask (a GameBoard's BoardAsks), where `open_board_ask`
## opens a board prompt. Set by the scene before the session starts; null on
## a board with no asks (the dedicated server), which leaves the board
## prompts unbound. Duck-typed — the router (logic layer) names no
## presentation class; what it calls:
##   open_kind(kind: String, seat: int, args: Array) -> void
##   cues_off_turn(kind: String) -> bool
var board_asks: Node

## Plays the action-required cue (`_cue_if_off_turn`): SfxManager's sound;
## a unit test records it instead.
var play_cue: Callable = _play_action_required

var _handlers: Dictionary = {}
## Gallery key -> Callable() that hides its overlay unanswered
## (`register_closer`).
var _closers: Dictionary = {}
## The gallery prompts shown on this board and not yet answered through it,
## one per key: key -> {"seat", "token"} (`_note_gallery_shown`). Per key, so
## a stale prompt still closes when another kind's shows in the same frame.
var _gallery_open: Dictionary = {}
var _gallery_token: int = 0


func _ready() -> void:
	var session_node := get_parent()
	if session_node is GameSession:
		session = session_node
		session.session_started.connect(_bind)
		session.match_reset.connect(_on_match_reset)
	else:
		push_error("[EffectUIRouter] Must be a child of GameSession.")
	multiplayer_sync = get_node_or_null("../MultiplayerSync")


## Register a Callable that knows how to display a given prompt locally.
## Must be called before the session starts (or before the next rematch).
func register_handler(key: String, handler: Callable) -> void:
	if not _GALLERY_KEYS.has(key):
		push_warning("[EffectUIRouter] Unknown handler key: %s" % key)
	_handlers[key] = handler


## Hide a gallery overlay the engine moves past (`_on_decision_settled`) on
## `pin`'s `decision_settled`; the session's input on `_bind`. Idempotent.
func watch_decisions(pin: SignalPlayerInput) -> void:
	if not pin.decision_settled.is_connected(_on_decision_settled):
		pin.decision_settled.connect(_on_decision_settled)


## Register how to hide gallery `key`'s overlay unanswered, for a prompt the
## engine has moved past (`_on_decision_settled`). Optional: a key without
## one leaves its overlay as it is.
func register_closer(key: String, closer: Callable) -> void:
	_closers[key] = closer


## Connect request signals for every registered key and, with `board_asks`,
## every board ask key (every key on the dedicated server). Idempotent; runs
## on session_started (initial start and every rematch). A key without a
## registered handler stays unconnected (a board with no UI for it).
func _bind() -> void:
	is_multiplayer = net.is_multiplayer()
	if not session.is_running():
		return # Client peer: prompts arrive via MultiplayerSync RPCs

	var pin: SignalPlayerInput = session.player_input
	var signal_map := {
		"deck_search": [pin.deck_search_requested, _on_deck_search_requested],
		"deck_arrange": [pin.deck_arrange_requested, _on_deck_arrange_requested],
		"card_select": [pin.card_select_requested, _on_card_select_requested],
		"choice": [pin.choice_requested, _on_choice_requested],
		"cards_revealed": [pin.cards_revealed_requested, _on_cards_revealed_requested],
		"monster_rankup": [pin.monster_rankup_requested, _on_monster_rankup_requested],
		"hand_discard": [pin.hand_discard_requested, _on_hand_discard_requested],
		"hand_card_selection": [pin.hand_card_selection_requested, _on_hand_card_selection_requested],
		"zone_target": [pin.zone_target_requested, _on_zone_target_requested],
		"zones_target": [pin.zones_target_requested, _on_zones_target_requested],
		"strategy_target": [pin.strategy_target_requested, _on_strategy_target_requested],
	}
	var keys := signal_map.keys() if bind_all_prompts else _handlers.keys()
	if board_asks != null and not bind_all_prompts:
		keys.append_array(_BOARD_ASK_KEYS)
	for key in keys:
		if not signal_map.has(key):
			continue
		var sig: Signal = signal_map[key][0]
		var cb: Callable = signal_map[key][1]
		if not sig.is_connected(cb):
			sig.connect(cb)
	watch_decisions(pin)

	# Dedicated server only: mirror the pending-effect stack to every client.
	# Local boards (solo / P2P host) broadcast it themselves via
	# EffectStackPanel, which doesn't exist on the headless server.
	if bind_all_prompts and session.events:
		if not session.events.effect_stack_changed.is_connected(_on_effect_stack_changed):
			session.events.effect_stack_changed.connect(_on_effect_stack_changed)
	# Same for effect zone and card highlights: on a board's host,
	# EffectHighlightController sends them itself (through send_to_peers), so
	# mirroring them here too would send each one twice.
	if bind_all_prompts and session.effect_handler:
		var eh: EffectHandler = session.effect_handler
		if not eh.effect_zone_highlighted.is_connected(_on_effect_zone_highlighted):
			eh.effect_zone_highlighted.connect(_on_effect_zone_highlighted)
		if not eh.effect_zone_unhighlighted.is_connected(_on_effect_zone_unhighlighted):
			eh.effect_zone_unhighlighted.connect(_on_effect_zone_unhighlighted)
		if not eh.effect_card_highlighted.is_connected(_on_effect_card_highlighted):
			eh.effect_card_highlighted.connect(_on_effect_card_highlighted)
		if not eh.effect_card_unhighlighted.is_connected(_on_effect_card_unhighlighted):
			eh.effect_card_unhighlighted.connect(_on_effect_card_unhighlighted)


func _on_effect_zone_highlighted(pid: int, zone_index: int) -> void:
	for peer_id in net.peer_player_map:
		RpcLogger.log_send("effect_zone_highlighted", 8)
		multiplayer_sync._rpc_effect_zone_highlighted.rpc_id(peer_id, pid, zone_index)


func _on_effect_zone_unhighlighted(pid: int, zone_index: int) -> void:
	for peer_id in net.peer_player_map:
		RpcLogger.log_send("effect_zone_unhighlighted", 8)
		multiplayer_sync._rpc_effect_zone_unhighlighted.rpc_id(peer_id, pid, zone_index)


## Card highlights are public, like zone highlights: every client lights the
## resolving card (the dedicated server sent none before
## hunterdurbin/godzilla-sim-issue-tracker#275).
func _on_effect_card_highlighted(pid: int, card_id: String) -> void:
	multiplayer_sync.send_to_peers(multiplayer_sync._rpc_effect_card_highlighted, [pid, card_id])


func _on_effect_card_unhighlighted(pid: int, card_id: String) -> void:
	multiplayer_sync.send_to_peers(multiplayer_sync._rpc_effect_card_unhighlighted, [pid, card_id])


func _on_effect_stack_changed(stack: Array) -> void:
	var stack_json := JSON.stringify(stack)
	for peer_id in net.peer_player_map:
		RpcLogger.log_send("effect_stack_changed", stack_json.length())
		multiplayer_sync._rpc_effect_stack_changed.rpc_id(peer_id, stack_json)


# --- Routing helpers ---

func _is_automated_seat(player_id: int) -> bool:
	# Read live — the bot is constructed after session_started fires. No
	# session (a router built bare, as unit tests do) automates no seat.
	return session != null and session.is_automated_seat(player_id)


## A board prompt for `player_id` goes to its peer: always on the dedicated
## server (no UI), else when another peer holds the seat.
func _is_remote_seat(player_id: int) -> bool:
	return bind_all_prompts or (is_multiplayer and player_id != _viewer())


func _send_to_remote(player_id: int, method: String, args: Array, dispatcher: Callable) -> void:
	if on_pending_interaction.is_valid():
		on_pending_interaction.call(method, args, player_id)
	for peer_id in net.peer_player_map:
		if net.peer_player_map[peer_id] == player_id:
			if on_pre_remote_dispatch.is_valid():
				on_pre_remote_dispatch.call()
			if method in _GALLERY_KEYS:
				var summary := _active_summary()
				multiplayer_sync._rpc_ability_banner.rpc_id(peer_id, summary.get("card_id", ""), summary.get("label", ""))
			dispatcher.call(peer_id)
			return


func _active_summary() -> Dictionary:
	if session.effect_handler:
		return session.effect_handler.check_timing.get_active_effect_summary()
	return _remote_banner


## Reconnect support: re-send the ability banner ahead of a replayed prompt
## so the client's gallery modal comes back with its "which ability" header.
## No-op for prompt methods that don't carry the banner.
func resend_banner(method: String, peer_id: int) -> void:
	if method not in _GALLERY_KEYS:
		return
	var summary := _active_summary()
	multiplayer_sync._rpc_ability_banner.rpc_id(peer_id, summary.get("card_id", ""), summary.get("label", ""))


## Client peers: store the banner data for the incoming prompt (set via the
## ability-banner RPC just before the prompt RPC).
func set_remote_banner(card_id: String, label: String) -> void:
	_remote_banner = {} if card_id.is_empty() and label.is_empty() else {"card_id": card_id, "label": label}


func _show_banner() -> void:
	if not ability_banner_show.is_valid():
		return
	var summary := _active_summary()
	if summary.is_empty():
		_hide_banner()
		return
	ability_banner_show.call(summary.get("card_id", ""), summary.get("label", ""))


## A rematch (the session's match_reset): a mid-effect banner must not
## outlive its match.
func _on_match_reset() -> void:
	_gallery_open = {}
	_hide_banner()


func _hide_banner() -> void:
	_remote_banner = {}
	if ability_banner_hide.is_valid():
		ability_banner_hide.call()


func _translate(raw: String) -> String:
	if translate_prompt.is_valid():
		return translate_prompt.call(raw)
	return TranslationServer.translate(raw)


# --- Per-prompt dispatchers (host side) ---

func _on_deck_search_requested(player_id: int, matching: Array, all_cards: Array, prompt: String, allow_skip: bool = true, decline: PlayerInput.SearchDecline = PlayerInput.SearchDecline.NONE) -> void:
	if _is_automated_seat(player_id):
		return
	if is_multiplayer and player_id != _viewer():
		var matching_json := JSON.stringify(StateCodec.cards_to_ids(matching))
		var all_json := JSON.stringify(StateCodec.cards_to_ids(all_cards))
		_send_to_remote(player_id, "deck_search", [matching_json, all_json, prompt, allow_skip, decline], func(peer):
			RpcLogger.log_send("deck_search_requested", matching_json.length() + all_json.length() + prompt.length())
			multiplayer_sync._rpc_deck_search_requested.rpc_id(peer, matching_json, all_json, prompt, allow_skip, decline))
		return
	show_deck_search(matching, all_cards, prompt, allow_skip, decline, player_id)


func _on_deck_arrange_requested(player_id: int, cards: Array, prompt: String) -> void:
	if _is_automated_seat(player_id):
		return
	if is_multiplayer and player_id != _viewer():
		var cards_json := JSON.stringify(StateCodec.cards_to_ids(cards))
		_send_to_remote(player_id, "deck_arrange", [cards_json, prompt], func(peer):
			RpcLogger.log_send("deck_arrange_requested", cards_json.length() + prompt.length())
			multiplayer_sync._rpc_deck_arrange_requested.rpc_id(peer, cards_json, prompt))
		return
	show_deck_arrange(cards, prompt, player_id)


func _on_card_select_requested(player_id: int, matching: Array, all_cards: Array, prompt: String, min_count: int, max_count: int) -> void:
	if _is_automated_seat(player_id):
		return
	if is_multiplayer and player_id != _viewer():
		var matching_json := JSON.stringify(StateCodec.cards_to_ids(matching))
		var all_json := JSON.stringify(StateCodec.cards_to_ids(all_cards))
		_send_to_remote(player_id, "card_select", [matching_json, all_json, prompt, min_count, max_count], func(peer):
			RpcLogger.log_send("card_select_requested", matching_json.length() + all_json.length() + prompt.length())
			multiplayer_sync._rpc_card_select_requested.rpc_id(peer, matching_json, all_json, prompt, min_count, max_count))
		return
	show_card_select(matching, all_cards, prompt, min_count, max_count, player_id)


func _on_cards_revealed_requested(player_id: int, cards: Array, title: String) -> void:
	if session != null and session.is_bot_seat(player_id):
		# The bot dismisses it itself, after its pause
		# (BotPlayer._on_cards_revealed_requested): resolving it here too made
		# the bot's later resolve unsolicited
		# (hunterdurbin/godzilla-sim-issue-tracker#329).
		return
	if _is_automated_seat(player_id):
		# A lesson's scripted seat: nobody here views it and nothing else
		# answers it; auto-resolve so the engine continues.
		session.commands.resolve_cards_revealed(player_id)
		return
	if _viewer() < 0:
		# Dedicated server: a reveal is public, so push a display-only copy to
		# every player, then auto-resolve so the engine continues. Deferred:
		# resolving synchronously during this emit would fire the resolved signal
		# before reveal_cards() reaches its await, hanging the effect.
		var ids_json := JSON.stringify(StateCodec.cards_to_ids(cards))
		var summary := _active_summary()
		for peer_id in net.peer_player_map:
			multiplayer_sync._rpc_ability_banner.rpc_id(peer_id, summary.get("card_id", ""), summary.get("label", ""))
			multiplayer_sync._rpc_cards_revealed_shown.rpc_id(peer_id, ids_json, title)
		session.commands.resolve_cards_revealed.call_deferred(player_id)
		return
	# A reveal is public: show it on the local board (blocking — dismissing
	# resolves the engine) and push a display-only copy to each remote player so
	# both sides see the revealed cards. Only this (the host's) board's
	# dismissal resolves it, so it answers for the asked seat even when a
	# remote player was asked (the engine takes only that seat's answer,
	# hunterdurbin/godzilla-sim-issue-tracker#336).
	show_cards_revealed(cards, title, player_id)
	if is_multiplayer:
		var revealed_json := JSON.stringify(StateCodec.cards_to_ids(cards))
		var summary := _active_summary()
		for peer_id in net.peer_player_map:
			if net.peer_player_map[peer_id] != _viewer():
				multiplayer_sync._rpc_ability_banner.rpc_id(peer_id, summary.get("card_id", ""), summary.get("label", ""))
				multiplayer_sync._rpc_cards_revealed_shown.rpc_id(peer_id, revealed_json, title)


func _on_monster_rankup_requested(player_id: int, monsters: Array, valid_indices: Array, prompt: String) -> void:
	if _is_automated_seat(player_id):
		return
	if is_multiplayer and player_id != _viewer():
		var monsters_json := JSON.stringify(StateCodec.cards_to_ids(monsters))
		var indices_json := JSON.stringify(valid_indices)
		_send_to_remote(player_id, "monster_rankup", [monsters_json, indices_json, prompt], func(peer):
			RpcLogger.log_send("monster_rankup_requested", monsters_json.length() + indices_json.length() + prompt.length())
			multiplayer_sync._rpc_monster_rankup_requested.rpc_id(peer, monsters_json, indices_json, prompt))
		return
	show_monster_rankup(monsters, valid_indices, prompt, player_id)


# --- Board-prompt forwarders ---
# The headless server has no UI, so it forwards each one to the seat's peer.
# On a GameBoard they are bound here too (a local seat's goes to
# `open_board_ask`, which opens the board's ask).

## The one engine listener for the choice prompt, on every board
## (hunterdurbin/godzilla-sim-issue-tracker#259): a remote seat's goes to
## its peer, a local seat's to `open_board_ask` (the choice ask) with the
## seat. Both carry each option's card art and board location (parallel to
## the options; ""/{} for a text-only option).
func _on_choice_requested(player_id: int, options: Array, prompt: String) -> void:
	if _is_automated_seat(player_id):
		return
	var card_ids: Array[String] = []
	var source_refs: Array = []
	if session.effect_handler:
		card_ids = session.effect_handler.choice_card_ids
		source_refs = session.effect_handler.choice_source_refs
	if _is_remote_seat(player_id):
		var options_json := JSON.stringify(options)
		var card_ids_json := JSON.stringify(card_ids)
		var source_refs_json := JSON.stringify(source_refs)
		_send_to_remote(player_id, "choice", [options_json, prompt, card_ids_json, source_refs_json], func(peer):
			RpcLogger.log_send("choice_requested", options_json.length() + prompt.length())
			multiplayer_sync._rpc_choice_requested.rpc_id(peer, options_json, prompt, card_ids_json, source_refs_json))
		return
	open_board_ask("choice", player_id, [options, prompt, card_ids, source_refs])


## The one engine listener for the hand discard prompt, on every board
## (hunterdurbin/godzilla-sim-issue-tracker#259): a remote seat's goes to
## its peer, a local seat's to `open_board_ask` (the hand discard ask) with the
## seat. Both carry the effect's source card, for the prompt preview.
func _on_hand_discard_requested(player_id: int, count: int) -> void:
	if _is_automated_seat(player_id):
		return
	var source_id: String = _active_summary().get("card_id", "")
	if _is_remote_seat(player_id):
		_send_to_remote(player_id, "hand_discard", [count, source_id], func(peer):
			RpcLogger.log_send("hand_discard_requested", 4)
			multiplayer_sync._rpc_hand_discard_requested.rpc_id(peer, count, source_id))
		return
	open_board_ask("hand_discard", player_id, [count, source_id])


## The one engine listener for the hand card prompt, on every board
## (hunterdurbin/godzilla-sim-issue-tracker#259): a remote seat's goes to
## its peer, a local seat's to `open_board_ask` (the hand card ask) with the
## seat. Both carry the effect's source card, for the prompt preview.
func _on_hand_card_selection_requested(player_id: int, valid_indices: Array, prompt: String, allow_skip: bool) -> void:
	if _is_automated_seat(player_id):
		return
	var source_id: String = _active_summary().get("card_id", "")
	if _is_remote_seat(player_id):
		var indices_json := JSON.stringify(valid_indices)
		_send_to_remote(player_id, "hand_card_selection", [indices_json, prompt, allow_skip, source_id], func(peer):
			RpcLogger.log_send("hand_card_selection_requested", indices_json.length() + prompt.length() + 1)
			multiplayer_sync._rpc_hand_card_selection_requested.rpc_id(peer, indices_json, prompt, allow_skip, source_id))
		return
	open_board_ask("hand_card_selection", player_id, [valid_indices, prompt, allow_skip, source_id])


## The one engine listener for the zone target prompt, on every board
## (hunterdurbin/godzilla-sim-issue-tracker#259): a remote seat's goes to
## its peer, a local seat's to `open_board_ask` (the zone target ask) with
## the seat. Both carry the card being placed ("" for a zone-only prompt) and the effect's source card,
## for the prompt previews.
func _on_zone_target_requested(player_id: int, target_player_id: int, valid_zones: Array, prompt: String, allow_skip: bool, _max_rank: int = -1) -> void:
	if _is_automated_seat(player_id):
		return
	var card_id := ""
	if session.effect_handler:
		card_id = session.effect_handler.zone_target_card_id
	var source_id: String = _active_summary().get("card_id", "")
	if _is_remote_seat(player_id):
		var zones_json := JSON.stringify(valid_zones)
		_send_to_remote(player_id, "zone_target", [target_player_id, zones_json, prompt, allow_skip, card_id, source_id], func(peer):
			RpcLogger.log_send("zone_target_requested", 4 + zones_json.length() + prompt.length() + 1)
			multiplayer_sync._rpc_zone_target_requested.rpc_id(peer, target_player_id, zones_json, prompt, allow_skip, card_id, source_id))
		return
	open_board_ask("zone_target", player_id, [target_player_id, valid_zones, prompt, allow_skip, card_id, source_id])


## The one engine listener for the multi-zone target prompt, on every board
## (hunterdurbin/godzilla-sim-issue-tracker#259): a remote seat's goes to
## its peer, a local seat's to `open_board_ask` (the zones target ask) with the
## seat. Both carry the effect's source card, for the prompt preview, and
## the ZoneSelectConstraints.
func _on_zones_target_requested(player_id: int, target_player_id: int, valid_zones: Array, count: int, up_to: bool, prompt: String, constraints: Dictionary = {}) -> void:
	if _is_automated_seat(player_id):
		return
	var source_id: String = _active_summary().get("card_id", "")
	if _is_remote_seat(player_id):
		var zones_json := JSON.stringify(valid_zones)
		var constraints_json := ZoneSelectConstraints.to_json(constraints)
		_send_to_remote(player_id, "zones_target", [target_player_id, zones_json, count, up_to, prompt, source_id, constraints_json], func(peer):
			RpcLogger.log_send("zones_target_requested", 4 + zones_json.length() + prompt.length() + constraints_json.length() + 2)
			multiplayer_sync._rpc_zones_target_requested.rpc_id(peer, target_player_id, zones_json, count, up_to, prompt, source_id, constraints_json))
		return
	open_board_ask("zones_target", player_id, [target_player_id, valid_zones, count, up_to, prompt, source_id, constraints])


## The one engine listener for the strategy target prompt, on every board
## (hunterdurbin/godzilla-sim-issue-tracker#259): a remote seat's goes to
## its peer (with the effect's source card, for the prompt previews); a
## local seat's to `open_board_ask` (the strategy target ask) with the seat and
## the source card.
func _on_strategy_target_requested(player_id: int, target_player_id: int, valid_indices: Array, prompt: String) -> void:
	if _is_automated_seat(player_id):
		return
	var source_id: String = _active_summary().get("card_id", "")
	if _is_remote_seat(player_id):
		var indices_json := JSON.stringify(valid_indices)
		_send_to_remote(player_id, "strategy_target", [target_player_id, indices_json, prompt, source_id], func(peer):
			RpcLogger.log_send("strategy_target_requested", 4 + indices_json.length() + prompt.length())
			multiplayer_sync._rpc_strategy_target_requested.rpc_id(peer, target_player_id, indices_json, prompt, source_id))
		return
	open_board_ask("strategy_target", player_id, [target_player_id, valid_indices, prompt, source_id])


# --- Board asks: the one opener ---

## Opens board prompt `key` (a `_BOARD_ASK_KEYS` key) for `seat` on
## `board_asks` (`open_kind`): the local route above on a host / solo board,
## and the client port (GameBoardClientPort) for a prompt RPC'd to this
## peer, with the viewer's seat. `args` are the prompt's arguments after the
## seat (see the handler table at the top). When the kind cues off turn
## (`board_asks.cues_off_turn`), plays the off-turn cue first
## (`_cue_if_off_turn`).
func open_board_ask(key: String, seat: int, args: Array) -> void:
	if not _BOARD_ASK_KEYS.has(key):
		push_error("[EffectUIRouter] Not a board ask: '%s'" % key)
		return
	if board_asks == null:
		push_warning("[EffectUIRouter] No board asks to open '%s' on" % key)
		return
	if board_asks.cues_off_turn(key):
		_cue_if_off_turn(seat)
	board_asks.open_kind(key, seat, args)


## The one off-turn cue, for the board asks that cue and the rank-up
## overlay: plays the action-required cue when `seat` — the prompted seat —
## is not the turn seat (the session's `match.current_seat()`, MatchView: the
## engine's on a host, the last state broadcast's on a client; no session,
## no cue).
func _cue_if_off_turn(seat: int) -> void:
	if session != null and seat != session.match.current_seat():
		play_cue.call()


func _play_action_required() -> void:
	SfxManager.play("action_required")


# --- Local-display entry points (also called by the client RPC path) ---
# `seat` is the seat the engine prompted — its answer's BoardIntent seat, so
# in a local two-player game seat 1 answers as seat 1. The client RPC path
# passes none: a prompt RPC'd to this peer is its local seat's (-1).

func _show(key: String, args: Array, seat: int) -> void:
	var handler: Callable = _handlers.get(key, Callable())
	if handler.is_valid():
		_note_gallery_shown(key, seat)
		handler.callv(args)
	else:
		push_warning("[EffectUIRouter] No handler registered for '%s'" % key)


## Gallery `key` is now shown for `seat`'s answer (replacing an earlier one
## of that key).
func _note_gallery_shown(key: String, seat: int) -> void:
	_gallery_token += 1
	_gallery_open[key] = {"seat": seat, "token": _gallery_token}


## The engine took an answer to `kind` asked of `seat` and moved on
## (SignalPlayerInput.decision_settled; host / solo): a gallery overlay still
## shown for it after this frame — answered some other way than through it —
## hides unanswered, so nothing stays on screen
## (hunterdurbin/godzilla-sim-issue-tracker#336). Deferred: the overlay's own
## accepted answer forgets it first (`_answer`), and the engine may show that
## seat's next prompt of the same kind meanwhile (a new token: it stays). The
## ability banner hides with it only when no other gallery prompt is still
## shown (a newer prompt owns the banner).
func _on_decision_settled(kind: String, seat: int) -> void:
	var shown: Dictionary = _gallery_open.get(kind, {})
	if not shown.is_empty() and int(shown["seat"]) == seat:
		_close_gallery_if_still_open.call_deferred(kind, int(shown["token"]))


func _close_gallery_if_still_open(key: String, token: int) -> void:
	var shown: Dictionary = _gallery_open.get(key, {})
	if shown.is_empty() or int(shown["token"]) != token:
		return
	_gallery_open.erase(key)
	push_warning("[EffectUIRouter] closing the %s overlay: the engine moved past it" % key)
	if _gallery_open.is_empty():
		_hide_banner()
	var closer: Callable = _closers.get(key, Callable())
	if closer.is_valid():
		closer.call()


func show_deck_search(matching: Array, all_cards: Array, prompt: String, allow_skip: bool,
		decline: PlayerInput.SearchDecline, seat: int = -1) -> void:
	_show_banner()
	_show("deck_search", [matching, all_cards, _translate(prompt), allow_skip, decline,
			_answer_deck_search.bind(_answer_seat(seat))], _answer_seat(seat))


func show_deck_arrange(cards: Array, prompt: String, seat: int = -1) -> void:
	_show_banner()
	_show("deck_arrange", [cards, _translate(prompt), _answer_deck_arrange.bind(_answer_seat(seat))],
			_answer_seat(seat))


func show_card_select(matching: Array, all_cards: Array, prompt: String, min_count: int, max_count: int,
		seat: int = -1) -> void:
	_show_banner()
	_show("card_select", [matching, all_cards, _translate(prompt), min_count, max_count,
			_answer_card_select.bind(_answer_seat(seat))], _answer_seat(seat))


func show_cards_revealed(cards: Array, title: String, seat: int = -1) -> void:
	var handler: Callable = _handlers.get("cards_revealed", Callable())
	if handler.is_valid():
		_show_banner()
		_note_gallery_shown("cards_revealed", _answer_seat(seat))
		handler.call(cards, _translate(title), _answer_cards_revealed.bind(_answer_seat(seat)))
	else:
		# No overlay: don't stall the engine.
		_hide_banner()
		session.commands.resolve_cards_revealed(_answer_seat(seat))


## Rank-up cues when the prompted seat is not the turn seat
## (`_cue_if_off_turn`, the board asks' rule; hunterdurbin/godzilla-sim-issue-tracker#285).
func show_monster_rankup(monsters: Array, valid_indices: Array, prompt: String, seat: int = -1) -> void:
	_cue_if_off_turn(_answer_seat(seat))
	_show_banner()
	var typed: Array[int] = []
	for v in valid_indices:
		typed.append(int(v))
	_show("monster_rankup", [monsters, typed, _translate(prompt), _answer_monster_rankup.bind(_answer_seat(seat))],
			_answer_seat(seat))


## The seat a shown prompt's answer is tagged with: `seat`, or the viewer's
## when none was given (the client RPC path).
func _answer_seat(seat: int) -> int:
	return seat if seat >= 0 else _viewer()


## The seat this screen watches from (GameSession.table; -1 on the dedicated
## server, which has no seat of its own, and with no session).
func _viewer() -> int:
	return session.table.viewer() if session else -1


# --- Gallery answers: the overlay's resolve callback becomes an ANSWER
# BoardIntent for the board's BoardInputRouter (ADR 0009), which asks its
# IntentPolicy and sends it through the session's MatchCommands port ---

## True when the answer was accepted; `close` (the overlay's) and the banner
## hide run only then. `seat`: the prompted seat (bound when shown).
func _answer(seat: int, prompt: StringName, value: Variant, close: Callable) -> bool:
	var intent := BoardIntent.answer(seat, prompt, _ANSWER_SOURCES[prompt])
	intent.value = value
	var close_prompt := func() -> void:
		_gallery_open.erase(String(prompt))
		_hide_banner()
		if close.is_valid():
			close.call()
	if not answer_sink.is_valid():
		push_error("[EffectUIRouter] no answer_sink for %s" % intent)
		close_prompt.call()
		return false
	return answer_sink.call(intent, close_prompt)


func _answer_deck_search(selected: Dictionary, close: Callable, seat: int) -> bool:
	return _answer(seat, &"deck_search", selected, close)


func _answer_deck_arrange(keep: Array, discard: Array, close: Callable, seat: int) -> bool:
	return _answer(seat, &"deck_arrange", {"keep": keep, "discard": discard}, close)


func _answer_card_select(selected: Array, close: Callable, seat: int) -> bool:
	return _answer(seat, &"card_select", selected, close)


## On a client the reveal is display-only (the host already resolved it):
## the ANSWER still runs, and RemoteMatchCommands sends nothing for it.
func _answer_cards_revealed(close: Callable, seat: int) -> bool:
	return _answer(seat, &"cards_revealed", null, close)


func _answer_monster_rankup(index: int, close: Callable, seat: int) -> bool:
	return _answer(seat, &"monster_rankup", index, close)
