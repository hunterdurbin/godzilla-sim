extends LobbyDecks

## A lobby's LobbyDecks with no connection: records what it would send,
## ["host", json], ["client", your_deck, host_deck] or ["server", payload].

var sent: Array = []


func _send_to_host(payload_json: String) -> void:
	sent.append(["host", payload_json])


func _send_to_client(your_deck: DeckCheck.State, host_deck: DeckCheck.State) -> void:
	sent.append(["client", your_deck, host_deck])


func _send_to_server(payload: Dictionary) -> void:
	sent.append(["server", payload])
