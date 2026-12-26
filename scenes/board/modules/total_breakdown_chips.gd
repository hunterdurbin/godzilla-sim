class_name TotalBreakdownChips
extends Control

## Total breakdown chips (hunterdurbin/godzilla-sim-issue-tracker#238): while
## the pointer hovers, or the pad cursor rests on, a seat's CP or threat total
## label (either board), its Total breakdown (GLOSSARY) shows on the playmat —
## one chip per Share at its card's on-screen top edge, the Share's net amount
## large and the running total small beneath, joined by arrows along the
## playmat snake (zones 1→8, strategy 1→3) into the label, whose value the
## last running total equals.
##
## - Counter power: one chip per Share in snake order (the monster's "+N to
##   your total" first, as threat starts there); a battle card that does not engage
##   (5.16.1) gets a greyed, struck "0" chip whose tooltip says why; an "add
##   … to your total" bonus (EBP05-022) is its own chip on the same card.
## - Threat: the monster's chip first, then rage (`+N×5,000`, on the rage
##   stack), then zones and strategy slots.
## - A Share that adds nothing gets no chip; no chips, nothing shows.
## - The chips appear one by one (CHIP_STEP, at most REVEAL_MAX in all; all at
##   once with animations off, the game's only reduced-motion choice) and go
##   together when the hover ends (LINGER lets the pointer reach a chip's
##   tooltip). A state change while open updates them in place.
## - The cards that carry a chip hide their badges (PlayerBoard.hide_badges_at).
##
## Reads only what the board already shows (PlayerBoard.total_shares, the
## MatchView's Shares), so a client's boards break down the same. Mobile has
## no chips yet (out of scope). Never loaded by the harness stub or headless
## board.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")
## Seconds between two chips appearing, and the whole sequence's cap.
const CHIP_STEP := 0.05
const REVEAL_MAX := 0.45
## Seconds the chips stay after the hover leaves the label and its chips.
const LINGER := 0.35
const CHIP_SIZE := Vector2(64.0, 34.0)
const CHIP_GAP := 4.0
const AMOUNT_FONT := 13
const RUNNING_FONT := 10
const CHIP_BG := Color(0.06, 0.06, 0.08, 0.92)
## A negative Share's colour: the modifier badges' red.
const NEGATIVE_COLOR := Color(1.0, 0.3, 0.3, 1)
const ARROW_WIDTH := 2.0
const ARROW_HEAD := 7.0

var _board: Node
var _session: GameSession
## The open breakdown: its board and which total; null board = closed.
var _open_board: PlayerBoardScript = null
var _open_threat: bool = false
var _chips: Array[PanelContainer] = []
## The open chips' specs (the last refresh), for in-place updates.
var _specs: Array[Dictionary] = []
var _revealed: int = 0
var _reveal_clock: float = 0.0
var _step: float = CHIP_STEP
var _linger: float = 0.0
## Chip centres (revealed ones), then the label's: the arrow path.
var _path: PackedVector2Array = PackedVector2Array()
var _path_color: Color = Color.WHITE


func _ready() -> void:
	_board = get_parent()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = BoardZ.TOTAL_BREAKDOWN
	_session = BoardModule.find_session(self, true)
	if _session:
		_session.match_reset.connect(_on_match_reset)


func _on_match_reset() -> void:
	close()


## Whether a breakdown is showing, and for which board / total.
func is_open() -> bool:
	return _open_board != null


func open_total() -> Dictionary:
	return {"board": _open_board, "threat": _open_threat} if _open_board else {}


## The open chips' specs (board order): {loc, amount, running, struck, text}.
func chip_specs() -> Array[Dictionary]:
	return _specs.duplicate()


func chip_controls() -> Array[PanelContainer]:
	return _chips.duplicate()


func _process(delta: float) -> void:
	var mobile: Node = _board.get("mobile") if _board else null
	if mobile and bool(mobile.get("is_mobile_layout")):
		if _open_board:
			close()
		return
	var target := _hover_target()
	if not target.is_empty():
		_linger = LINGER
		if target["board"] != _open_board or target["threat"] != _open_threat:
			open(target["board"], target["threat"])
	elif _open_board:
		if _chip_hovered():
			_linger = LINGER
		else:
			_linger -= delta
			if _linger <= 0.0:
				close()
	if _open_board:
		_advance_reveal(delta)
		_refresh()


## Opens `board`'s CP (or threat) breakdown, closing any other.
func open(board: PlayerBoardScript, threat: bool) -> void:
	close()
	_open_board = board
	_open_threat = threat
	_revealed = 0
	_reveal_clock = 0.0
	_linger = LINGER
	_refresh()
	var count := _specs.size()
	_step = minf(CHIP_STEP, REVEAL_MAX / count) if count > 0 else CHIP_STEP
	if GameSettings.animation_speed == GameSettings.AnimationSpeed.OFF:
		_revealed = count
	_apply_reveal()


func close() -> void:
	if _open_board and is_instance_valid(_open_board):
		_open_board.hide_badges_at([])
	_open_board = null
	for chip in _chips:
		chip.queue_free()
	_chips.clear()
	_specs.clear()
	_path = PackedVector2Array()
	queue_redraw()


func _hover_target() -> Dictionary:
	var hovered: Control = get_viewport().gui_get_hovered_control()
	var nav: Node = _board.get("nav") if _board else null
	var focused: Control = nav.cursor_control() if nav and nav.has_method("cursor_control") else null
	if hovered == null and focused == null:
		return {}
	for board: Control in _board.player_boards:
		var pb := board as PlayerBoardScript
		if pb == null:
			continue
		for threat: bool in [false, true]:
			var label: Label = pb.threat_label if threat else pb.cp_label
			if label and label.is_visible_in_tree() and (label == hovered or label == focused):
				return {"board": pb, "threat": threat}
	return {}


func _chip_hovered() -> bool:
	var hovered: Control = get_viewport().gui_get_hovered_control()
	while hovered:
		if hovered in _chips:
			return true
		hovered = hovered.get_parent() as Control
	return false


func _advance_reveal(delta: float) -> void:
	if _revealed >= _specs.size():
		return
	_reveal_clock += delta
	while _reveal_clock >= _step and _revealed < _specs.size():
		_reveal_clock -= _step
		_revealed += 1
	_apply_reveal()


func _apply_reveal() -> void:
	for i in range(_chips.size()):
		_chips[i].visible = i < _revealed
	_update_path()


# --- Specs ---------------------------------------------------------------

## The open total's chips in path order: one per Share that adds something,
## or that does not engage (a struck 0).
static func specs_for(shares: Array, threat: bool) -> Array[Dictionary]:
	var ordered: Array = shares.duplicate()
	if not threat:
		ordered = _snake_ordered(shares)
	var out: Array[Dictionary] = []
	var running := 0
	for share: Dictionary in ordered:
		var amount := TotalBreakdown.amount(share)
		var struck: bool = not bool(share.get("engages", true))
		if amount == 0 and not struck:
			continue
		running += amount
		var text := _signed(amount)
		if struck:
			text = "0"
		elif share.get("kind", "") == TotalBreakdown.KIND_RAGE:
			text = "+%d×%s" % [roundi(float(amount) / TotalBreakdown.RAGE_THREAT),
					NumberFormat.thousands(TotalBreakdown.RAGE_THREAT)]
		out.append({
			"loc": share.get("loc", {}), "amount": amount, "running": running,
			"struck": struck, "text": text,
			"whole": int(share.get("printed", 0)) + int(share.get("modifier", 0)),
		})
	return out


## Counter power Shares along the snake: the monster card first (as threat
## starts there), zones 1→8, then strategy slots 1→3; a stable sort, so a card's own Share
## stays before its "+N to your total".
static func _snake_ordered(shares: Array) -> Array:
	var keyed: Array = []
	for i in range(shares.size()):
		keyed.append([_snake_key(shares[i].get("loc", {})), i, shares[i]])
	keyed.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var out: Array = []
	for entry: Array in keyed:
		out.append(entry[2])
	return out


static func _snake_key(loc: Dictionary) -> int:
	match BoardLocation.area_of(loc):
		BoardLocation.AREA_ZONE:
			return BoardLocation.index_of(loc)
		BoardLocation.AREA_MONSTER:
			return -1
		BoardLocation.AREA_STRATEGY:
			return 8 + BoardLocation.index_of(loc)
	return -1


static func _signed(amount: int) -> String:
	return ("+" if amount > 0 else "") + NumberFormat.thousands(amount)


# --- Chips ---------------------------------------------------------------

func _refresh() -> void:
	if not is_instance_valid(_open_board):
		close()
		return
	var shares: Array = _open_board.total_shares(_open_threat)
	var specs := specs_for(shares, _open_threat)
	if specs != _specs:
		# A chip added after the sequence finished shows at once (no replay).
		var grew := not _specs.is_empty() and specs.size() > _specs.size() \
				and _revealed >= _specs.size()
		_specs = specs
		_sync_chip_nodes()
		if grew:
			_revealed = _specs.size()
		_revealed = mini(_revealed, _specs.size())
		_apply_reveal()
		var locs: Array = []
		for spec in _specs:
			locs.append(spec["loc"])
		_open_board.hide_badges_at(locs)
	_place_chips()


func _sync_chip_nodes() -> void:
	while _chips.size() > _specs.size():
		_chips.pop_back().queue_free()
	while _chips.size() < _specs.size():
		_chips.append(_make_chip())
	var label: Label = _open_board.threat_label if _open_threat else _open_board.cp_label
	var base := label.get_theme_color("font_color") if label else Color.WHITE
	_path_color = base
	for i in range(_specs.size()):
		_fill_chip(_chips[i], _specs[i], base)


func _make_chip() -> PanelContainer:
	var chip := PanelContainer.new()
	chip.name = "Chip%d" % _chips.size()
	chip.mouse_filter = Control.MOUSE_FILTER_STOP
	chip.custom_minimum_size = CHIP_SIZE
	var style := StyleBoxFlat.new()
	style.bg_color = CHIP_BG
	style.set_border_width_all(2)
	style.set_corner_radius_all(5)
	style.content_margin_left = 4
	style.content_margin_right = 4
	style.content_margin_top = 1
	style.content_margin_bottom = 1
	chip.add_theme_stylebox_override("panel", style)
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override("separation", -2)
	rows.alignment = BoxContainer.ALIGNMENT_CENTER
	chip.add_child(rows)
	rows.add_child(_chip_label("Amount", AMOUNT_FONT))
	rows.add_child(_chip_label("Running", RUNNING_FONT))
	var strike := ColorRect.new()
	strike.name = "Strike"
	strike.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strike.anchor_left = 0.3
	strike.anchor_right = 0.7
	strike.anchor_top = 0.5
	strike.anchor_bottom = 0.5
	strike.offset_top = -1.0
	strike.offset_bottom = 1.0
	rows.get_node("Amount").add_child(strike)
	add_child(chip)
	return chip


func _chip_label(label_name: String, font_size: int) -> Label:
	var label := Label.new()
	label.name = label_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 3)
	return label


func _fill_chip(chip: PanelContainer, spec: Dictionary, base: Color) -> void:
	var struck: bool = spec["struck"]
	var color := base
	if struck:
		color = PlayerBoardScript.NO_ENGAGE_COLOR
	elif int(spec["amount"]) < 0:
		color = NEGATIVE_COLOR
	var amount := chip.get_node("Rows/Amount") as Label
	var running := chip.get_node("Rows/Running") as Label
	amount.text = spec["text"]
	amount.add_theme_color_override("font_color", color)
	running.text = "→ %s" % NumberFormat.thousands(int(spec["running"]))
	running.add_theme_color_override("font_color", base.lerp(Color.WHITE, 0.35))
	var strike := amount.get_node("Strike") as ColorRect
	strike.visible = struck
	strike.color = color
	(chip.get_theme_stylebox("panel") as StyleBoxFlat).border_color = Color(color, 0.9)
	# Only a struck chip takes the pointer (for its reason); the rest let
	# clicks through to the cards beneath.
	chip.mouse_filter = Control.MOUSE_FILTER_STOP if struck else Control.MOUSE_FILTER_IGNORE
	chip.tooltip_text = tr("STR_PB_NO_ENGAGE_TIP").format({"CP": NumberFormat.thousands(int(spec["whole"]))}) \
			if struck else ""


## Chips straddle their place's on-screen top edge; several on one place
## sit side by side, centred on it. Kept inside the viewport.
func _place_chips() -> void:
	var groups := {}
	for i in range(_specs.size()):
		var key := var_to_str(_specs[i]["loc"])
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(i)
	var view := get_viewport_rect().size
	var inv := get_global_transform().affine_inverse()
	for key: String in groups:
		var members: Array = groups[key]
		var place := _open_board.share_place_rect(_specs[members[0]]["loc"])
		var width := members.size() * CHIP_SIZE.x + (members.size() - 1) * CHIP_GAP
		var left := place.get_center().x - width / 2.0
		for k in range(members.size()):
			var chip := _chips[members[k]]
			var size_now := chip.size.max(CHIP_SIZE)
			var pos := Vector2(left + k * (CHIP_SIZE.x + CHIP_GAP), place.position.y - size_now.y / 2.0)
			pos.x = clampf(pos.x, 0.0, maxf(0.0, view.x - size_now.x))
			pos.y = clampf(pos.y, 0.0, maxf(0.0, view.y - size_now.y))
			chip.position = inv * pos
	_update_path()


func _update_path() -> void:
	var path := PackedVector2Array()
	for i in range(mini(_revealed, _chips.size())):
		path.append(_chips[i].position + _chips[i].size / 2.0)
	if _open_board and _revealed >= _specs.size() and not _specs.is_empty():
		var label: Label = _open_board.threat_label if _open_threat else _open_board.cp_label
		if label:
			path.append(get_global_transform().affine_inverse() * label.get_global_rect().get_center())
	if path != _path:
		_path = path
		queue_redraw()


## The arrows: one segment per consecutive pair, its head at the middle.
func _draw() -> void:
	var color := Color(_path_color, 0.85)
	for i in range(1, _path.size()):
		var a := _path[i - 1]
		var b := _path[i]
		if a.distance_to(b) < 1.0:
			continue
		draw_line(a, b, Color.BLACK, ARROW_WIDTH + 2.0, true)
		draw_line(a, b, color, ARROW_WIDTH, true)
		var dir := (b - a).normalized()
		var mid := a.lerp(b, 0.5)
		var tip := mid + dir * ARROW_HEAD
		var side := dir.orthogonal() * ARROW_HEAD * 0.6
		var head := PackedVector2Array([tip, mid - dir * ARROW_HEAD * 0.4 + side, mid - dir * ARROW_HEAD * 0.4 - side])
		draw_colored_polygon(head, color)
		draw_polyline(PackedVector2Array([head[0], head[1], head[2], head[0]]), Color.BLACK, 1.0, true)
