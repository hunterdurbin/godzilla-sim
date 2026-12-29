extends RefCounted
## The board's looking (LookController; hunterdurbin/godzilla-sim-issue-tracker#279)
## on the real board by real mouse clicks, seat 0's main phase. Each click
## goes through BoardInputRouter as a read-only INSPECT:
##   A  the discard pile opens its viewer, newest card first;
##   B  your own monster deck opens its viewer;
##   C  a zone's stack (two battle cards) opens the stack viewer;
##   D  the monster's zone shows the monster, the monster under it, then the
##      zone's battle card;
##   E  a strategy slot holding EBP05-058 shows it, its stacked card, then
##      the battle-card stack placed under it;
##   F  a right-click on a zone zooms its top card;
##   G  a deck search minimized by its View Board waits on the minimize chip
##      while a viewer opens on the board; the chip brings it back;
##   H  hovering a battle card, then a strategy card, shows it in the preview
##      on the right (desktop only: mobile shows none).
## Run: .claude/skills/verify/scenario.sh <godot> .claude/skills/verify/scenarios/viewers.gd <shots>
## (SCENARIO_MOBILE=1 for the mobile layout).

const BATTLE := "ESD01-008"
const BATTLE_2 := "ESD01-009"
const STRATEGY := "EBP05-058"


func run(v: Node) -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	await _until_main(v, 0)
	var me: PlayerState = v.gs.players[0]
	# --- Stage seat 0's board ---
	var discards: Array[String] = []
	for id: String in [BATTLE, BATTLE_2, BATTLE]:
		var card: Dictionary = v.ed.mint_card(id)
		v.ed.add_to_discard(0, card)
		discards.append(str(card["id"]))
	var zone := 2 # Zone 3: not the monster's
	var bottom: Dictionary = v.ed.mint_card(BATTLE)
	var top: Dictionary = v.ed.mint_card(BATTLE_2)
	v.ed.add_to_zone(0, zone, bottom, true)
	v.ed.add_to_zone(0, zone, top, true)
	var monster_idx: int = me.monster_zone - 1
	var under_monster: Dictionary = v.ed.mint_card(BATTLE)
	v.ed.add_to_zone(0, monster_idx, under_monster, true)
	var stacked_monster: Dictionary = {}
	if not me.monster_deck.is_empty():
		stacked_monster = v.ed.remove_from_monster_deck(0, 0)
		v.ed.stack_under_monster(0, stacked_monster)
	var strategy: Dictionary = v.ed.mint_card(STRATEGY)
	v.ed.set_strategy(0, 0, strategy)
	var stacked: Dictionary = v.ed.mint_card(BATTLE)
	v.ed.add_under_strategy(0, 0, stacked, true)
	# EBP05-058 holds battle-card stacks under it; the editor has no op for
	# that, so the scenario places one the way the card's effect does.
	var held_top: Dictionary = v.ed.mint_card(BATTLE_2)
	var held_under: Dictionary = v.ed.mint_card(BATTLE)
	me.place_stack_under_strategy(str(strategy["id"]), [held_top, held_under])
	await v.wait(0.6)
	var board: Control = v.board.board_for(0)
	var ok := true

	# --- A: discard pile ---
	_click(v, _center(board.discard_display))
	await v.wait(0.5)
	var discard_view: CardGridViewerUI = v.board.discard_view_overlay
	var newest_first: Array[String] = discards.duplicate()
	newest_first.reverse()
	ok = _expect(v, "A discard", discard_view, newest_first) and ok
	v.shot("a_discard")
	await _escape(v)

	# --- B: own monster deck ---
	_click(v, _center(board.monster_info_display))
	await v.wait(0.5)
	var deck_ids: Array[String] = []
	for card: Dictionary in me.monster_deck:
		deck_ids.append(str(card["id"]))
	ok = _expect(v, "B monster deck", v.board.monster_deck_view_overlay, deck_ids) and ok
	v.shot("b_monster_deck")
	await _escape(v)

	# --- C: a zone's stack ---
	_click(v, _center(board.zone_slots[zone]))
	await v.wait(0.5)
	var stack_view: CardGridViewerUI = v.board.zone_stack_view_overlay
	ok = _expect(v, "C zone stack", stack_view, [str(top["id"]), str(bottom["id"])]) and ok
	v.shot("c_zone_stack")
	await _escape(v)

	# --- D: the monster's zone ---
	_click(v, _center(board.zone_slots[monster_idx]))
	await v.wait(0.5)
	var monster_ids: Array[String] = [str(me.current_monster["id"])]
	if not stacked_monster.is_empty():
		monster_ids.append(str(stacked_monster["id"]))
	monster_ids.append(str(under_monster["id"]))
	ok = _expect(v, "D monster zone", stack_view, monster_ids) and ok
	v.shot("d_monster_zone")
	await _escape(v)

	# --- E: EBP05-058 with its stacks ---
	_click(v, _center(board.strategy_slots[0]))
	await v.wait(0.5)
	ok = _expect(v, "E strategy", stack_view, [str(strategy["id"]), str(stacked["id"]),
			str(held_top["id"]), str(held_under["id"])]) and ok
	v.shot("e_strategy_stacks")
	await _escape(v)

	# --- F: zoom ---
	_click(v, _center(board.zone_slots[zone]), MOUSE_BUTTON_RIGHT)
	await v.wait(0.5)
	var zoom: CardZoomOverlayUI = v.board.card_zoom_overlay
	v.note("F zoom visible=%s" % zoom.visible)
	v.shot("f_zoom")
	if not zoom.visible:
		v.note("FAIL F the right-click zoomed nothing")
		ok = false
	await _escape(v)

	# --- G: the minimize chip parks a prompt ---
	var pool: Array[Dictionary] = []
	pool.assign(me.main_deck.slice(0, 3))
	var picked: Array = [null]
	var ask := func() -> void:
		@warning_ignore("redundant_await") # PlayerInput port: SignalPlayerInput awaits
		picked[0] = await v.tm.player_input.search_cards(0, pool, pool, "viewers: search", true)
	ask.call()
	await v.wait(0.6)
	v.board.deck_search_view_board.pressed.emit()
	await v.wait(0.4)
	var chip: MinimizeChip = v.board.look.minimize_chip
	v.note("G parked chip=%s search=%s" % [chip.visible, v.board.deck_search_overlay.visible])
	v.shot("g1_parked")
	if not chip.visible or v.board.deck_search_overlay.visible:
		v.note("FAIL G View Board did not park the deck search on the chip")
		ok = false
	_click(v, _center(board.discard_display))
	await v.wait(0.5)
	v.note("G viewer while parked=%s" % discard_view.visible)
	v.shot("g2_viewer_while_parked")
	if not discard_view.visible:
		v.note("FAIL G the discard viewer did not open while a prompt was parked")
		ok = false
	discard_view.try_close()
	await v.wait(0.3)
	chip.pressed.emit()
	await v.wait(0.4)
	v.note("G restored chip=%s search=%s" % [chip.visible, v.board.deck_search_overlay.visible])
	v.shot("g3_restored")
	if chip.visible or not v.board.deck_search_overlay.visible:
		v.note("FAIL G the chip did not bring the deck search back")
		ok = false
	v.board.deck_search_skip.pressed.emit()
	await v.wait(0.4)

	# --- H: hover preview ---
	var hovered: Array[Control] = [board.zone_slots[zone], board.strategy_slots[0]]
	var expected: Array[Dictionary] = [top, strategy]
	for i in range(hovered.size()):
		_hover(v, _center(hovered[i]))
		await v.wait(0.4)
		var preview: Control = v.board.look.preview_card
		var shown: bool = preview.is_visible_in_tree()
		v.note("H preview visible=%s card=%s" % [shown, preview.card_data.get("id", "")])
		v.shot("h%d_preview" % (i + 1))
		if shown == v.board.mobile.is_mobile_layout \
				or (shown and str(preview.card_data.get("id", "")) != str(expected[i]["id"])):
			v.note("FAIL H the hover preview is wrong")
			ok = false
	v.note("RESULT %s" % ("ok" if ok else "FAIL"))


## The viewer is open and shows exactly `ids`, in order.
func _expect(v: Node, label: String, viewer: CardGridViewerUI, ids: Array[String]) -> bool:
	var shown: Array[String] = []
	for card: Dictionary in viewer.cards:
		shown.append(str(card.get("id", "")))
	v.note("%s visible=%s title=%s cards=%s" % [label, viewer.visible, viewer._title.text,
			shown if shown.size() <= 8 else "%d, from %s" % [shown.size(), shown[0]]])
	if not viewer.visible or shown != ids:
		v.note("FAIL %s expected %s" % [label, ids])
		return false
	return true


func _until_main(v: Node, seat: int) -> void:
	for _i in range(160):
		if v.gs.current_player_id == seat and v.tm.flow_state == TurnManager.FlowState.AWAITING_ACTION:
			return
		v.close_overlays()
		if v.board.btn_confirm.visible and not v.board.btn_confirm.disabled:
			v.board.btn_confirm.pressed.emit()
		await v.wait(0.25)


## A board control's drawn center (strategy slots are drawn rotated).
func _center(control: Control) -> Vector2:
	return (control.get_global_transform() * Rect2(Vector2.ZERO, control.size)).abs().get_center()


func _hover(v: Node, point: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = point
	ev.global_position = point
	v.get_viewport().push_input(ev, true)


func _click(v: Node, point: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.position = point
		ev.global_position = point
		v.get_viewport().push_input(ev, true)


## Esc: the overlay ladder closes the open viewer or zoom.
func _escape(v: Node) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = KEY_ESCAPE
		ev.physical_keycode = KEY_ESCAPE
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await v.wait(0.1)
	await v.wait(0.3)
