extends Node
## Serves one file over HTTP on this machine, for a test or a driver scene
## that downloads something for real. `requests` counts the downloads.

var body: PackedByteArray = []
var requests: int = 0

var _server := TCPServer.new()
var _peers: Array[StreamPeerTCP] = []


## The file's URL, once `content` is being served; "" when no port is free.
func serve(content: PackedByteArray) -> String:
	body = content
	if _server.listen(0, "127.0.0.1") != OK:
		return ""
	return "http://127.0.0.1:%d/update" % _server.get_local_port()


func _process(_delta: float) -> void:
	while _server.is_connection_available():
		_peers.append(_server.take_connection())
	for peer: StreamPeerTCP in _peers.duplicate():
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_peers.erase(peer)
		elif peer.get_available_bytes() > 0:
			peer.get_data(peer.get_available_bytes())
			requests += 1
			peer.put_data(("HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % body.size()).to_utf8_buffer())
			peer.put_data(body)


func _exit_tree() -> void:
	_server.stop()
	_peers.clear()
