extends RefCounted

## A lobby under test: the real scene with a recording LobbyDecks, two saved
## decks to pick (LEGAL, and SMALL, which isn't legal), and NetworkManager set
## as its connection would. restore() puts everything back.
##
##   _lobby = LobbySetup.new(self, "res://scenes/lobby/LanLobby.tscn")
##   func after_test() -> void: _lobby.restore()

const Decks := preload("res://tests/fixtures/deck_payloads.gd")
const RecordingDecks := preload("res://tests/fixtures/recording_lobby_decks.gd")
const LEGAL := "zz Legal (383)"
const SMALL := "zz Small (383)"
const CFG := "user://deck_select.cfg"
const NET_FIELDS: Array[String] = ["mode", "format", "opponent_connected",
		"version_verified", "is_public_room", "host_peer_id"]

var scene: Control
var decks: RecordingDecks
var _net: Dictionary = {}
var _seat: int
var _selections: Array
var _cfg: Variant = null # the remembered pick's file, null when there was none


## `script` stands in for the scene's own (a subclass of it).
func _init(suite: Node, scene_path: String, script: GDScript = null) -> void:
	for field in NET_FIELDS:
		_net[field] = NetworkManager.get(field)
	_seat = NetworkManager.local_player_id
	_selections = DecklistManager._player_decks.duplicate()
	if FileAccess.file_exists(CFG):
		_cfg = FileAccess.get_file_as_string(CFG)
	save(LEGAL, Decks.legal())
	save(SMALL, Decks.too_small())
	scene = (load(scene_path) as PackedScene).instantiate()
	if script != null:
		scene.set_script(script)
	scene.get_node("LobbyDecks").set_script(RecordingDecks)
	suite.add_child(scene)
	decks = scene.get_node("LobbyDecks")
	scene.deck_select.clear_selection()


static func save(deck_name: String, payload: Dictionary) -> void:
	DecklistManager.save_decklist(deck_name, payload["monster"], payload["main"])


## Connected and seated: a host (seat 0) or a client (seat 1), versions agreed.
func connect_as(mode: NetworkManager.Mode, format: String = "") -> void:
	NetworkManager.mode = mode
	NetworkManager.format = format
	NetworkManager.local_player_id = 0 if NetworkManager.is_host() else 1
	# With no connection this peer's id is 1; a client's host is another peer.
	NetworkManager.host_peer_id = 1 if NetworkManager.is_host() else 2
	NetworkManager.opponent_connected = true
	NetworkManager.version_verified = true


## Click a deck in the picker.
func pick(deck_name: String) -> void:
	scene.deck_select.select_deck(deck_name)
	scene.deck_select.deck_selected.emit(deck_name)


func status() -> String:
	return scene.status_label.text


func restore() -> void:
	scene.free()
	for deck_name in [LEGAL, SMALL]:
		if not DecklistManager.load_decklist(deck_name).is_empty():
			DecklistManager.delete_decklist(deck_name)
	for field in NET_FIELDS:
		NetworkManager.set(field, _net[field])
	NetworkManager.local_player_id = _seat
	if NetworkManager.multiplayer.multiplayer_peer == null: # disconnect_game's
		NetworkManager.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	DecklistManager._player_decks = _selections
	if _cfg == null:
		DirAccess.remove_absolute(CFG)
	else:
		FileAccess.open(CFG, FileAccess.WRITE).store_string(_cfg)
