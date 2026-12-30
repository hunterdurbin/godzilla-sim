class_name BoardTargets
extends Node
## The one table that names board elements (ADR 0009;
## hunterdurbin/godzilla-sim-issue-tracker#152 rows 18, 22).
##
## Two vocabularies resolve here to the same live Controls, on the desktop and
## the mobile layout:
##   - controller-navigation ids (`bot_z2`, `top_rage`, `ap_play_battle`,
##     `sys_menu`, `log_panel`): `resolve_id`, used by GamepadBoardNav. A
##     playmat id names the VISUAL side (`bot` = the board drawn at the
##     bottom, the local seat's; `top` the other at Head-to-head, `top<k>`
##     the k-th opponent board of an All Together row, from the left).
##   - lesson spotlight names (docs/tutorial/README.md § Conventions):
##     `control_of` / `controls_of` / `rect_of` / `press_target`. `P1.*` /
##     `P2.*` name the SEAT (P1 = player id 0 = Player1Board), which the seat
##     alias table turns into that seat's visual side, so a name keeps meaning
##     the same player whichever seat is local.
##
## Lesson name grammar:
##   `P1.<Node>` / `P2.<Node>`  Zone1…Zone8, Strategy1…Strategy3, MonsterInfo,
##                              DeckInfo, DiscardInfo, RageDisplay, CPDisplay
##   `Player1Hand` / `Player2Hand`  the seat's hand cards (its hand space when
##                              the hand is empty)
##   `ActionPanel`, `ActionPanel/Row<r>/<Button>`  the action buttons
##   `TurnTracker`, `TurnTracker/<Label>` or bare `<Label>` (`P1Main`, ...)
##   `LogPanel`
##   `ActionPrompt`, `ChoicePanel`  the open prompt's label panel and the
##                              choice prompt's option panel (null while closed)
##   `card <id> @ <where>`      the card with base id <id> shown at <where>
##                              (a hand, or a zone/strategy slot's top card)
##   `A + B`                    a group: both elements
##   `P1.Zone1…P1.Zone8`        a group: the numbered run (also `...`)
## Unknown names resolve to nothing (null / empty / Rect2()).
##
## Mobile: the action buttons other than End Main sit inside the collapsed
## "+" FAB, and the tracker and the log sit in trays that start closed. `press_target` answers what the player presses NEXT to reach
## the element (the FAB, or the tray's tab), and `rect_of` lights that same
## control while the element itself is not drawn.
##
## `rect_of` lights an element's drawn bounds, but where its box takes more
## room than what it shows (`_lit_rect`): the text of `CPDisplay`, and the
## buttons on show of the mobile `ActionPanel`.

const PlayerBoardScript := preload("res://scenes/board/player_board.gd")
## The All Together row's side names: `top0`, `top1`, … (`row_side`).
const ROW_SIDE_PREFIX := "top"

## Seat-node name -> playmat nav-id suffix (`<side>_<suffix>`).
const SEAT_ALIASES := {
	"Zone1": "z1", "Zone2": "z2", "Zone3": "z3", "Zone4": "z4",
	"Zone5": "z5", "Zone6": "z6", "Zone7": "z7", "Zone8": "z8",
	"Strategy1": "strategy_0", "Strategy2": "strategy_1", "Strategy3": "strategy_2",
	"MonsterInfo": "monster_deck", "DeckInfo": "deck", "DiscardInfo": "discard",
	"RageDisplay": "rage", "CPDisplay": "cp",
}
## Board-wide lesson name -> nav id.
const BOARD_ALIASES := {
	"ActionPanel/Row0/Cancel": "ap_cancel",
	"ActionPanel/Row0/Confirm": "ap_confirm",
	"ActionPanel/Row1/PlayBattle": "ap_play_battle",
	"ActionPanel/Row1/PlayStrategy": "ap_play_strategy",
	"ActionPanel/Row1/GainRage": "ap_gain_rage",
	"ActionPanel/Row2/PlayMonster": "ap_play_monster",
	"ActionPanel/Row2/Invade": "ap_invade",
	"ActionPanel/Row2/EndMain": "ap_end_main",
	"LogPanel": "log_panel",
}
const HAND_NAMES := {"Player1Hand": 0, "Player2Hand": 1}
const TRACKER_NAME := "TurnTracker"

var _board: Node
var _tracker: Control = null


func _ready() -> void:
	_board = get_parent()


# --- Controller-navigation ids ---------------------------------------------

## nav id -> {kind, control, idx, pid}; {} for unknown ids. Covers the
## playmat (`<side>_<rest>`), the buttons (`ap_*`, `sys_*`) and `log_panel`;
## the cursor's dynamic lists (hand, tracker, choice, stack, hint) stay with
## GamepadBoardNav.
func resolve_id(id: String) -> Dictionary:
	if id == "log_panel":
		var panel: Control = _board.get_node_or_null("LogPanel")
		return {"kind": "log", "control": panel, "idx": 0, "pid": -1} if panel else {}
	if id.begins_with("ap_") or id.begins_with("sys_"):
		var btn := ui_button(id)
		return {"kind": "button", "control": btn, "idx": 0, "pid": -1} if btn else {}
	var sep := id.find("_")
	if sep <= 0:
		return {}
	var board := board_for_side(id.substr(0, sep))
	if board == null:
		return {}
	var rest := id.substr(sep + 1)
	var pid: int = board.player_id
	if rest.begins_with("z"):
		var idx := rest.substr(1).to_int() - 1
		if idx < 0 or idx >= board.zone_slots.size():
			return {}
		return {"kind": "zone", "control": board.zone_slots[idx], "idx": idx, "pid": pid}
	if rest.begins_with("strategy_"):
		var idx := rest.substr(9).to_int()
		if idx < 0 or idx >= board.strategy_slots.size():
			return {}
		return {"kind": "strategy", "control": board.strategy_slots[idx], "idx": idx, "pid": pid}
	match rest:
		"rage":
			return {"kind": "rage", "control": board.rage_place(), "idx": 0, "pid": pid}
		"deck":
			return {"kind": "deck", "control": board.deck_display(), "idx": 0, "pid": pid}
		"monster_deck":
			return {"kind": "monster_deck", "control": board.monster_info_display, "idx": 0, "pid": pid}
		"discard":
			return {"kind": "discard", "control": board.discard_display, "idx": 0, "pid": pid}
		"cp":
			var cp: Control = board.cp_row()
			return {"kind": "cp", "control": cp, "idx": 0, "pid": pid} if cp else {}
		# The totals themselves: the pad cursor on one opens its breakdown
		# (TotalBreakdownBadges).
		"cp_total":
			return {"kind": "total", "control": board.cp_label, "idx": 0, "pid": pid} if board.cp_label else {}
		"threat_total":
			return {"kind": "total", "control": board.threat_label, "idx": 0, "pid": pid} if board.threat_label else {}
	return {}


func ui_button(id: String) -> Control:
	match id:
		"ap_cancel": return _board.btn_cancel
		"ap_confirm": return _board.btn_confirm
		"ap_play_battle": return _board.btn_play_battle
		"ap_play_strategy": return _board.btn_play_strategy
		"ap_gain_rage": return _board.btn_gain_rage
		"ap_play_monster": return _board.btn_play_monster
		"ap_invade": return _board.btn_invade
		"ap_end_main": return _board.btn_end_main
		"ap_hand_toggle": return _board.hand_toggle_button
		"ap_sort_hand": return _board.sort_hand_button
		"ap_opp_hand_toggle": return _board.opponent_hand_toggle_button
		"ap_opp_sort_hand": return _board.opponent_sort_hand_button
		"ap_fab_main": return _board.mobile.fab.main_button()
		"sys_bug_report": return _board.btn_bug_report
		"sys_concede": return _board.btn_concede
		"sys_restart": return _board.system_menu.restart_lesson_button
		"sys_main_menu": return _board.btn_main_menu
		"sys_sound": return _board.btn_sound_toggle
		"sys_music": return _board.btn_music_toggle
		"sys_export_log": return _board.btn_export_log
		"sys_save": return _board.system_menu.save_game_button
		"sys_bot_cards": return _board.hand.bot_cards_button
		# Runtime-built mobile chrome (MobileLayout and its trays own the buttons; null on desktop).
		"sys_menu": return _board.mobile.menu_button()
		"sys_cp": return _board.mobile.trays.cp_toggle_button()
		"sys_log": return _board.mobile.trays.log_toggle_button()
		"sys_turns": return _board.mobile.trays.tracker_toggle_button()
		"sys_view": return _board.mobile.view_toggle_button()
	return null


## The physically-bottom playmat is `bot`; decided by where the boards are
## drawn, so a future board swap keeps the map truthful. At an All Together
## table `bot` is your board and `top<k>` the k-th opponent board of the row,
## left to right (`side_of_seat`; hunterdurbin/godzilla-sim-issue-tracker#232).
func board_for_side(side: String) -> Control:
	var row: Array[int] = _row_seats()
	if not row.is_empty():
		return _board.board_for(seat_of_side(side, row))
	var p1: Control = _board.board_for(0)
	var p2: Control = _board.board_for(1)
	if p1 == null or p2 == null:
		return p1 if side == "bot" else p2
	var p1_bottom: bool = p1.get_global_rect().position.y >= p2.get_global_rect().position.y
	if side == "bot":
		return p1 if p1_bottom else p2
	return p2 if p1_bottom else p1


func side_for_pid(pid: int) -> String:
	var row: Array[int] = _row_seats()
	if not row.is_empty():
		return side_of_seat(pid, row)
	return "bot" if _seat_board(pid) == board_for_side("bot") else "top"


## The All Together row's opponent boards (`top<k>` sides; 0 at Head-to-head,
## whose one opponent board is `top`).
func row_board_count() -> int:
	return _row_seats().size()


## The opponents' row left to right (AllTogetherLayout: the screen's order,
## not a seat question for the view); [] at Head-to-head.
func _row_seats() -> Array[int]:
	return _board.all_together_layout.row_seats()


## The k-th board of the All Together row's side name (`top<k>`, k from the
## left). The one place it is built; `row_index_of` parses it back.
static func row_side(k: int) -> String:
	return "%s%d" % [ROW_SIDE_PREFIX, k]


## The row index a `top<k>` side names; -1 for any other side (`bot`,
## Head-to-head's `top`, junk).
static func row_index_of(side: String) -> int:
	if not side.begins_with(ROW_SIDE_PREFIX):
		return -1
	var digits := side.substr(ROW_SIDE_PREFIX.length())
	return digits.to_int() if not digits.is_empty() and digits.is_valid_int() else -1


## A playmat nav id: `<side>_<element>` (`bot_z2`, `top1_rage`).
static func element_id(side: String, element: String) -> String:
	return "%s_%s" % [side, element]


## `seat`'s side at an All Together table whose opponents' row is `row`
## (seats left to right; AllTogetherLayout.opponent_order): `bot` for your
## seat (the one not in the row), `top<k>` for the row's k-th; "" for a seat
## the table does not have.
static func side_of_seat(seat: int, row: Array[int]) -> String:
	var k := row.find(seat)
	if k >= 0:
		return row_side(k)
	return "bot" if seat >= 0 and seat == bottom_seat_of(row) else ""


## The seat drawn on `side` (side_of_seat's inverse); -1 for none.
static func seat_of_side(side: String, row: Array[int]) -> int:
	if side == "bot":
		return bottom_seat_of(row)
	var k := row_index_of(side)
	return row[k] if k >= 0 and k < row.size() else -1


## Your seat at an All Together table: the one seat its opponents' `row`
## leaves out. Seats are 0 … row.size() with no gaps (GameState: players[i]
## is seat i); a row that breaks that names no bottom seat (-1, and an
## error), never a wrong one.
static func bottom_seat_of(row: Array[int]) -> int:
	var missing: Array[int] = []
	for seat in range(row.size() + 1):
		if seat not in row:
			missing.append(seat)
	if missing.size() != 1:
		push_error("BoardTargets.bottom_seat_of: row %s is not every seat but one of 0..%d" % [row, row.size()])
		return -1
	return missing[0]


# --- Lesson spotlight names --------------------------------------------------

## The single element `target_name` names; null for unknown names and groups.
func control_of(target_name: String) -> Control:
	var controls := controls_of(target_name)
	return controls[0] if controls.size() == 1 else null


## Every element `target_name` names (one for a plain name, several for a
## group or a hand); empty for unknown names.
func controls_of(target_name: String) -> Array[Control]:
	var out: Array[Control] = []
	var parts := target_name.split(" + ", false)
	if parts.size() > 1:
		for part in parts:
			out.append_array(controls_of(part.strip_edges()))
		return out
	var run := _expand_run(target_name)
	if not run.is_empty():
		for one in run:
			out.append_array(controls_of(one))
		return out
	if target_name.begins_with("card "):
		var card := _card_control(target_name)
		if card:
			out.append(card)
		return out
	if HAND_NAMES.has(target_name):
		return _hand_controls(int(HAND_NAMES[target_name]))
	var single := _element(target_name)
	if single:
		out.append(single)
	return out


## The drawn bounds (`_lit_rect`) of everything `target_name`
## names, merged; Rect2() when nothing is drawn. An element hidden behind a
## collapsed mobile container lights the control that reveals it
## (`press_target`). Re-resolve every frame: hand fans, hover tweens and
## zone reflows move the targets.
func rect_of(target_name: String) -> Rect2:
	var out := Rect2()
	for control in controls_of(target_name):
		var shown := _reachable(control)
		if shown == null or not shown.is_visible_in_tree():
			continue
		var rect := _lit_rect(shown)
		out = rect if not out.has_area() else out.merge(rect)
	return out


## What the player presses next to act on the single element `target_name`
## names: the element itself, or on mobile the "+" FAB while the action
## button sits inside it collapsed (the #156 mobile stall), or the tray tab
## of a closed tray. Null for unknown names and groups.
func press_target(target_name: String) -> Control:
	var control := control_of(target_name)
	return _reachable(control) if control else null


# --- Internals ---------------------------------------------------------------

## The bounds a spotlight on the visible `control` takes: its own, but the
## mobile FAB's container is as large as its open grid and the counter power
## row as wide as its box (hunterdurbin/godzilla-sim-issue-tracker#460), so
## those give the bounds of the buttons and of the text they show.
func _lit_rect(control: Control) -> Rect2:
	var is_fab: bool = control == _board.mobile.fab.container()
	if not is_fab and not _is_cp_row(control):
		return PlayerBoardScript.drawn_rect(control).abs()
	var out := Rect2()
	for child: Control in control.get_children():
		if not child.is_visible_in_tree():
			continue
		var rect := PlayerBoardScript.drawn_rect(child).abs() if is_fab \
				else PlayerBoardScript.text_rect(child as Label)
		if rect.has_area():
			out = rect if not out.has_area() else out.merge(rect)
	return out


func _is_cp_row(control: Control) -> bool:
	for pid in [0, 1]:
		var board := _seat_board(pid)
		if board and board.cp_row() == control:
			return true
	return false


func _element(target_name: String) -> Control:
	if target_name.length() > 3 and target_name[0] == "P" and target_name[2] == ".":
		var pid := target_name.substr(1, 1).to_int() - 1
		var suffix: String = SEAT_ALIASES.get(target_name.substr(3), "")
		if pid < 0 or pid > 1 or suffix == "":
			return null
		return resolve_id("%s_%s" % [side_for_pid(pid), suffix]).get("control") as Control
	if BOARD_ALIASES.has(target_name):
		return resolve_id(BOARD_ALIASES[target_name]).get("control") as Control
	if target_name == "ActionPrompt":
		return _board.action_prompt_panel
	if target_name == "ChoicePanel":
		return _board.choice_panel.control()
	if target_name == "ActionPanel":
		return _board.mobile.fab.container() if _board.mobile.is_mobile_layout else _board.action_panel
	var tracker := _tracker_node()
	if tracker == null:
		return null
	if target_name == TRACKER_NAME:
		return tracker
	var label := target_name.trim_prefix(TRACKER_NAME + "/")
	if label.is_empty() or label.contains("/") or label.contains(" "):
		return null
	return tracker.get_node_or_null(label) as Control


## `P1.Zone1…P1.Zone8` -> ["P1.Zone1", ..., "P1.Zone8"]; [] when
## `target_name` is not a run of one numbered name.
func _expand_run(target_name: String) -> Array[String]:
	var out: Array[String] = []
	var sep := "…" if target_name.contains("…") else "..."
	var ends := target_name.split(sep, false)
	if ends.size() != 2:
		return out
	var number := RegEx.create_from_string("^(.*?)(\\d+)$")
	var first := number.search(ends[0].strip_edges())
	var last := number.search(ends[1].strip_edges())
	if first == null or last == null or first.get_string(1) != last.get_string(1):
		return out
	for i in range(first.get_string(2).to_int(), last.get_string(2).to_int() + 1):
		out.append("%s%d" % [first.get_string(1), i])
	return out


## `card <id> @ <where>`: the card with base id <id> among the cards drawn
## at <where> (a hand's cards, or a slot's top card).
func _card_control(target_name: String) -> Control:
	var at := target_name.find(" @ ")
	if at < 0:
		return null
	var card_id := target_name.substr(5, at - 5).strip_edges()
	for place in controls_of(target_name.substr(at + 3).strip_edges()):
		var card: Control = place.get_card() if place.has_method("get_card") else place
		if card and "card_data" in card and CardUtils.base_id(card.card_data) == card_id:
			return card
	return null


## A seat's hand cards; its hand space while the hand is empty.
func _hand_controls(pid: int) -> Array[Control]:
	var out: Array[Control] = []
	var hand: Node = _board.hand_for(pid)
	if hand:
		for card: Control in hand.managed_cards:
			if is_instance_valid(card):
				out.append(card)
	if out.is_empty():
		var space: Control = _board.hand_space_for(pid)
		if space:
			out.append(space)
	return out


## `control`, or the control that reveals it while a collapsed mobile
## container hides it.
func _reachable(control: Control) -> Control:
	if control == null or not _board.mobile.is_mobile_layout:
		return control
	var mobile: MobileLayout = _board.mobile
	if mobile.fab.is_action_button(control):
		return control if mobile.fab.is_expanded() else mobile.fab.main_button()
	# A closed tray slides off screen but stays visible: ask the tray.
	var tracker := _tracker_node()
	if tracker and (control == tracker or tracker.is_ancestor_of(control)):
		return control if mobile.trays.is_tracker_open() else mobile.trays.tracker_toggle_button()
	var log_panel: Control = _board.get_node_or_null("LogPanel")
	if log_panel and (control == log_panel or log_panel.is_ancestor_of(control)):
		return control if mobile.trays.is_log_open() else mobile.trays.log_toggle_button()
	return control


## The tracker VBox; the mobile layout reparents it into a tray, so it is
## found once by name and cached.
func _tracker_node() -> Control:
	if _tracker == null or not is_instance_valid(_tracker):
		_tracker = _board.find_child(TRACKER_NAME, true, false) as Control
	return _tracker


func _seat_board(pid: int) -> Control:
	return _board.board_for(pid)

