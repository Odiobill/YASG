class_name IndieNexusClient
extends Node

## A Godot 4.x plugin wrapping the [url=https://indienexus.io]IndieNexus[/url] REST API.
##
## The [b]IndieNexusClient[/b] provides digital ownership verification, purchase history,
## asset listing, and airdrop functionality for Godot games. Zero crypto — all blockchain
## operations are handled server-side by IndieNexus.
## [br][br]
## [b]Authentication Flow[/b][br]
## Call [method authenticate] to open the browser for OAuth login. The client starts a
## local TCP server on port 8499, captures the redirect, exchanges the auth code for a
## JWT, and persists the token to [code]user://indienexus_auth.cfg[/code] for future
## sessions.
## [br][br]
## [b]Usage Example[/b][br]
## [codeblock]
## @onready var indienexus: IndieNexusClient = $IndieNexusClient
##
## func _ready():
##     if indienexus.is_authenticated():
##         check_ownership()
##     else:
##         await indienexus.authenticate()
##
## func check_ownership():
##     var result = await indienexus.owns("product-uuid-here")
##     if result and result.owned:
##         print("Player owns this product!")
## [/codeblock]
## [br][br]
## [b]API Key Operations[/b][br]
## For server-authoritative operations like airdrops, use [method airdrop] with a
## project API key (generated in the IndieNexus Dashboard). JWT methods use the
## OAuth token; airdrop uses the [code]X-API-Key[/code] header.
## [br][br]
## [b]Token Refresh[/b][br]
## Access tokens expire after 7 days. On a 401 response, the client automatically
## attempts a refresh via [code]POST /v1/auth/refresh[/code]. If the refresh fails,
## [signal auth_expired] is emitted and [method authenticate] must be called again.

# ── Signals ───────────────────────────────────────────────────────────────────

## Emitted when authentication completes successfully.
## [param user_id] The authenticated user's ID.
signal authenticated(user_id: String)

## Emitted when authentication fails.
## [param reason] A human-readable error description.
signal auth_failed(reason: String)

## Emitted when the access token expires and the refresh token is also invalid.
## The game should call [method authenticate] again to re-authenticate.
signal auth_expired()

## Emitted after every API request completes (for debugging or generic handling).
## [param result] The parsed response (Dictionary, Array, or null on error).
signal completed(result)

## Emitted when an API request fails with an error.
## [param error] A Dictionary with [code] and [message] keys, or a String.
signal error(error)

# ── Public Properties ─────────────────────────────────────────────────────────

## Base URL for the IndieNexus API (default: [code]http://localhost:3002[/code]).
## Set this to your production API URL for release builds.
@export var base_url: String = "http://localhost:3002"

## The current access token (JWT). Read-only; set via [method authenticate].
var jwt: String = ""

## The current refresh token. Read-only; set via [method authenticate].
var refresh_token: String = ""

## The authenticated user's ID. Read-only; set via [method authenticate].
var user_id: String = ""

## If [code]true[/code], logs all HTTP requests and responses to the Godot console.
## Can also be set in Project Settings under [code]indienexus/config/global/debug[/code].
@export var debug: bool = false

# ── Internal State ────────────────────────────────────────────────────────────

var _http: HTTPRequest
var _last_result_code: int = 0
var _last_response_code: int = 0
var _last_headers: PackedStringArray = []
var _last_body: PackedByteArray = []

const CONFIG_PATH := "user://indienexus_auth.cfg"
const CONFIG_SECTION := "auth"

# Auth page lives on the store (port 3000), not the API (port 3002).
const AUTH_PAGE_URL := "http://localhost:3000/auth/login"
const AUTH_REDIRECT_URI := "http://localhost:8499/callback"


# ── Lifecycle ─────────────────────────────────────────────────────────────────

func _ready() -> void:
	_http = HTTPRequest.new()
	add_child(_http)
	_load_project_settings()
	_load_jwt_from_config()


func _load_project_settings() -> void:
	if ProjectSettings.has_setting("indienexus/config/global/base_url"):
		base_url = ProjectSettings.get_setting("indienexus/config/global/base_url")
	if ProjectSettings.has_setting("indienexus/config/global/debug"):
		debug = ProjectSettings.get_setting("indienexus/config/global/debug")


# ── Authentication ────────────────────────────────────────────────────────────

## Returns [code]true[/code] if a JWT is currently loaded.
func is_authenticated() -> bool:
	return jwt != ""


## Opens the browser for OAuth login, starts a local TCP server to capture the
## redirect, exchanges the auth code for a JWT, and persists the tokens.
## [br][br]
## [b]Returns:[/b] [code]true[/code] on success, [code]false[/code] on failure.
## Emits [signal authenticated] or [signal auth_failed].
func authenticate() -> bool:
	# Load the auth server script
	var AuthServer = load("res://addons/indienexus/auth_server.gd")
	if not AuthServer:
		push_error("IndieNexus: Failed to load auth_server.gd")
		auth_failed.emit("Failed to load auth server script")
		return false

	var server: Node = AuthServer.new()
	add_child(server)

	# Open browser to the IndieNexus hosted auth page
	var auth_url := AUTH_PAGE_URL + "?redirect_uri=" + AUTH_REDIRECT_URI.uri_encode()
	if debug:
		print_rich("[color=#6366f1][b]IndieNexus[/b][/color]: Opening browser → ", auth_url)
	var err := OS.shell_open(auth_url)
	if err != OK:
		if debug:
			push_warning("IndieNexus: OS.shell_open() failed (error %d). Please open this URL manually:\n  %s" % [err, auth_url])
		else:
			push_warning("IndieNexus: OS.shell_open() failed (error %d). Please open this URL manually:\n  %s" % [err, auth_url])

	# Wait for the auth code from the TCP server
	var code: String = await server.code_received
	server.stop_server()
	server.queue_free()

	if code.is_empty():
		auth_failed.emit("No auth code received — OAuth login was cancelled or timed out")
		return false

	# Exchange the code for tokens
	var token_result = await _api_post("/v1/auth/token", JSON.stringify({"code": code}))
	if token_result == null or not token_result is Dictionary:
		auth_failed.emit("Failed to exchange auth code for token")
		return false

	if token_result.has("error"):
		auth_failed.emit(str(token_result.error))
		return false

	jwt = token_result.get("accessToken", "")
	refresh_token = token_result.get("refreshToken", "")
	user_id = token_result.get("userId", "")

	if jwt.is_empty():
		auth_failed.emit("Server returned an empty access token")
		return false

	_save_jwt_to_config()
	authenticated.emit(user_id)
	if debug:
		print_rich("[color=#6366f1][b]IndieNexus[/b][/color]: Authenticated as user ", user_id)
	return true


# ── Ownership ─────────────────────────────────────────────────────────────────

## Checks whether the authenticated user owns a specific product.
## [br][br]
## [param product_id] The product UUID to check.
## [br][br]
## [b]Returns:[/b] A Dictionary [code]{ owned: bool, product_id: String, asset_id?: String, tx_hash?: String }[/code],
## or [code]null[/code] on error.
func owns(product_id: String) -> Variant:
	if not is_authenticated():
		push_error("IndieNexus: Not authenticated. Call authenticate() first.")
		return null

	var result = await _api_get("/v1/users/" + user_id + "/owns/" + product_id)
	completed.emit(result)
	return result


## Lists all assets owned by the authenticated user, optionally filtered by project.
## [br][br]
## [param project_id] If provided, only returns assets from this project.
## [br][br]
## [b]Returns:[/b] An Array of Dictionaries
## [code][{ product_id: String, asset_id: String, acquired_at: String }, ...][/code],
## or [code]null[/code] on error.
func get_assets(project_id: String = "") -> Variant:
	if not is_authenticated():
		push_error("IndieNexus: Not authenticated. Call authenticate() first.")
		return null

	var path := "/v1/users/" + user_id + "/assets"
	if not project_id.is_empty():
		path += "?project_id=" + project_id.uri_encode()

	var result = await _api_get(path)
	completed.emit(result)
	return result


# ── Purchases ─────────────────────────────────────────────────────────────────

## Lists the authenticated user's purchases.
## [br][br]
## [param status] Comma-separated status filter (e.g. [code]"pending,paid,issued"[/code]).
## [param since] ISO 8601 timestamp to filter purchases created after this date.
## [br][br]
## [b]Returns:[/b] An Array of Dictionaries
## [code][{ purchase_id: String, product_id: String, status: String, tx_hash?: String, asset_id?: String, created_at: String }, ...][/code],
## or [code]null[/code] on error.
func get_purchases(status: String = "", since: String = "") -> Variant:
	if not is_authenticated():
		push_error("IndieNexus: Not authenticated. Call authenticate() first.")
		return null

	var query_parts: Array[String] = []
	if not status.is_empty():
		query_parts.append("status=" + status.uri_encode())
	if not since.is_empty():
		query_parts.append("since=" + since.uri_encode())

	var path := "/v1/users/" + user_id + "/purchases"
	if query_parts.size() > 0:
		path += "?" + "&".join(query_parts)

	var result = await _api_get(path)
	completed.emit(result)
	return result


# ── Airdrops (Admin) ──────────────────────────────────────────────────────────

## Creates an airdrop for a user. Requires a project API key.
## [br][br]
## [param product_id] The product UUID to airdrop.
## [param api_key] A valid project API key (generated in the IndieNexus Dashboard).
## [param target_user_id] The user who will receive the asset. Defaults to the authenticated user.
## [param reason] Optional human-readable reason for the airdrop.
## [br][br]
## [b]Returns:[/b] A Dictionary with the airdrop result, or [code]null[/code] on error.
func airdrop(product_id: String, api_key: String, target_user_id: String = "", reason: String = "", metadata: Dictionary = {}) -> Variant:
	var uid := target_user_id if not target_user_id.is_empty() else user_id
	if uid.is_empty():
		push_error("IndieNexus: No user_id available. Authenticate first or provide target_user_id.")
		return null

	var body_dict := {
		"user_id": uid,
		"product_id": product_id,
	}
	if not reason.is_empty():
		body_dict["reason"] = reason
	if metadata.size() > 0:
		body_dict["metadata"] = metadata

	var body := JSON.stringify(body_dict)

	var headers := {
		"Content-Type": "application/json",
		"X-API-Key": api_key,
	}

	var result = await _api_post_with_headers("/v1/airdrops", body, headers)
	completed.emit(result)
	return result


# ── Internal: HTTP Helpers ────────────────────────────────────────────────────

func _api_get(path: String) -> Variant:
	return await _api_request(HTTPClient.METHOD_GET, path, "")


func _api_post(path: String, body: String) -> Variant:
	return await _api_request(HTTPClient.METHOD_POST, path, body)


func _api_post_with_headers(path: String, body: String, extra_headers: Dictionary) -> Variant:
	var headers := _make_headers()
	for key in extra_headers:
		headers[key] = str(extra_headers[key])
	return await _api_request(HTTPClient.METHOD_POST, path, body, headers)


func _api_request(method: HTTPClient.Method, path: String, body: String, custom_headers: Dictionary = {}) -> Variant:
	var url := base_url + path
	var headers := _make_headers()
	for key in custom_headers:
		headers[key] = str(custom_headers[key])

	if debug:
		print_rich("[color=#6366f1][b]IndieNexus[/b][/color]: %s %s" % [_method_name(method), url])

	var err := _http.request(url, _dict_to_packed_string_array(headers), method, body)
	if err != OK:
		push_error("IndieNexus: HTTP request failed with error %d" % err)
		error.emit("HTTP request error: %d" % err)
		return null

	var result: Array = await _http.request_completed
	_last_result_code = result[0] as int
	_last_response_code = result[1] as int
	_last_headers = result[2] as PackedStringArray
	_last_body = result[3] as PackedByteArray

	if debug:
		print_rich("[color=#6366f1][b]IndieNexus[/b][/color]: ← %d (%d bytes)" % [_last_response_code, _last_body.size()])

	# Handle 401 — attempt token refresh
	if _last_response_code == 401 and is_authenticated():
		if debug:
			print_rich("[color=#6366f1][b]IndieNexus[/b][/color]: 401 received, attempting token refresh...")
		var refreshed := await _refresh_token()
		if refreshed:
			# Retry the original request with the new token
			if debug:
				print_rich("[color=#6366f1][b]IndieNexus[/b][/color]: Retrying %s %s with new token" % [_method_name(method), url])
			err = _http.request(url, _dict_to_packed_string_array(_make_headers()), method, body)
			if err == OK:
				result = await _http.request_completed
				_last_result_code = result[0] as int
				_last_response_code = result[1] as int
				_last_headers = result[2] as PackedStringArray
				_last_body = result[3] as PackedByteArray

	# Parse response body
	if _last_body.size() == 0:
		return {}

	var body_text := _last_body.get_string_from_utf8()
	var json := JSON.new()
	var parse_err := json.parse(body_text)
	if parse_err != OK:
		push_error("IndieNexus: Failed to parse JSON response: %s" % json.get_error_message())
		error.emit("JSON parse error")
		return null

	var data: Variant = json.get_data()

	# Check for API-level error
	if data is Dictionary and data.has("error"):
		error.emit(data.error)
		return data

	return data


# ── Internal: Token Management ────────────────────────────────────────────────

func _refresh_token() -> bool:
	if refresh_token.is_empty():
		auth_expired.emit()
		return false

	var body := JSON.stringify({"refreshToken": refresh_token})
	# Use a separate request without the current JWT (which is expired)
	var headers := {"Content-Type": "application/json"}
	var url := base_url + "/v1/auth/refresh"

	var err := _http.request(url, _dict_to_packed_string_array(headers), HTTPClient.METHOD_POST, body)
	if err != OK:
		auth_expired.emit()
		return false

	var result: Array = await _http.request_completed
	var response_code := result[1] as int
	var response_body: PackedByteArray = result[3]

	if response_code != 200:
		# Refresh failed — clear tokens and signal expiry
		jwt = ""
		refresh_token = ""
		user_id = ""
		_save_jwt_to_config()
		auth_expired.emit()
		return false

	var body_text := response_body.get_string_from_utf8()
	var json := JSON.new()
	json.parse(body_text)
	var data: Variant = json.get_data()

	if data is Dictionary and data.has("accessToken"):
		jwt = data.accessToken
		_save_jwt_to_config()
		if debug:
			print_rich("[color=#6366f1][b]IndieNexus[/b][/color]: Token refreshed successfully")
		return true

	auth_expired.emit()
	return false


# ── Internal: Headers ─────────────────────────────────────────────────────────

func _make_headers() -> Dictionary:
	var headers := {
		"Content-Type": "application/json",
	}
	if not jwt.is_empty():
		headers["Authorization"] = "Bearer " + jwt
	return headers


# ── Internal: Config Persistence ──────────────────────────────────────────────

func _save_jwt_to_config() -> void:
	var config := ConfigFile.new()
	config.set_value(CONFIG_SECTION, "jwt", jwt)
	config.set_value(CONFIG_SECTION, "refresh_token", refresh_token)
	config.set_value(CONFIG_SECTION, "user_id", user_id)
	config.save(CONFIG_PATH)


func _load_jwt_from_config() -> void:
	if not FileAccess.file_exists(CONFIG_PATH):
		return

	var config := ConfigFile.new()
	var err := config.load(CONFIG_PATH)
	if err != OK:
		return

	jwt = config.get_value(CONFIG_SECTION, "jwt", "")
	refresh_token = config.get_value(CONFIG_SECTION, "refresh_token", "")
	user_id = config.get_value(CONFIG_SECTION, "user_id", "")

	if debug and is_authenticated():
		print_rich("[color=#6366f1][b]IndieNexus[/b][/color]: Restored session for user ", user_id)


# ── Internal: Utilities ───────────────────────────────────────────────────────

func _dict_to_packed_string_array(d: Dictionary) -> PackedStringArray:
	var arr: PackedStringArray = []
	for key in d:
		arr.append(str(key) + ": " + str(d[key]))
	return arr


func _method_name(method: HTTPClient.Method) -> String:
	match method:
		HTTPClient.METHOD_GET:    return "GET"
		HTTPClient.METHOD_POST:   return "POST"
		HTTPClient.METHOD_PUT:    return "PUT"
		HTTPClient.METHOD_DELETE: return "DELETE"
		_:                       return "?"
