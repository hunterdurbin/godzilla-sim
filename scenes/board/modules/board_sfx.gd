class_name BoardSfx
extends Node

## Sound concern for the game board (GameBoard's, and the dedicated server's
## HeadlessBoard). Subscribes itself to MatchHost / TurnManager /
## ActionHandler / EffectHandler signals and plays the matching SFX —
## game_board.gd handlers keep only their visual/log/broadcast concerns.
##
## On the multiplayer host every played sound is also queued on
## MultiplayerSync, which piggybacks it on the next state broadcast (the
## client plays envelope sounds directly).
##
## Binds on GameSession.session_started, which fires on initial host start
## AND on every rematch (start_host_session), so rebinding is automatic.
## All connects are idempotent — double-bind cannot double-play.

## The moments of a hosted start that sound (play_start_sounds): the human
## here is offered the first-player choice, the first player is decided, a
## loaded save resumes.
enum StartMoment { CHOICE_OFFERED, DECIDED, RESUMED }

var _board: Node
var _session: GameSession
var _sync: MultiplayerSync


func _ready() -> void:
	_board = get_parent()
	var session_node := _board.get_node_or_null("GameSession")
	if session_node == null:
		push_error("[BoardSfx] No GameSession sibling — sounds will not bind.")
		return
	_session = session_node
	_sync = BoardModule.find_multiplayer_sync(self)
	if _sync == null:
		push_warning("[BoardSfx] No MultiplayerSync under GameSession — remote peers will not hear sounds.")
	_session.session_started.connect(_bind)


## Play a sound locally; on the authoritative side of a multiplayer match
## (listen host or dedicated server) also buffer it for the next state
## broadcast so remote clients hear it.
func play(sound_name: String) -> void:
	SfxManager.play(sound_name)
	if _sync and _sync.is_multiplayer_match and _sync.net.is_host():
		_sync.queue_sound(sound_name)


## The start sounds, the one rule for every mode, played at each `moment`
## of a hosted start:
## - online: game_start once the first player is decided;
## - Head-to-head with a bot: game_start as the human here is offered the
##   choice, then game_setup as the first player is decided;
## - All Together with a bot: game_start alone, as the drawn first player is
##   decided (its one moment: game_setup would play on top of it);
## - otherwise (hotseat, All Together without a bot): game_setup as the
##   first player is decided;
## - a resumed save: game_setup.
## GameBoardLocalSeats calls it as the choice is offered; the other two
## moments are MatchHost's signals.
func play_start_sounds(moment: StartMoment) -> void:
	for sound_name in start_sounds(moment, _session.table):
		play(sound_name)


## The sounds play_start_sounds plays at `moment` of a start at `table`.
static func start_sounds(moment: StartMoment, table: TableView) -> Array[String]:
	var sounds: Array[String] = []
	if moment == StartMoment.RESUMED:
		sounds.append("game_setup")
		return sounds
	if table.has_remote_seats():
		if moment == StartMoment.DECIDED:
			sounds.append("game_start")
		return sounds
	var with_bot := table.has_kind(TableView.SeatKind.BOT)
	if with_bot and moment == StartMoment.CHOICE_OFFERED:
		sounds.append("game_start")
	elif moment == StartMoment.DECIDED:
		sounds.append("game_start" if with_bot and not table.is_head_to_head() else "game_setup")
	return sounds


func _bind() -> void:
	var tm: TurnManager = _session.turn_manager
	if tm == null:
		return # Client peer: sounds arrive via the state broadcast envelope
	var host := _session.match_host
	if host: # null where a match is built without one (unit tests)
		BoardModule.connect_once(host.first_player_decided, _on_first_player_decided)
		BoardModule.connect_once(host.match_resumed, _on_match_resumed)
	var ev: GameEvents = tm.events
	var eh: EffectHandler = tm.effect_handler
	BoardModule.connect_once(tm.turn_started, _on_turn_started)
	BoardModule.connect_once(ev.cards_drawn, _on_cards_drawn)
	BoardModule.connect_once(ev.cards_discarded_from_hand, _on_cards_discarded_from_hand)
	BoardModule.connect_once(ev.rage_gained, _on_rage_gained)
	BoardModule.connect_once(ev.strategy_card_played, _on_strategy_card_played)
	BoardModule.connect_once(ev.battle_card_played, _on_battle_card_played)
	BoardModule.connect_once(ev.monster_advanced, _on_monster_advanced)
	BoardModule.connect_once(ev.battle_card_crushed, _on_battle_card_crushed)
	BoardModule.connect_once(ev.counter_succeeded, _on_counter_succeeded)
	BoardModule.connect_once(ev.counter_failed, _on_counter_failed)
	BoardModule.connect_once(eh.card_evolved, _on_card_evolved)
	BoardModule.connect_once(eh.card_destroyed, _on_card_destroyed)
	for player in tm.game_state.players:
		BoardModule.connect_once(player.discard_reshuffled, _on_discard_reshuffled)


func _on_first_player_decided(_seat: int) -> void:
	play_start_sounds(StartMoment.DECIDED)


func _on_match_resumed() -> void:
	play_start_sounds(StartMoment.RESUMED)


func _on_turn_started(_player_id: int) -> void:
	play("turn_start")


func _on_cards_drawn(_player_id: int, _count: int) -> void:
	play("card_draw")


func _on_cards_discarded_from_hand(_player_id: int, _cards: Array) -> void:
	play("card_discard")


func _on_rage_gained(_player_id: int, _new_rage: int) -> void:
	play("gain_rage")


func _on_strategy_card_played(_player_id: int, _card: Dictionary, _strategy_index: int) -> void:
	play("card_play")


func _on_battle_card_played(_player_id: int, _card: Dictionary, _zone_index: int) -> void:
	play("card_play")


func _on_monster_advanced(_player_id: int, _from_zone: int, _to_zone: int) -> void:
	play("monster_advance")


func _on_battle_card_crushed(_player_id: int, _zone_index: int, _card: Dictionary) -> void:
	play("card_destroy")


func _on_counter_succeeded(_player_id: int, _total_cp: int, _threat: int, _rage_threat: int, _effect_threat: int) -> void:
	play("counter_success")


func _on_counter_failed(_player_id: int, _total_cp: int, _threat: int, _rage_threat: int, _effect_threat: int) -> void:
	play("counter_fail")


func _on_card_evolved(_player_id: int, _card: Dictionary, _zone_index: int) -> void:
	play("card_evolve")


func _on_card_destroyed(_player_id: int, _zone_index: int) -> void:
	play("card_destroy")


func _on_discard_reshuffled(_moved_cards: Array) -> void:
	play("deck_shuffle")
