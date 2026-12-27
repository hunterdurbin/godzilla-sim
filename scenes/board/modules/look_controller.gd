class_name LookController
extends Node

## All of the board's looking (hunterdurbin/godzilla-sim-issue-tracker#279),
## public as `GameBoard.look`: the card zoom and its modifier sources, the
## hover preview panel (built here), the three grid viewers (discard pile,
## monster deck, zone / strategy stack), the reshuffle snapshot of a log
## line, and the minimize chip that parks an open answer prompt so the
## player can look at the board.
##
## Looking is never refused (ADR 0009): a slot or pile click reaches it as a
## read-only `INSPECT` intent from BoardInputRouter (`inspect`), after the F4
## editor's intercept and an open ask that takes the slot. What a place shows
## is one pure query, `PlaceContent.of`, which the viewers only render.
##
## The overlays stay GameBoard.tscn nodes (their full-rect anchors are baked
## there and on the instance; the mobile layout restyles them), read through
## `_board`.

var _board: GameBoard
## The board's session (its MatchView: player states, zoom entries).
var _session: GameSession
## The session's TableView, kept from _ready: which seats are remote.
var _table: TableView

## The preview panel's card (built by `build_preview_panel`); tests read it.
var preview_card: Control:
	get: return _preview.card if _preview else null
## Restores the prompt "View Board" (or a lesson) minimized; built by `setup`.
var minimize_chip: MinimizeChip:
	get: return _minimize_chip

var _preview: HoverPreview = null
var _minimize_chip: MinimizeChip = null
## The prompt the minimize chip holds (hidden while the chip shows).
var _minimized_overlay: Control = null


func _ready() -> void:
	_board = get_parent() as GameBoard
	_table = BoardModule.find_table(self)
	_session = BoardModule.find_session(self)
	if _session:
		_session.session_started.connect(_on_session_started)
		_session.match_reset.connect(_on_match_reset)


## The board's _ready, where the minimize chip goes in the tree: builds the
## chip, wires the zoom overlay's hooks, every hand's right-click zoom and
## the log's card chips (hover preview) and reshuffle links (snapshot).
func setup() -> void:
	_board.card_zoom_overlay.on_hidden = _on_card_zoom_hidden
	_board.card_zoom_overlay.on_source_clicked = _zoom_to_source
	for seat in range(_board.player_hands.size()):
		_board.player_hands[seat].hand_card_right_clicked.connect(zoom_hand_card.bind(seat))
	_board.log_view.card_hovered.connect(_on_log_card_hovered)
	_board.log_view.card_unhovered.connect(hide_card_preview)
	_board.log_view.link_clicked.connect(_on_log_link_clicked)
	_minimize_chip = MinimizeChip.new()
	_minimize_chip.pressed.connect(restore_minimized)
	_board.add_child(_minimize_chip)
	# Prompt overlays die silently on game end: drop the chip with them.
	_board.end_game_panel.visibility_changed.connect(func() -> void:
		if _board.end_game_panel.visible:
			_clear_minimize_chip())


## The board's _ready, where the preview panel goes in the tree: the hover
## preview on the right of the screen, fed by every board's slot hovers.
func build_preview_panel() -> void:
	_preview = HoverPreview.new(_board.card_scene)
	_preview.area = _preview_area
	_preview.sideways_flush_right = true
	_preview.z_index = BoardZ.HOVER_PREVIEW
	_board.add_child(_preview)

	for pboard in _board.player_boards:
		pboard.card_preview_requested.connect(show_card_preview)
		pboard.card_preview_cleared.connect(hide_card_preview)


## A match the session built: nothing from before it stays shown (the
## preview of a card no longer on the board).
func _on_session_started() -> void:
	hide_card_preview()


## A rematch (the session's match_reset): no prompt is parked any more.
func _on_match_reset() -> void:
	_clear_minimize_chip()


# --- INSPECT: looking at a place ---

## Run a read-only INSPECT (BoardInputRouter, never refused): a
## `BoardIntent.look_zoom` zooms the place's top card, a
## `BoardIntent.inspect` opens its viewer. A monster deck shows only while
## its seat is not remote (only your own, at a networked table).
func inspect(intent: BoardIntent) -> void:
	if intent.zoom:
		_zoom_place(intent.board_pid, intent.place, intent.place_index)
	else:
		_view_place(intent.board_pid, intent.place, intent.place_index)


func _view_place(pid: int, place: StringName, index: int) -> void:
	if place == BoardIntent.PLACE_MONSTER_DECK and _table.is_remote(pid):
		return
	var content := PlaceContent.of(_player(pid), place, index)
	if content == null:
		return
	match place:
		BoardIntent.PLACE_DISCARD:
			_board.discard_view_overlay.show_cards(content.cards, content.header)
		BoardIntent.PLACE_MONSTER_DECK:
			_board.monster_deck_view_overlay.show_cards(content.cards, content.header)
		_:
			_board.zone_stack_view_overlay.show_cards(content.cards, content.header)


## Zoom the card a place shows on top (`PlaceContent.of`'s first card): a
## zone's monster, else its top card; a strategy card; the discard pile's
## newest card. A monster deck zooms nothing.
func _zoom_place(pid: int, place: StringName, index: int) -> void:
	if place == BoardIntent.PLACE_MONSTER_DECK:
		return
	var player := _player(pid)
	var content := PlaceContent.of(player, place, index)
	if content == null or content.cards.is_empty():
		return
	var top: Dictionary = content.cards[0]
	var zoom_ctx: Dictionary = {}
	match place:
		BoardIntent.PLACE_ZONE:
			if top.get("id", "") == player.current_monster.get("id", ""):
				zoom_ctx = {"player_id": pid, "location": "monster"}
			else:
				zoom_ctx = {"player_id": pid, "location": "zone", "index": index}
		BoardIntent.PLACE_STRATEGY:
			zoom_ctx = {"player_id": pid, "location": "strategy", "index": index}
	show_card_zoom(top, 0, zoom_ctx)


func _on_log_card_hovered(card_id: String) -> void:
	var data: Dictionary = CardData.get_card_by_id(card_id)
	if not data.is_empty():
		show_card_preview(data)


func _on_log_link_clicked(meta: String) -> void:
	if meta.begins_with("reshuffle:"):
		show_reshuffle_snapshot(meta.substr("reshuffle:".length()))


## Show a read-only snapshot of the cards a log line's reshuffle put back
## into the deck from the discard pile (the discard viewer). `ids_csv`: the
## comma-joined base card ids of the log line's meta.
func show_reshuffle_snapshot(ids_csv: String) -> void:
	hide_card_preview()
	var cards: Array[Dictionary] = []
	for id in ids_csv.split(",", false):
		var data: Dictionary = CardData.get_card_by_id(id)
		if not data.is_empty():
			cards.append(data.duplicate(true))
	_board.discard_view_overlay.show_cards(cards, tr("STR_GB_RESHUFFLE_SNAPSHOT_TITLE_FMT") % cards.size())


# --- Input: the zoom's gestures and the Esc / B ladder's looking rungs ---

## GameBoard._input, first: the open zoom's pinch / pan / magnify / dismiss
## (CardZoomOverlayUI.handle_input). True when the zoom took the event.
func handle_input(event: InputEvent) -> bool:
	return _board.card_zoom_overlay.handle_input(event)


## The Esc / B ladder's first rung: close the open zoom. True when one was
## open.
func cancel_zoom() -> bool:
	if not _board.card_zoom_overlay.visible:
		return false
	_board.card_zoom_overlay.hide_zoom()
	return true


## The ladder's viewer rung (after the answer prompts): close the open
## discard, monster deck or stack viewer — `try_close`, which a rank-up pick
## refuses and a reveal answers. True when a viewer was open.
func cancel_viewer() -> bool:
	for viewer: CardGridViewerUI in [_board.discard_view_overlay, _board.monster_deck_view_overlay,
			_board.zone_stack_view_overlay]:
		if viewer.visible:
			viewer.try_close()
			return true
	return false


# --- Card zoom ---

## A hand card's right-click (or long-press): its zoom, with its hand
## modifiers.
func zoom_hand_card(card: Control, hand_player_id: int) -> void:
	if "card_data" in card and not card.card_data.is_empty():
		var mod: int = card.get_play_cost_modifier() if card.has_method("get_play_cost_modifier") else 0
		var power: int = card.get_power_preview() if card.has_method("get_power_preview") else 0
		show_card_zoom(card.card_data, mod, _hand_zoom_ctx(card.card_data, hand_player_id), power)


## Zoom `card_data` (EffectUIRouter's `card_zoom_request`, the ability
## banner, the overlays, the pad). Callers with board context pass
## `zoom_ctx` ({player_id, location: "zone"|"monster"|"strategy"|"hand",
## index}); the rest fall back to locating the exact copy by its per-copy
## instance id.
func show_card_zoom(card_data: Dictionary, play_cost_modifier: int = 0, zoom_ctx: Dictionary = {}, power_preview: int = 0) -> void:
	if zoom_ctx.is_empty():
		zoom_ctx = _infer_zoom_ctx(card_data)
	var entries := _zoom_entries_for(zoom_ctx)
	# Variable printed bases ("counter power / threat level X"): surface the
	# resolved value as a badge on the zoomed card itself, not just as a
	# panel row. CP rides the power-preview badge (0 = hidden sentinel).
	var cp_base: int = ModifierBreakdown.variable_base(entries, "cp_var_base")
	if power_preview == 0 and cp_base > 0:
		power_preview = cp_base
	_board.card_zoom_overlay.show_card(card_data, play_cost_modifier, entries, power_preview,
		ModifierBreakdown.variable_base(entries, "threat_var_base"))


## PlayerState for lookups that must not assume a match is shown yet (the
## session's MatchView: null for a seat it has not got).
func _player(pid: int) -> PlayerState:
	if pid < 0 or pid >= _board.player_boards.size():
		return null
	return _session.match.player(pid) if _session else null


func _hand_zoom_ctx(card_data: Dictionary, hand_player_id: int) -> Dictionary:
	var player := _player(hand_player_id)
	if player == null:
		return {}
	var card_id: String = card_data.get("id", "")
	for hi in range(player.hand.size()):
		if player.hand[hi].get("id", "") == card_id:
			return {"player_id": hand_player_id, "location": "hand", "index": hi}
	return {}


## Locate the zoomed copy for context-free callers (overlay grids, gallery,
## long-press). In-play locations are searched before hands: monster ids are
## bare template ids, so an in-play hit must win over a same-template hand
## copy. A miss means no modifiers apply to this exact copy (deck/discard/
## gallery duplicates) and the sources panel stays hidden.
func _infer_zoom_ctx(card_data: Dictionary) -> Dictionary:
	var card_id: String = card_data.get("id", "")
	if card_id.is_empty():
		return {}
	for pid in range(_board.player_boards.size()):
		var player := _player(pid)
		if player == null:
			continue
		if player.current_monster.get("id", "") == card_id:
			return {"player_id": pid, "location": "monster"}
		for i in range(player.zones.size()):
			if player.get_zone_top_card(i).get("id", "") == card_id:
				return {"player_id": pid, "location": "zone", "index": i}
		for si in range(player.strategy_zones.size()):
			if player.strategy_zones[si].get("id", "") == card_id:
				return {"player_id": pid, "location": "strategy", "index": si}
	for pid in range(_board.player_boards.size()):
		var player := _player(pid)
		if player == null:
			continue
		for hi in range(player.hand.size()):
			if player.hand[hi].get("id", "") == card_id:
				return {"player_id": pid, "location": "hand", "index": hi}
	return {}


## Modifier-panel row click: re-target the zoom onto the source card.
## Prefer the actual in-play copy (its own modifiers then show via the
## instance-id inference); fall back to the bare template for display.
func _zoom_to_source(template_id: String) -> void:
	for pid in range(_board.player_boards.size()):
		var player := _player(pid)
		if player == null:
			continue
		var candidates: Array = [player.current_monster]
		for i in range(player.zones.size()):
			candidates.append(player.get_zone_top_card(i))
		for sz_card in player.strategy_zones:
			candidates.append(sz_card)
		for card in candidates:
			if not card.is_empty() and CardUtils.base_id(card) == template_id:
				show_card_zoom(card)
				return
	var template: Dictionary = CardData.get_card_by_id(template_id)
	if not template.is_empty():
		show_card_zoom(template.duplicate(true))


## Resolve a zoom context to modifier-source entries (MatchView.zoom_entries:
## a host's effect handler, or the breakdowns a client's state broadcast
## carries).
func _zoom_entries_for(zoom_ctx: Dictionary) -> Array:
	if zoom_ctx.is_empty():
		return []
	var pid: int = zoom_ctx.get("player_id", -1)
	var location: String = zoom_ctx.get("location", "")
	var index: int = zoom_ctx.get("index", -1)
	if _session == null:
		return []
	var raw: Array = _session.match.zoom_entries(pid, location, index)
	# Tag opponent-controlled sources for display (duplicate — a client's
	# entries live in its MatchView and must not be mutated).
	var out: Array = []
	for e in raw:
		var tagged: Dictionary = e.duplicate()
		var owner_pid: int = int(e.get("owner", -1))
		tagged["opp"] = owner_pid >= 0 and owner_pid != pid
		out.append(tagged)
	_front_load_variable_base(out)
	return out


## Move a variable-base entry (resolved printed "X") to the front so it reads
## as the base line above the modifiers. Cards without a variable base get no
## base row — their printed stat is already on the card art.
static func _front_load_variable_base(out: Array) -> void:
	for i in range(out.size()):
		var stat: String = str(out[i].get("stat", ""))
		if stat == "cp_var_base" or stat == "threat_var_base":
			if i > 0:
				out.insert(0, out.pop_at(i))
			return


## Overlay on_hidden hook: reset all slot input state so no timers or
## pending clicks carry over.
func _on_card_zoom_hidden() -> void:
	for board in _board.player_boards:
		for slot in board.zone_slots:
			slot.reset_input_state()


# --- Card hover preview ---

## Show `data` in the preview panel (slot hovers, the log's card chips, the
## prompt previews, the pad cursor). Desktop only: mobile zooms on a tap.
func show_card_preview(data: Dictionary, play_cost_modifier: int = 0, power_preview: int = 0) -> void:
	if _board.mobile.is_mobile_layout:
		return
	if data.is_empty() or _preview == null:
		return
	# Variable printed bases: slot hovers emit no power value, so locate the
	# hovered copy and pull the resolved X from its breakdown entries.
	var entries := _zoom_entries_for(_infer_zoom_ctx(data))
	var cp_base: int = ModifierBreakdown.variable_base(entries, "cp_var_base")
	if power_preview == 0 and cp_base > 0:
		power_preview = cp_base
	_preview.show_card(data, play_cost_modifier, power_preview,
			ModifierBreakdown.variable_base(entries, "threat_var_base"))


func hide_card_preview() -> void:
	if _preview:
		_preview.hide()


## Where the preview goes on the board (HoverPreview.area): the top right
## for an upright card; for a sideways one the right edge, between the
## opponent's board and the hand.
func _preview_area(sideways: bool) -> Rect2:
	var anchors := Rect2(0.6, 0.47, 0.4, 0.41) if sideways else Rect2(0.75, 0.05, 0.245, 0.7)
	return Rect2(anchors.position * _board.size, anchors.size * _board.size)


# --- The minimize chip ---

## A prompt overlay's View Board (EffectUIRouter's `on_view_board_request`;
## the overlay hid itself): park it on the minimize chip. One at a time: a
## previously parked prompt shows again first.
func minimize_prompt(overlay: Control) -> void:
	if _minimized_overlay and _minimized_overlay != overlay:
		restore_minimized()
	_minimized_overlay = overlay
	var info: Dictionary = overlay.get_minimize_info() if overlay.has_method("get_minimize_info") else {}
	var title: String = str(info.get("title", ""))
	if title.is_empty():
		title = tr("STR_GB_SHOW_CARDS")
	_minimize_chip.show_chip(title, int(info.get("count", 0)), _board.mobile.is_mobile_layout)
	# If the overlay becomes visible by ANY path (chip restore, reconnect
	# re-prompt, a second reveal reusing the same overlay), clear the chip.
	if not overlay.visibility_changed.is_connected(_on_minimized_overlay_visibility_changed):
		overlay.visibility_changed.connect(_on_minimized_overlay_visibility_changed)


## Minimize the open answer prompt — a gallery the engine waits on for a
## game-action answer (rank-up pick, deck search, deck arrange, card
## select; a reveal is looking, not one) — to the minimize chip, as its View
## Board does. A lesson parks a prompt that opens on an explain step until
## the action step that answers it (LessonLayer). True when one was parked.
func park_answer_prompt() -> bool:
	var prompt: Control = null
	if _board.monster_deck_view_overlay.visible and _board.monster_deck_view_overlay.rankup_selecting:
		prompt = _board.monster_deck_view_overlay
	for overlay: Control in [_board.deck_search_overlay, _board.deck_arrange_overlay, _board.card_pool_select_overlay]:
		if prompt == null and overlay.visible:
			prompt = overlay
	if prompt == null:
		return false
	prompt.visible = false
	minimize_prompt(prompt)
	return true


## Alias of `restore_minimized`, named for the lesson's side of
## `park_answer_prompt` (LessonLayer): show the parked prompt again.
func unpark_answer_prompt() -> void:
	restore_minimized()


## Whether the minimize chip holds a prompt (shown).
func has_minimized() -> bool:
	return _minimize_chip != null and _minimize_chip.visible


## Drop the chip when it holds `overlay` (its prompt closed unanswered:
## nothing to show again).
func drop_minimized(overlay: Control) -> void:
	if _minimized_overlay == overlay:
		_clear_minimize_chip()


## The chip's press, B / Esc on the board: show the held prompt again.
func restore_minimized() -> void:
	var overlay := _minimized_overlay
	_clear_minimize_chip()
	if overlay and is_instance_valid(overlay):
		overlay.visible = true


func _on_minimized_overlay_visibility_changed() -> void:
	if _minimized_overlay and _minimized_overlay.visible:
		_clear_minimize_chip()


func _clear_minimize_chip() -> void:
	if _minimize_chip:
		_minimize_chip.hide_chip()
	if _minimized_overlay and is_instance_valid(_minimized_overlay) \
			and _minimized_overlay.visibility_changed.is_connected(_on_minimized_overlay_visibility_changed):
		_minimized_overlay.visibility_changed.disconnect(_on_minimized_overlay_visibility_changed)
	_minimized_overlay = null
