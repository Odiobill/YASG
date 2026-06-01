extends Node

## Local TCP server that captures the OAuth redirect from the IndieNexus hosted
## auth page. Listens on [code]localhost:8499[/code], extracts the auth code from
## the callback URL, and emits [signal code_received].
##
## This node is managed internally by [IndieNexusClient] during the
## [method IndieNexusClient.authenticate] flow. Game code should not
## instantiate this directly.

# ── Signals ───────────────────────────────────────────────────────────────────

## Emitted when an auth code is received (or the server times out).
## [param code] The auth code string, or an empty string on timeout / cancellation.
signal code_received(code: String)

# ── Configuration ─────────────────────────────────────────────────────────────

const PORT := 8499
const BIND_ADDRESS := "127.0.0.1"
const TIMEOUT_SECONDS := 120.0
const POLL_INTERVAL := 0.1

# ── Internal State ────────────────────────────────────────────────────────────

var _server: TCPServer
var _peer: StreamPeerTCP
var _time_elapsed: float = 0.0
var _code: String = ""
var _done: bool = false


# ── Lifecycle ─────────────────────────────────────────────────────────────────

func _ready() -> void:
	start_server()


func _process(delta: float) -> void:
	if _done:
		return

	_time_elapsed += delta

	# Timeout check
	if _time_elapsed > TIMEOUT_SECONDS:
		_done = true
		code_received.emit("")
		return

	# Poll for new connections if we don't have an active peer
	if _peer == null:
		if _server.is_connection_available():
			_peer = _server.take_connection()
			if _peer == null:
				return
			# Give the client a moment to send the HTTP request
			return

	# Read the HTTP request from the peer
	if _peer != null and _peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		# Poll until we have data
		if _peer.get_available_bytes() == 0:
			return

		var request_data := _peer.get_utf8_string(_peer.get_available_bytes())
		_code = _extract_code(request_data)

		# Send HTTP response
		var response := _build_response(_code)
		_peer.put_data(response.to_utf8_buffer())

		_done = true
		code_received.emit(_code)


# ── Public Methods ────────────────────────────────────────────────────────────

## Starts the TCP server on [code]localhost:8499[/code].
## Called automatically by [method _ready].
func start_server() -> void:
	_server = TCPServer.new()
	var err := _server.listen(PORT, BIND_ADDRESS)
	if err != OK:
		push_error("IndieNexus AuthServer: Failed to listen on %s:%d (error %d)" % [BIND_ADDRESS, PORT, err])
		code_received.emit("")
		_done = true
		return
	print_rich("[color=#6366f1][b]IndieNexus AuthServer[/b][/color]: Listening on %s:%d" % [BIND_ADDRESS, PORT])


## Stops the TCP server and cleans up.
## Call this after receiving the code to free the port.
func stop_server() -> void:
	if _peer != null:
		_peer.disconnect_from_host()
		_peer = null
	if _server != null and _server.is_listening():
		_server.stop()
	_done = true


# ── Internal: HTTP Parsing ────────────────────────────────────────────────────

func _extract_code(request_data: String) -> String:
	# Look for: GET /callback?code=XXXX HTTP/1.1
	var lines := request_data.split("\n")
	if lines.size() == 0:
		return ""

	var first_line := lines[0].strip_edges()
	# Expected format: "GET /callback?code=XXXXX HTTP/1.1"
	if not first_line.begins_with("GET "):
		return ""

	var parts := first_line.split(" ")
	if parts.size() < 2:
		return ""

	var path := parts[1]

	# Extract ?code= from the path
	var query_start := path.find("?")
	if query_start == -1:
		return ""

	var query_string := path.substr(query_start + 1)
	for param in query_string.split("&"):
		var kv := param.split("=")
		if kv.size() == 2 and kv[0] == "code":
			return kv[1].uri_decode()

	return ""


# ── Internal: HTTP Response ───────────────────────────────────────────────────

func _build_response(code: String) -> String:
	var status_line: String
	var body: String

	if code.is_empty():
		status_line = "HTTP/1.1 400 Bad Request"
		body = """<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><title>IndieNexus - Error</title></head>
<body style="font-family:system-ui,sans-serif;text-align:center;padding-top:60px;background:#0f0f0f;color:#eee">
<h1 style="color:#ef4444">Authentication Failed</h1>
<p>No authorization code was received. Please try again.</p>
</body>
</html>"""
	else:
		status_line = "HTTP/1.1 200 OK"
		body = """<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><title>IndieNexus - Authenticated</title></head>
<body style="font-family:system-ui,sans-serif;text-align:center;padding-top:60px;background:#0f0f0f;color:#eee">
<h1 style="color:#6366f1">Authenticated!</h1>
<p>You are now logged in. Return to the game to continue.</p>
</body>
</html>"""

	var headers := PackedStringArray([
		"Content-Type: text/html; charset=utf-8",
		"Content-Length: " + str(body.to_utf8_buffer().size()),
		"Connection: close",
	])

	return status_line + "\r\n" + "\r\n".join(headers) + "\r\n\r\n" + body
