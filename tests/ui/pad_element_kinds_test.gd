extends Node

## What each element kind of the pad cursor does, mode by mode
## (hunterdurbin/godzilla-sim-issue-tracker#371): whether the cursor may
## rest there, and what A and Y do. Boots real boards, places GamepadBoardNav's
## cursor on one element of each kind, presses the real pad actions and
## compares what happened with GOLDEN, one line per mode and element.
##
## The IntentPolicy refuses every intent it is asked about and records it, so
## no press changes the match or closes a prompt: every row of a mode starts
## from the same board. Looking (zooms, viewers) is never refused: it is read
## off the overlays, then closed.
##
## A line is `<mode> | <element> | <usable> | A <effect> | Y <effect>`:
##   usable  `yes`, `no`, or `jailed` (usable, but this prompt keeps the
##           cursor off it); A and Y are pressed only on a `yes`
##   effect  `-` for nothing, else what was seen: `zoom <card>`,
##           `discard viewer`, `monster deck viewer`, `stack viewer`, `chat`,
##           `press` (a chrome button's own press), `setting`, `cursor <area>`
##           (the bumper jump), or the refused intent
##
## Not here: the log's A on the mobile layout (it opens the chat bar, which
## needs a virtual keyboard headless does not have).
##
## Run:
##   tests/ui/run_ui_tests.sh <godot> PadElementKindsTest

const SettingsOverride := preload("res://tests/ui/settings_override.gd")
const PlayerBoardScript := preload("res://scenes/board/player_board.gd")

const MONSTER := "ESD01-001" # also both monsters in play: same rank, so playable
const BATTLE := "ESD01-008"
const STRATEGY := "ESD01-016"
const DISCARDED := "ESD01-009"

## The kinds that sit on a playmat, on the bottom board: the monster's zone,
## a zone with a battle card, an empty one, the rest once each.
const PLAYMAT: Array[String] = ["bot_z1", "bot_z5", "bot_z4", "bot_strategy_0", "bot_strategy_1",
		"bot_discard", "bot_monster_deck", "bot_deck", "bot_rage", "bot_cp_total", "bot_threat_total"]
const CHROME: Array[String] = ["log_panel", "trk_0", "ap_sort_hand", "ap_end_main", "ap_play_battle", "ap_confirm"]

const GOLDEN := """
browse | hand_0 | yes | A BEGIN_ACTION PLAY_MONSTER source=pad | Y zoom ESD01-001
browse | hand_1 | yes | A BEGIN_ACTION PLAY_BATTLE source=pad | Y zoom ESD01-008
browse | hand_2 | yes | A BEGIN_ACTION PLAY_STRATEGY source=pad | Y zoom ESD01-016
browse | opp_hand_0 | yes | A zoom OPP | Y zoom OPP
browse | bot_z1 | yes | A stack viewer | Y zoom ESD01-001
browse | bot_z5 | yes | A stack viewer | Y zoom ESD01-008
browse | bot_z4 | yes | A - | Y -
browse | bot_strategy_0 | yes | A stack viewer | Y zoom ESD01-016
browse | bot_strategy_1 | yes | A - | Y -
browse | bot_discard | yes | A discard viewer | Y zoom ESD01-009
browse | bot_monster_deck | yes | A monster deck viewer | Y -
browse | bot_deck | yes | A - | Y -
browse | bot_rage | yes | A - | Y -
browse | bot_cp_total | yes | A - | Y -
browse | bot_threat_total | yes | A - | Y -
browse | top_z1 | yes | A - | Y -
browse | log_panel | yes | A chat | Y -
browse | trk_0 | yes | A setting | Y -
browse | ap_sort_hand | yes | A press | Y -
browse | ap_end_main | yes | A END_MAIN source=end_main_button | Y -
browse | ap_play_battle | yes | A BEGIN_ACTION PLAY_BATTLE source=action_button | Y -
browse | ap_confirm | no
browse | stack_0 | no
browse | hint_0 | no
browse | choice_0 | no
browse | sys_log | no
browse | sys_turns | no
browse, effects up | stack_0 | yes | A - | Y zoom ESD01-016
browse, effects up | trk_0 | no
browse, face down | opp_hand_0 | yes | A - | Y -
browse, in flight | hand_0 | no
browse, in flight | opp_hand_0 | no
card_to_zone | hand_1 | yes | A - | Y zoom ESD01-008
card_to_zone | opp_hand_0 | yes | A zoom OPP | Y zoom OPP
card_to_zone | bot_z1 | yes | A - | Y zoom ESD01-001
card_to_zone | bot_z5 | yes | A - | Y zoom ESD01-008
card_to_zone | bot_z4 | yes | A PLAY PLAY_BATTLE zone=3 source=pad | Y -
card_to_zone | bot_strategy_0 | yes | A - | Y zoom ESD01-016
card_to_zone | bot_strategy_1 | yes | A - | Y -
card_to_zone | bot_discard | yes | A discard viewer | Y zoom ESD01-009
card_to_zone | bot_monster_deck | yes | A monster deck viewer | Y -
card_to_zone | bot_deck | yes | A - | Y -
card_to_zone | bot_rage | yes | A - | Y -
card_to_zone | bot_cp_total | yes | A - | Y -
card_to_zone | bot_threat_total | yes | A - | Y -
card_to_zone | top_z1 | yes | A - | Y -
card_to_zone | top_z5 | yes | A - | Y zoom ESD01-001
card_to_zone | log_panel | yes | A chat | Y -
card_to_zone | trk_0 | no
card_to_zone | ap_sort_hand | yes | A press | Y -
card_to_zone | ap_end_main | no
card_to_zone | ap_play_battle | no
card_to_zone | ap_confirm | no
card_to_zone | stack_0 | yes | A - | Y zoom ESD01-016
card_to_zone | hint_0 | no
card_to_zone, RB | trk_0 | yes | A setting | Y -
play_strategy | hand_1 | yes | A - | Y zoom ESD01-008
play_strategy | opp_hand_0 | yes | A zoom OPP | Y zoom OPP
play_strategy | bot_z1 | yes | A - | Y zoom ESD01-001
play_strategy | bot_z5 | yes | A - | Y zoom ESD01-008
play_strategy | bot_z4 | yes | A - | Y -
play_strategy | bot_strategy_0 | yes | A - | Y zoom ESD01-016
play_strategy | bot_strategy_1 | yes | A PICK_STRATEGY board=0 strategy=1 source=strategy_slot | Y -
play_strategy | bot_discard | yes | A discard viewer | Y zoom ESD01-009
play_strategy | bot_monster_deck | yes | A monster deck viewer | Y -
play_strategy | bot_deck | yes | A - | Y -
play_strategy | bot_rage | yes | A - | Y -
play_strategy | bot_cp_total | yes | A - | Y -
play_strategy | bot_threat_total | yes | A - | Y -
play_strategy | top_z1 | yes | A - | Y -
play_strategy | top_z5 | yes | A - | Y zoom ESD01-001
play_strategy | log_panel | yes | A chat | Y -
play_strategy | trk_0 | no
play_strategy | ap_sort_hand | yes | A press | Y -
play_strategy | ap_end_main | no
play_strategy | ap_play_battle | no
play_strategy | ap_confirm | no
play_strategy | stack_0 | yes | A - | Y zoom ESD01-016
play_strategy | hint_0 | no
play_strategy, RB | trk_0 | yes | A setting | Y -
zone_target | hand_1 | yes | A - | Y zoom ESD01-008
zone_target | opp_hand_0 | yes | A zoom OPP | Y zoom OPP
zone_target | bot_z1 | yes | A - | Y zoom ESD01-001
zone_target | bot_z5 | yes | A PICK_ZONE board=0 zone=4 source=zone_slot | Y zoom ESD01-008
zone_target | bot_z4 | yes | A PICK_ZONE board=0 zone=3 source=zone_slot | Y -
zone_target | bot_strategy_0 | yes | A - | Y zoom ESD01-016
zone_target | bot_strategy_1 | yes | A - | Y -
zone_target | bot_discard | yes | A discard viewer | Y zoom ESD01-009
zone_target | bot_monster_deck | yes | A monster deck viewer | Y -
zone_target | bot_deck | yes | A - | Y -
zone_target | bot_rage | yes | A - | Y -
zone_target | bot_cp_total | yes | A - | Y -
zone_target | bot_threat_total | yes | A - | Y -
zone_target | top_z1 | yes | A - | Y -
zone_target | top_z5 | yes | A - | Y zoom ESD01-001
zone_target | log_panel | yes | A chat | Y -
zone_target | trk_0 | no
zone_target | ap_sort_hand | yes | A press | Y -
zone_target | ap_end_main | no
zone_target | ap_play_battle | no
zone_target | ap_confirm | no
zone_target | stack_0 | yes | A - | Y zoom ESD01-016
zone_target | hint_0 | yes | A zoom ESD01-016 | Y zoom ESD01-016
zone_target, RB | trk_0 | yes | A setting | Y -
zones_target | hand_1 | yes | A - | Y zoom ESD01-008
zones_target | opp_hand_0 | yes | A zoom OPP | Y zoom OPP
zones_target | bot_z1 | yes | A - | Y zoom ESD01-001
zones_target | bot_z5 | yes | A TOGGLE_PICK board=0 zone=4 source=zone_slot | Y zoom ESD01-008
zones_target | bot_z4 | yes | A TOGGLE_PICK board=0 zone=3 source=zone_slot | Y -
zones_target | bot_strategy_0 | yes | A - | Y zoom ESD01-016
zones_target | bot_strategy_1 | yes | A - | Y -
zones_target | bot_discard | yes | A discard viewer | Y zoom ESD01-009
zones_target | bot_monster_deck | yes | A monster deck viewer | Y -
zones_target | bot_deck | yes | A - | Y -
zones_target | bot_rage | yes | A - | Y -
zones_target | bot_cp_total | yes | A - | Y -
zones_target | bot_threat_total | yes | A - | Y -
zones_target | top_z1 | yes | A - | Y -
zones_target | top_z5 | yes | A - | Y zoom ESD01-001
zones_target | log_panel | yes | A chat | Y -
zones_target | trk_0 | no
zones_target | ap_sort_hand | yes | A press | Y -
zones_target | ap_end_main | no
zones_target | ap_play_battle | no
zones_target | ap_confirm | yes | A ANSWER board=0 value=[] source=confirm_button | Y -
zones_target | stack_0 | yes | A - | Y zoom ESD01-016
zones_target | hint_0 | yes | A zoom ESD01-016 | Y zoom ESD01-016
zones_target, RB | trk_0 | yes | A setting | Y -
strategy_target | hand_1 | yes | A - | Y zoom ESD01-008
strategy_target | opp_hand_0 | yes | A zoom OPP | Y zoom OPP
strategy_target | bot_z1 | yes | A stack viewer | Y zoom ESD01-001
strategy_target | bot_z5 | yes | A stack viewer | Y zoom ESD01-008
strategy_target | bot_z4 | yes | A - | Y -
strategy_target | bot_strategy_0 | yes | A PICK_STRATEGY board=0 strategy=0 source=strategy_slot | Y zoom ESD01-016
strategy_target | bot_strategy_1 | yes | A - | Y -
strategy_target | bot_discard | yes | A discard viewer | Y zoom ESD01-009
strategy_target | bot_monster_deck | yes | A monster deck viewer | Y -
strategy_target | bot_deck | yes | A - | Y -
strategy_target | bot_rage | yes | A - | Y -
strategy_target | bot_cp_total | yes | A - | Y -
strategy_target | bot_threat_total | yes | A - | Y -
strategy_target | top_z1 | yes | A - | Y -
strategy_target | top_z5 | yes | A stack viewer | Y zoom ESD01-001
strategy_target | log_panel | yes | A chat | Y -
strategy_target | trk_0 | no
strategy_target | ap_sort_hand | yes | A press | Y -
strategy_target | ap_end_main | no
strategy_target | ap_play_battle | no
strategy_target | ap_confirm | no
strategy_target | stack_0 | yes | A - | Y zoom ESD01-016
strategy_target | hint_0 | yes | A zoom ESD01-016 | Y zoom ESD01-016
strategy_target, RB | trk_0 | yes | A setting | Y -
hand_select | hand_0 | no
hand_select | hand_1 | yes | A PICK_HAND_CARD PLAY_BATTLE card=ESD01-008 source=hand_card | Y zoom ESD01-008
hand_select | hand_2 | no
hand_select | opp_hand_0 | jailed
hand_select | bot_z5 | jailed
hand_select | hint_0 | no
hand_select | ap_cancel | jailed
hand_card_selection | hand_0 | yes | A PICK_HAND_CARD card=ESD01-001 source=hand_card | Y zoom ESD01-001
hand_card_selection | hand_1 | yes | A PICK_HAND_CARD card=ESD01-008 source=hand_card | Y zoom ESD01-008
hand_card_selection | hand_2 | no
hand_card_selection | opp_hand_0 | jailed
hand_card_selection | bot_z5 | jailed
hand_card_selection | hint_0 | jailed
hand_card_selection | ap_cancel | no
hand_discard | hand_0 | yes | A TOGGLE_PICK card=ESD01-001 source=hand_card | Y zoom ESD01-001
hand_discard | hand_1 | yes | A TOGGLE_PICK card=ESD01-008 source=hand_card | Y zoom ESD01-008
hand_discard | hand_2 | yes | A TOGGLE_PICK card=ESD01-016 source=hand_card | Y zoom ESD01-016
hand_discard | opp_hand_0 | jailed
hand_discard | bot_z5 | jailed
hand_discard | hint_0 | jailed
hand_discard | ap_cancel | no
confirm | ap_confirm | yes | A END_MAIN source=confirm_button | Y -
confirm | ap_cancel | yes | A CANCEL source=cancel_button | Y -
confirm | ap_end_main | no
confirm | hand_1 | jailed
confirm | bot_z5 | jailed
choice | choice_0 | yes | A ANSWER value=0 source=choice_button | Y -
choice | choice_1 | yes | A ANSWER value=1 source=choice_button | Y -
choice | stack_0 | yes | A - | Y zoom ESD01-016
choice | hint_0 | jailed
choice | hand_1 | jailed
choice | opp_hand_0 | jailed
choice | bot_z5 | jailed
choice, RB | trk_0 | yes | A setting | Y -
choice, option refused | choice_1 | no
choice, roaming | hand_1 | yes | A - | Y zoom ESD01-008
choice, roaming | opp_hand_0 | yes | A zoom OPP | Y zoom OPP
choice, roaming | bot_z1 | yes | A stack viewer | Y zoom ESD01-001
choice, roaming | bot_z5 | yes | A stack viewer | Y zoom ESD01-008
choice, roaming | bot_z4 | yes | A - | Y -
choice, roaming | bot_strategy_0 | yes | A stack viewer | Y zoom ESD01-016
choice, roaming | bot_strategy_1 | yes | A - | Y -
choice, roaming | bot_discard | yes | A discard viewer | Y zoom ESD01-009
choice, roaming | bot_monster_deck | yes | A monster deck viewer | Y -
choice, roaming | bot_deck | yes | A - | Y -
choice, roaming | bot_rage | yes | A - | Y -
choice, roaming | bot_cp_total | yes | A - | Y -
choice, roaming | bot_threat_total | yes | A - | Y -
choice, roaming | top_z1 | yes | A - | Y -
choice, roaming | log_panel | yes | A - | Y -
choice, roaming | trk_0 | no
choice, roaming | ap_sort_hand | yes | A - | Y -
choice, roaming | ap_end_main | no
choice, roaming | ap_play_battle | no
choice, roaming | ap_confirm | no
choice, roaming | hint_0 | yes | A zoom ESD01-008 | Y zoom ESD01-008
choice, roaming, RB | trk_0 | yes | A - | Y -
opponent_choice | hand_1 | yes | A - | Y zoom ESD01-008
opponent_choice | bot_z1 | yes | A stack viewer | Y zoom ESD01-001
opponent_choice | bot_z5 | yes | A stack viewer | Y zoom ESD01-008
opponent_choice | bot_z4 | yes | A - | Y -
opponent_choice | bot_strategy_0 | yes | A stack viewer | Y zoom ESD01-016
opponent_choice | bot_strategy_1 | yes | A - | Y -
opponent_choice | bot_discard | yes | A discard viewer | Y zoom ESD01-009
opponent_choice | bot_monster_deck | yes | A monster deck viewer | Y -
opponent_choice | bot_deck | yes | A - | Y -
opponent_choice | bot_rage | yes | A - | Y -
opponent_choice | bot_cp_total | yes | A - | Y -
opponent_choice | bot_threat_total | yes | A - | Y -
opponent_choice | log_panel | yes | A chat | Y -
opponent_choice | trk_0 | no
opponent_choice | ap_sort_hand | yes | A press | Y -
opponent_choice | ap_end_main | no
opponent_choice | ap_play_battle | no
opponent_choice | ap_confirm | no
opponent_choice | top0_z1 | yes | A ANSWER board=1 value=1 source=pad | Y -
opponent_choice | top0_z5 | yes | A ANSWER board=1 value=1 source=pad | Y zoom ESD01-001
opponent_choice | top0_z4 | yes | A ANSWER board=1 value=1 source=pad | Y -
opponent_choice | top0_strategy_0 | yes | A ANSWER board=1 value=1 source=pad | Y -
opponent_choice | top0_strategy_1 | yes | A ANSWER board=1 value=1 source=pad | Y -
opponent_choice | top0_discard | yes | A ANSWER board=1 value=1 source=pad | Y -
opponent_choice | top0_monster_deck | yes | A ANSWER board=1 value=1 source=pad | Y -
opponent_choice | top0_deck | yes | A ANSWER board=1 value=1 source=pad | Y -
opponent_choice | top0_rage | yes | A ANSWER board=1 value=1 source=pad | Y -
opponent_choice | top0_cp_total | yes | A ANSWER board=1 value=1 source=pad | Y -
opponent_choice | top0_threat_total | yes | A ANSWER board=1 value=1 source=pad | Y -
opponent_choice | top2_z3 | yes | A - | Y -
mobile browse | sys_log | yes | A cursor log | Y -
mobile browse | sys_turns | yes | A cursor trk | Y -
mobile browse | log_panel | yes | A - | Y -
mobile browse, log hidden | log_panel | yes | A - | Y -
mobile choice, roaming | sys_log | yes | A - | Y -
mobile choice, roaming | sys_turns | yes | A - | Y -
mobile choice, roaming | log_panel | yes | A - | Y -
"""


## Refuses what a press asks for and records it; answers offer probes yes.
class RefusingPolicy extends IntentPolicy:
	var refused: Array[String] = []

	func allows(intent: BoardIntent) -> bool:
		if intent.source == BoardIntent.PROBE:
			return true
		var line: String = BoardIntent.Kind.keys()[intent.kind]
		if intent.action >= 0:
			line += " " + CardEnums.ActionType.keys()[intent.action]
		if not intent.card_id.is_empty():
			line += " card=" + CardUtils.base_id({"id": intent.card_id})
		if intent.board_pid >= 0:
			line += " board=%d" % intent.board_pid
		if intent.zone >= 0:
			line += " zone=%d" % intent.zone
		if intent.strategy_idx >= 0:
			line += " strategy=%d" % intent.strategy_idx
		if intent.value != null:
			line += " value=" + str(intent.value)
		refused.append("%s source=%s" % [line, intent.source])
		return false


var _board: Node
var _nav: GamepadBoardNav
var _policy: RefusingPolicy
var _settings: Dictionary = {} # SettingsOverride snapshot
var _lines: Array[String] = []
## The chrome buttons' own presses seen since the last `_seen`.
var _chrome_presses: int = 0


func _tick(frames: int) -> void:
	for i in range(frames):
		await get_tree().process_frame


func _tap(action: StringName) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _tick(2)


## The physical press that hands the board to the pad.
func _take_over() -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = JOY_BUTTON_DPAD_DOWN
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _tick(3)


## Restores on any exit that frees the scene, not only the pass.
func _exit_tree() -> void:
	SettingsOverride.restore(_settings)


func _ready() -> void:
	FlightQueue.forced_mode = GameSettings.AnimationSpeed.OFF
	GamepadInput._map = GlyphDB.default_map()
	_settings = SettingsOverride.enter_memory_only()
	await get_tree().process_frame
	GameSettings.use_mobile_layout = false
	await _run_head_to_head()
	await _run_all_together()
	GameSettings.use_mobile_layout = true
	await _run_mobile()
	var golden := GOLDEN.strip_edges().split("\n")
	for i in range(maxi(golden.size(), _lines.size())):
		var want: String = golden[i] if i < golden.size() else "(no line)"
		var got: String = _lines[i] if i < _lines.size() else "(no line)"
		if want != got:
			print("all lines:\n%s" % "\n".join(_lines))
			print("PAD_ELEMENT_KINDS_FAIL: line %d\n  want %s\n  got  %s" % [i + 1, want, got])
			AppQuit.quit(get_tree(), 1)
			return
	print("PAD_ELEMENT_KINDS_PASS")
	AppQuit.quit(get_tree(), 0)


# --- The boards ---

func _boot(config: SessionConfig = null) -> TurnManager:
	_board = load("res://scenes/board/GameBoard.tscn").instantiate()
	if config:
		_board.session_config_override = config
	get_tree().root.add_child(_board)
	await _tick(30)
	var tm: TurnManager = _board.session.turn_manager
	for _i in range(600):
		if tm.flow_state == TurnManager.FlowState.AWAITING_ACTION and not _board.action_pending:
			break
		if _board.btn_confirm.visible and not _board.btn_confirm.disabled:
			_board.btn_confirm.pressed.emit()
		await _tick(1)
	assert(tm.flow_state == TurnManager.FlowState.AWAITING_ACTION, "the board never awaited an action")
	_nav = _board.get_node("GamepadBoardNav")
	await _take_over()
	assert(_nav.snapshot().active, "the pad does not drive the board")
	_policy = RefusingPolicy.new()
	_board.input_router.policy = _policy
	_board.sort_hand_button.pressed.connect(func() -> void: _chrome_presses += 1)
	return tm


## Seat 0's board with one card in every place, and a hand of one monster,
## one battle and one strategy card (in that order).
func _fill(tm: TurnManager) -> void:
	var ed := BoardEditor.new(tm)
	tm.game_state.current_player_id = 0
	var p0: PlayerState = tm.game_state.players[0]
	for seat: int in [0, 1]:
		ed.set_current_monster(seat, ed.mint_card(MONSTER), "gone")
	ed.set_monster_zone(0, 1)
	ed.set_monster_zone(1, 5)
	for zone in range(8):
		while not p0.zones[zone].is_empty():
			ed.remove_from_zone(0, zone, 0)
	ed.add_to_zone(0, 4, ed.mint_card(BATTLE), true)
	ed.set_strategy(0, 0, ed.mint_card(STRATEGY))
	ed.add_to_discard(0, ed.mint_card(DISCARDED))
	while not p0.hand.is_empty():
		ed.remove_from_hand(0, 0)
	for id: String in [MONSTER, BATTLE, STRATEGY]:
		ed.add_to_hand(0, ed.mint_card(id))
	await _tick(5)
	_board.selection.update_action_buttons(tm.rules_engine.get_valid_actions(tm.game_state))
	await _tick(2)


func _close_board() -> void:
	_board.queue_free()
	await _tick(3)


func _run_head_to_head() -> void:
	var tm := await _boot()
	await _fill(tm)
	var hand: Array[String] = ["hand_0", "hand_1", "hand_2"]
	var opp_card: Control = _board.hand_for(1).managed_cards[0]
	# The opponent's first card, known to the golden.
	opp_card.card_data = opp_card.card_data.duplicate()
	opp_card.card_data["id"] = "OPP"
	await _record("browse", hand + ["opp_hand_0"] + PLAYMAT + ["top_z1"] + CHROME
			+ ["stack_0", "hint_0", "choice_0", "sys_log", "sys_turns"])
	# Collapses the tracker for the rest of this board: its labels are stops
	# only behind RB (_record_tracker).
	_board.effect_stack.show_stack([
		{"base_id": STRATEGY, "label": "Pending", "player_id": 0, "status": "pending"},
	])
	await _tick(2)
	await _record("browse, effects up", ["stack_0", "trk_0"])

	# A face-down card of the opponent's: a stop that shows nothing.
	opp_card.is_face_down = true
	await _record("browse, face down", ["opp_hand_0"])
	opp_card.is_face_down = false
	# A card still flying in is no stop, in either fan.
	var own_card: Control = _board.hand_for(0).managed_cards[0]
	for card: Control in [own_card, opp_card]:
		PlayerBoardScript.hide_for_flight(card)
	await _record("browse, in flight", ["hand_0", "opp_hand_0"])
	for card: Control in [own_card, opp_card]:
		PlayerBoardScript.show_after_flight(card)

	var asks: BoardAsks = _board.asks
	var free: Array = ["hand_1", "opp_hand_0"] + PLAYMAT + ["top_z1", "top_z5"] + CHROME + ["stack_0", "hint_0"]
	for ask: BoardAsk in [
		ZoneSlotStage.new(0, "", [2, 3]),
		StrategySlotStage.new(0, "", [1]),
		ZoneTargetAsk.new(0, 0, [3, 4], "pick", false, "", STRATEGY),
		ZonesTargetAsk.new(0, 0, [3, 4], 2, true, "pick", STRATEGY),
		StrategyTargetAsk.new(0, 0, [0], "pick", STRATEGY),
	]:
		asks.open(ask)
		await _tick(3)
		await _record(_nav.snapshot().mode, free)
		await _record_tracker(_nav.snapshot().mode)
		asks.close()
		await _tick(2)

	var hand_jail: Array = hand + ["opp_hand_0", "bot_z5", "hint_0", "ap_cancel"]
	for ask: BoardAsk in [
		CardPickStage.new(0, CardEnums.ActionType.PLAY_BATTLE, [1]),
		HandCardAsk.new(0, [0, 1], "pick", false, STRATEGY),
		HandDiscardAsk.new(0, 1, STRATEGY),
	]:
		asks.open(ask)
		await _tick(3)
		await _record(_nav.snapshot().mode, hand_jail)
		asks.close()
		await _tick(2)

	asks.open(EndMainConfirmStage.new(0))
	await _tick(3)
	await _record(_nav.snapshot().mode, ["ap_confirm", "ap_cancel", "ap_end_main", "hand_1", "bot_z5"])
	asks.close()
	await _tick(2)

	var options: Array[String] = ["first", "second"]
	asks.open(ChoiceAsk.new(0, options, "choose", [BATTLE, BATTLE]))
	await _tick(4)
	await _record("choice", ["choice_0", "choice_1", "stack_0", "hint_0", "hand_1", "opp_hand_0", "bot_z5"])
	await _record_tracker("choice")
	var second: Button = _board.selection.choice_panel().buttons[1]
	second.disabled = true
	await _record("choice, option refused", ["choice_1"])
	second.disabled = false
	_nav.place_cursor("choice_0")
	await _tap(&"pad_chat") # Select: the read-only roam
	assert(_nav.debug_state()["choice_roaming"], "Select did not start the roam")
	await _record("choice, roaming", ["hand_1", "opp_hand_0"] + PLAYMAT + ["top_z1"] + CHROME + ["hint_0"])
	await _record_tracker("choice, roaming")
	assert(asks.is_open(ChoiceAsk.KIND) and _nav.debug_state()["choice_roaming"], "a press ended the roam")
	asks.close()
	await _close_board()


## The choose-opponent prompt, on a four-seat All Together board.
func _run_all_together() -> void:
	var config := SessionConfig.from_singletons()
	config.table = GameState.Table.ALL_TOGETHER
	config.seat_count = 4
	for i in range(config.player_names.size(), 4):
		config.player_names.append("Player %d" % (i + 1))
	var tm := await _boot(config)
	await _fill(tm)
	var candidates: Array[int] = [1, 2]
	_board.asks.open(OpponentChoiceAsk.new(0, candidates, "pick", PlayerInput.OpponentChoice.PLAYER))
	await _tick(3)
	var ids: Array = ["hand_1"] + PLAYMAT + CHROME
	for id in PLAYMAT: # the row's first board, a candidate
		ids.append(id.replace("bot_", "top0_"))
	ids.append("top2_z3") # not a candidate
	await _record(_nav.snapshot().mode, ids)
	await _close_board()


## The mobile layout's tray toggles, and the log the bumper slides in.
func _run_mobile() -> void:
	var tm := await _boot()
	await _fill(tm)
	assert(_board.mobile.is_mobile_layout, "the board is not on the mobile layout")
	var ids: Array[String] = ["sys_log", "sys_turns", "log_panel"]
	await _record("mobile browse", ids)
	_board.get_node("LogPanel").visible = false
	await _record("mobile browse, log hidden", ["log_panel"])
	_board.get_node("LogPanel").visible = true
	var options: Array[String] = ["first", "second"]
	_board.asks.open(ChoiceAsk.new(0, options, "choose"))
	await _tick(4)
	_nav.place_cursor("choice_0")
	await _tap(&"pad_chat")
	assert(_nav.debug_state()["choice_roaming"], "Select did not start the roam")
	await _record("mobile choice, roaming", ids)
	_board.asks.close()
	await _close_board()


# --- Reading a row ---

func _record(mode: String, ids: Array) -> void:
	for id: String in ids:
		var node: Dictionary = _nav.debug_graph().get(id, {})
		var usable := "no"
		if node.get("usable", false):
			usable = "jailed" if node["jailed_out"] else "yes"
		var line := "%s | %s | %s" % [mode, id, usable]
		if usable == "yes":
			for button: Array in [["A", &"pad_confirm"], ["Y", &"pad_inspect"]]:
				line += " | %s %s" % [button[0], await _press(id, button[1])]
		_lines.append(line)


## The first tracker label as RB reaches it (it opens a collapsed tracker).
func _record_tracker(mode: String) -> void:
	await _tap(&"pad_focus_tracker")
	await _record(mode + ", RB", ["trk_0"])
	_nav.consume_cancel_for_bumper_return()
	await _tick(2)


## Presses `action` on element `id`; returns what it did, undone again.
func _press(id: String, action: StringName) -> String:
	_nav.place_cursor(id)
	await _tick(1)
	_policy.refused.clear()
	_chrome_presses = 0
	var settings_before := str(_board.turn_tracker.player_settings)
	await _tap(action)
	await _tick(2)
	var seen: Array[String] = _policy.refused.duplicate()
	var zoom: Control = _board.card_zoom_overlay
	if zoom.visible:
		seen.append("zoom %s" % CardUtils.base_id(zoom._zoomed_card.card_data))
		zoom.hide_zoom()
	for viewer: Array in [["discard viewer", _board.discard_view_overlay],
			["monster deck viewer", _board.monster_deck_view_overlay],
			["stack viewer", _board.zone_stack_view_overlay]]:
		if viewer[1].visible:
			seen.append(viewer[0])
			viewer[1].try_close()
	if _board.chat_input.has_focus():
		seen.append("chat")
		_board.chat_input.release_focus()
	if _chrome_presses > 0:
		seen.append("press")
	if str(_board.turn_tracker.player_settings) != settings_before:
		seen.append("setting")
		_board.turn_tracker.toggle_label(_board.turn_tracker.interactive_labels()[0])
	await _tick(2)
	if _nav.snapshot().element != id:
		seen.append("cursor %s" % _nav.snapshot().element.get_slice("_", 0))
		_nav.consume_cancel_for_bumper_return()
		await _tick(2)
	return "-" if seen.is_empty() else " + ".join(seen)
