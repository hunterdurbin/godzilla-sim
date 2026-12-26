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
## is one pure query, `place_content`, which the viewers only render.
##
## The overlays stay GameBoard.tscn nodes (their full-rect anchors are baked
## there and on the instance; the mobile layout restyles them), read through
## `_board`.

## The cards a place shows, top first, and the viewer's header.
class PlaceContent extends RefCounted:
	var cards: Array[Dictionary] = []
	var header: String = ""


var _board: GameBoard
## The board's session (its MatchView: player states, zoom entries).
var _session: GameSession
## The session's TableView, kept from _ready: which seats are remote.
var _table: TableView

## The preview panel's card (built by `build_preview_panel`); tests read it.
var preview_card: Control:
	get: return _preview_card
## Restores the prompt "View Board" (or a lesson) minimized; built by `setup`.
var minimize_chip: MinimizeChip:
	get: return _minimize_chip

var _preview_container: Control
var _preview_bg: Panel
var _preview_card: Control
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
	_preview_container = Control.new()
	_preview_container.anchor_left = 0.75
	_preview_container.anchor_right = 0.995
	_preview_container.anchor_top = 0.05
	_preview_container.anchor_bottom = 0.75
	_preview_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_container.z_index = BoardZ.HOVER_PREVIEW
	_preview_container.visible = false
	_board.add_child(_preview_container)

	_preview_bg = Panel.new()
	_preview_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.0, 0.0, 0.0, 0.4)
	bg_style.corner_radius_top_left = 8
	bg_style.corner_radius_top_right = 8
	bg_style.corner_radius_bottom_left = 8
	bg_style.corner_radius_bottom_right = 8
	_preview_bg.add_theme_stylebox_override("panel", bg_style)
	_preview_container.add_child(_preview_bg)

	_preview_card = _board.card_scene.instantiate()
	_preview_card.drag_enabled = false
	_preview_card.hover_scale = 1.0
	_preview_card.hover_lift = 0.0
	_preview_container.add_child(_preview_card)
	_set_mouse_filter_ignore_recursive(_preview_card)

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


# --- What a place shows ---

## What `place` (a BoardIntent.PLACE_*) of `player`'s board shows in its
## viewer, or null when it shows nothing (an empty zone or strategy slot, an
## index off the board). Pure on the cards: they come from `player` alone;
## the header is translated (TranslationServer) and names the seat
## (GameLog.player_name).
## - zone `index` (0-based): the monster (and the monsters stacked under
##   it) when it stands in that zone, then the zone's stack, top first;
## - strategy `index`: the strategy card, the cards stacked under it, then
##   each battle-card stack placed under it (EBP05-058), each top first;
## - discard: the pile, newest first (shown even when empty);
## - monster deck: the deck in order (shown even when empty).
static func place_content(player: PlayerState, place: StringName, index: int = -1) -> PlaceContent:
	if player == null:
		return null
	var content := PlaceContent.new()
	match place:
		BoardIntent.PLACE_ZONE:
			if index < 0 or index >= player.zones.size():
				return null
			if not player.current_monster.is_empty() and player.monster_zone - 1 == index:
				content.cards.append(player.current_monster)
				content.cards.append_array(player.monster_stack)
			for card: Dictionary in player.get_zone_stack(index):
				content.cards.append(card)
			if content.cards.is_empty():
				return null
			content.header = _stack_header("STR_GB_ZONE_HEADER_FMT", "STR_GB_ZONE_HEADER_UNDER_FMT",
					index + 1, content.cards.size())
		BoardIntent.PLACE_STRATEGY:
			if index < 0 or index >= player.strategy_zones.size():
				return null
			var card_data: Dictionary = player.strategy_zones[index]
			if card_data.is_empty():
				return null
			content.cards.append(card_data)
			if index < player.strategy_zone_stacks.size():
				for c: Dictionary in player.strategy_zone_stacks[index]:
					content.cards.append(c)
			for held: Array in player.get_stacks_under_strategy(str(card_data.get("id", ""))):
				for c: Dictionary in held:
					content.cards.append(c)
			content.header = _stack_header("STR_GB_STRATEGY_HEADER_FMT", "STR_GB_STRATEGY_HEADER_UNDER_FMT",
					index + 1, content.cards.size())
		BoardIntent.PLACE_DISCARD:
			content.cards = player.discard_pile.duplicate(true)
			content.cards.reverse()
			content.header = TranslationServer.translate("STR_GB_DISCARD_TITLE_FMT") % [
				GameLog.player_name(player.player_id), content.cards.size()]
		BoardIntent.PLACE_MONSTER_DECK:
			content.cards = player.monster_deck.duplicate(true)
			content.header = TranslationServer.translate("STR_GB_MONSTER_DECK_TITLE_FMT") % content.cards.size()
		_:
			return null
	return content


## A stack viewer's title: the "{U} Under" variant when cards lie under the
## top card, so the top-vs-under split is explicit.
static func _stack_header(single_key: String, under_key: String, n: int, total: int) -> String:
	var key := under_key if total > 1 else single_key
	return TranslationServer.translate(key) \
		.replace("{N}", str(n)) \
		.replace("{C}", str(total)) \
		.replace("{U}", str(total - 1))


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
	var content := place_content(_player(pid), place, index)
	if content == null:
		return
	match place:
		BoardIntent.PLACE_DISCARD:
			_board.discard_view_overlay.show_cards(content.cards, content.header)
		BoardIntent.PLACE_MONSTER_DECK:
			_board.monster_deck_view_overlay.show_cards(content.cards, content.header)
		_:
			_board.zone_stack_view_overlay.show_cards(content.cards, content.header)


## Zoom the card a place shows on top (`place_content`'s first card): a
## zone's monster, else its top card; a strategy card; the discard pile's
## newest card. A monster deck zooms nothing.
func _zoom_place(pid: int, place: StringName, index: int) -> void:
	if place == BoardIntent.PLACE_MONSTER_DECK:
		return
	var player := _player(pid)
	var content := place_content(player, place, index)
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
	if data.is_empty() or _preview_card == null:
		return
	_preview_card.set_card_data_dict(data)
	if _preview_card.has_method("set_play_cost_modifier"):
		_preview_card.set_play_cost_modifier(play_cost_modifier)
	# Variable printed bases: slot hovers emit no power value, so locate the
	# hovered copy and pull the resolved X from its breakdown entries. -1
	# threat clears the persistent preview card's badge between hovers.
	var entries := _zoom_entries_for(_infer_zoom_ctx(data))
	var cp_base: int = ModifierBreakdown.variable_base(entries, "cp_var_base")
	if power_preview == 0 and cp_base > 0:
		power_preview = cp_base
	if _preview_card.has_method("set_power_preview"):
		_preview_card.set_power_preview(power_preview)
	if _preview_card.has_method("set_threat_preview"):
		_preview_card.set_threat_preview(ModifierBreakdown.variable_base(entries, "threat_var_base"))
	if data.get("card_type", -1) == CardEnums.CardType.STRATEGY:
		_show_strategy_preview()
	else:
		_show_normal_preview()
	# Re-orient the badge after preview rotation/size was applied above.
	if _preview_card.has_method("update_play_cost_badge_layout"):
		_preview_card.update_play_cost_badge_layout()


func _show_normal_preview() -> void:
	# Position container at top-right for normal cards
	_preview_container.anchor_left = 0.75
	_preview_container.anchor_right = 0.995
	_preview_container.anchor_top = 0.05
	_preview_container.anchor_bottom = 0.75
	# Fit card (5:7 aspect) inside container while preserving ratio
	var container_size := _preview_container.size
	var card_ratio := 5.0 / 7.0
	var card_w := container_size.x
	var card_h := card_w / card_ratio
	if card_h > container_size.y:
		card_h = container_size.y
		card_w = card_h * card_ratio
	var card_pos := Vector2((container_size.x - card_w) / 2.0, (container_size.y - card_h) / 2.0)
	var padding := 6.0
	_preview_bg.position = card_pos - Vector2(padding, padding)
	_preview_bg.size = Vector2(card_w, card_h) + Vector2(padding * 2, padding * 2)
	_preview_card.size = Vector2(card_w, card_h)
	_preview_card.position = card_pos
	_preview_card.pivot_offset = Vector2(card_w, card_h) / 2.0
	_preview_card.scale = Vector2.ONE
	_preview_card.rotation = 0.0
	_preview_container.visible = true


func _show_strategy_preview() -> void:
	# Position container at right edge, between opponent board and player hand
	_preview_container.anchor_left = 0.6
	_preview_container.anchor_right = 1.0
	_preview_container.anchor_top = 0.47
	_preview_container.anchor_bottom = 0.88
	var container_size := _preview_container.size
	var card_ratio := 5.0 / 7.0
	# When rotated 90 CCW, visual width = card_h and visual height = card_w
	# Fit so the rotated card fills the container
	var visual_h := container_size.y
	var card_w := visual_h # un-rotated height becomes visual height
	var card_h := card_w / card_ratio # un-rotated width becomes visual width
	if card_h > container_size.x:
		card_h = container_size.x
		card_w = card_h * card_ratio
		visual_h = card_w
	var visual_w := card_h
	var card_pos := Vector2(
		container_size.x - visual_w,
		(container_size.y - visual_h) / 2.0
	)
	_preview_card.size = Vector2(card_w, card_h)
	_preview_card.pivot_offset = Vector2(card_w, card_h) / 2.0
	_preview_card.rotation = - PI / 2.0
	_preview_card.scale = Vector2.ONE
	_preview_card.position = card_pos + Vector2((visual_w - card_w) / 2.0, (visual_h - card_h) / 2.0)
	var padding := 6.0
	_preview_bg.position = card_pos - Vector2(padding, padding)
	_preview_bg.size = Vector2(visual_w, visual_h) + Vector2(padding * 2, padding * 2)
	_preview_container.visible = true


func hide_card_preview() -> void:
	if _preview_container:
		_preview_container.visible = false


func _set_mouse_filter_ignore_recursive(node: Control) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		if child is Control:
			_set_mouse_filter_ignore_recursive(child)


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
