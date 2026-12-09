extends RefCounted
## Game-log hover outline (hunterdurbin/godzilla-sim-issue-tracker#131, #136):
##   A: three strategies played by the Play action, each "Played … to
##      Strategy Zone" row hovered: the outline sits on that strategy card;
##   B: the opponent's three strategy cards (mirrored board) outlined;
##   C: a buried discard-pile card: the pile only, no badge;
##   D: an effect play that overloads (and one whose overload is replaced):
##      the play row first, the overload rows nested under it.
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/log_hover_outline.gd
## (SCENARIO_MOBILE=1 for the mobile layout).


func _overlay(v: Node) -> LogOutlineOverlay:
	return v.board.get_node("LogOutlineOverlay") as LogOutlineOverlay


func _hover_row(v: Node, type: String, card_id: String) -> bool:
	var view: GameLogView = v.board.log_view
	for i in range(view._rows.size() - 1, -1, -1):
		var row: GameLogRow = view._rows[i]
		if str(row.token.get("type", "")) == type and str(row.token.get("card_id", "")) == card_id:
			view._on_row_entered(row)
			return true
	return false


func _clear(v: Node) -> void:
	(v.board.log_view as GameLogView).clear_hover()
	_overlay(v).clear_targets()


func _report(v: Node, label: String, expect: Rect2) -> void:
	for r: Dictionary in _overlay(v).resolved():
		var rect: Rect2 = r["rect"]
		var global := _overlay(v).get_global_transform() * rect
		v.note("%s mode=%s role=%s rect=%s inside_expected=%s" % [label, r["mode"], r["role"], global,
				expect.grow(1.0).encloses(global)])


func run(v: Node) -> void:
	var p0: PlayerState = v.gs.players[0]
	var p1: PlayerState = v.gs.players[1]
	v.ed.set_monster_zone(1, 8) # every strategy rank is affordable
	p0.ensure_strategy_zone_count(3)
	p1.ensure_strategy_zone_count(3)
	var ids: Array[String] = []
	for base: String in ["ESD01-013", "ESD01-016", "EBP04-089"]:
		var card: Dictionary = v.ed.mint_card(base)
		ids.append(str(card["id"]))
		v.ed.add_to_hand(0, card)
	await v.wait(0.5)

	# --- A: the Play action, three strategies ---
	for id: String in ids:
		var at := -1
		for i in range(p0.hand.size()):
			if str(p0.hand[i].get("id", "")) == id:
				at = i
		await v.act(CardEnums.ActionType.PLAY_STRATEGY, {"hand_index": at})
		await v.wait(0.5)
		v.close_overlays()
	await v.wait(1.0)
	var pb0: Control = v.board.player1_board
	for slot in range(3):
		var held: Dictionary = p0.strategy_zones[slot] if slot < p0.strategy_zones.size() else {}
		var id: String = str(held.get("id", ""))
		v.note("A slot %d holds %s" % [slot + 1, id])
		if id.is_empty() or not _hover_row(v, "played_strategy", id):
			v.note("A slot %d: no row to hover" % [slot + 1])
			continue
		await v.wait(0.4)
		_report(v, "A slot %d" % [slot + 1], pb0.strategy_slots[slot].get_global_rect())
		v.shot("a%d_strategy_slot%d" % [slot + 1, slot + 1])
		_clear(v)

	# --- B: the opponent's strategy cards (mirrored board) ---
	var pb1: Control = v.board.player2_board
	for slot in range(3):
		var card: Dictionary = v.ed.mint_card("EBP04-089")
		v.ed.set_strategy(1, slot, card)
	await v.wait(0.8)
	for slot in range(3):
		var id: String = str(p1.strategy_zones[slot].get("id", ""))
		_overlay(v).show_targets([LogLocator.target(LogLocator.ROLE_AT,
				LogPlace.location(1, LogPlace.AREA_STRATEGY, slot), id)])
		await v.wait(0.4)
		_report(v, "B p2 slot %d" % [slot + 1], pb1.strategy_slots[slot].get_global_rect())
		v.shot("b%d_p2_strategy_slot%d" % [slot + 1, slot + 1])
		_overlay(v).clear_targets()

	# --- C: a buried discard-pile card ---
	var buried: Dictionary = v.ed.mint_card("ESD01-008")
	v.ed.add_to_discard(0, buried)
	v.ed.add_to_discard(0, v.ed.mint_card("ESD01-009"))
	await v.wait(0.5)
	_overlay(v).show_targets([LogLocator.target(LogLocator.ROLE_DEST,
			LogPlace.location(0, LogPlace.AREA_DISCARD), str(buried["id"]))])
	await v.wait(0.4)
	_report(v, "C buried", pb0.discard_display.get_global_rect())
	v.shot("c_buried_discard_no_badge")
	_overlay(v).clear_targets()

	# --- D: effect plays that overload ---
	var old: Dictionary = v.ed.mint_card("ESD01-008")
	v.ed.add_to_zone(0, 1, old, true)
	var played: Dictionary = v.ed.mint_card("ESD01-009")
	v.ed.add_to_hand(0, played)
	var replaced: Dictionary = v.ed.mint_card("EBP03-041") # Godzilla(2023): to the deck bottom instead
	v.ed.add_to_zone(0, 2, replaced, true)
	var played2: Dictionary = v.ed.mint_card("ESD01-010")
	v.ed.add_to_hand(0, played2)
	await v.wait(0.5)
	v.h.play_battle_card_from_hand(0, played, 1)
	v.h.play_battle_card_from_hand(0, played2, 2)
	v.h.check_timing.resolve()
	await v.wait(1.5)
	v.close_overlays()
	await v.wait(0.5)
	for line in v.log_tail(8):
		v.note("D log: " + line)
	_hover_row(v, "effect_played_card", str(played2["id"]))
	await v.wait(0.4)
	v.shot("d_effect_play_overload_nested")
	_clear(v)
