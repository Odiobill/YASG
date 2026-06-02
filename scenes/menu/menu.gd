extends Control

## Main menu for YASG. Handles snake selection, IndieNexus OAuth, and the
## custom snake unlock flow.
##
## [b]Free characters:[/b] Snek and Viper are always available — no login needed.
## Both have the same base stats. Capped at level 3.
##
## [b]Custom snakes:[/b] unlocked via IndieNexus OAuth. The game picks a random
## untaken combination from the available pool and airdrops it instantly.
## Custom snakes can reach level 5 and have better stats.
##
## [b]Settings:[/b] volume sliders and fullscreen toggle, persisted to
## ConfigfileHandler.

signal confirmed(result: bool)

enum VerificationResult { SUCCESS, CANCEL, FAILURE }

# ── Constants ─────────────────────────────────────────────────────────────────

const ASSET_BUTTON := preload("res://scenes/menu/asset_button.tscn")
const SNEK_FONT := preload("res://scenes/menu/fonts/TitanOne-Regular.ttf")
const SNEK_ICON := preload("res://scenes/menu/images/snek.png")
const VIPER_ICON := preload("res://scenes/menu/images/viper.png")

# ── Exports ───────────────────────────────────────────────────────────────────

@export var sprites: Array[Sprite2D]
@export var animation_min_time: float = 3.0
@export var animation_max_time: float = 10.0
@export var animation_min_speed: float = 0.1
@export var animation_max_speed: float = 0.2
@export var asset_box: AssetBox
@export var title_distance: float

# ── Internal State ────────────────────────────────────────────────────────────

var _animations: Array[Dictionary] = []
var _asset_buttons: Array[AssetButton] = []
var _volume_master: float
var _volume_bgm: float
var _volume_sfx: float

# ── Node References ───────────────────────────────────────────────────────────

@onready var indienexus: IndieNexusClient = $IndieNexusClient
@onready var label_title: Label = $TextureRect/LabelTitle
@onready var color_rect: ColorRect = $ColorRect
@onready var panel_confirm: Panel = $PanelConfirm
@onready var panel_settings: Panel = $PanelSettings
@onready var panel_click_shield: Panel = $PanelClickShield
@onready var container_assets: VBoxContainer = $VBoxContainerAssets
@onready var button_unlock: Button = $VBoxContainer/ButtonUnlock
@onready var button_settings: Button = $VBoxContainer/ButtonSettings
@onready var button_quit: Button = $VBoxContainer/ButtonQuit
@onready var h_slider_master: HSlider = $PanelSettings/VBoxContainer/HBoxContainerSettings/HSliderMaster
@onready var h_slider_music: HSlider = $PanelSettings/VBoxContainer/HBoxContainerSettings/HSliderMusic
@onready var h_slider_effects: HSlider = $PanelSettings/VBoxContainer/HBoxContainerSettings/HSliderEffects
@onready var check_button_full_screen: CheckButton = $CheckButtonFullScreen


# ── Lifecycle ─────────────────────────────────────────────────────────────────

func _ready() -> void:
	# Audio settings
	_volume_master = ConfigfileHandler.get_value("audio", "volume_master")
	h_slider_master.value = _volume_master
	_volume_bgm = ConfigfileHandler.get_value("audio", "volume_bgm")
	h_slider_music.value = _volume_bgm
	_volume_sfx = ConfigfileHandler.get_value("audio", "volume_sfx")
	h_slider_effects.value = _volume_sfx

	check_button_full_screen.button_pressed = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN

	# Fade-in animation
	color_rect.visible = true
	color_rect.color = Color.BLACK
	var label_position := label_title.position
	label_title.position.y -= title_distance
	panel_click_shield.visible = false
	panel_settings.visible = false
	panel_confirm.visible = false

	# Background sprite animations
	for sprite: Sprite2D in sprites:
		_animations.append({
			"sprite": sprite,
			"time_max": randf_range(animation_min_time, animation_max_time),
			"time_elapsed": 0.0,
		})

	var tween := get_tree().create_tween()
	tween.set_ease(Tween.EASE_IN)
	tween.tween_property(color_rect, "color", Color.TRANSPARENT, 1.5)
	tween.finished.connect(func(): color_rect.visible = false)

	await get_tree().create_timer(0.5).timeout
	tween = get_tree().create_tween()
	tween.set_ease(Tween.EASE_OUT)
	tween.tween_property(label_title, "position", label_position, 1.0)
	tween.finished.connect(func(): AudioManager.audio("bgm_menu").play())

	# Build asset list
	_refresh_asset_list()


# ── Frame Update ──────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	for i in _animations.size():
		_animations[i]["time_elapsed"] += delta
		if _animations[i]["time_elapsed"] > _animations[i]["time_max"]:
			_animations[i]["time_elapsed"] = 0.0
			_animations[i]["time_max"] = randf_range(animation_min_time, animation_max_time)
			_animate(
				_animations[i]["sprite"],
				_animations[i]["sprite"].hframes * randf_range(animation_min_speed, animation_max_speed)
			)


# ── Confirm Dialog ────────────────────────────────────────────────────────────

func confirm() -> bool:
	panel_click_shield.visible = true
	panel_confirm.visible = true
	var result: bool = await confirmed
	panel_confirm.visible = false
	panel_click_shield.visible = false
	return result


# ── Asset List ────────────────────────────────────────────────────────────────

## Rebuilds the asset button list. Snek and Viper are always shown.
## Custom snakes are loaded from IndieNexus if authenticated.
func _refresh_asset_list() -> void:
	_clear_asset_buttons()

	# Free characters — always available
	_add_asset_button(_make_snek_asset())
	_add_asset_button(_make_viper_asset())

	# Custom snakes — only if authenticated
	if indienexus.is_authenticated():
		await _load_custom_snakes()


func _clear_asset_buttons() -> void:
	for btn in _asset_buttons:
		btn.queue_free()
	_asset_buttons.clear()
	asset_box.asset = {}


func _add_asset_button(asset: Dictionary) -> void:
	var button := ASSET_BUTTON.instantiate() as AssetButton
	button.asset = asset
	button.asset_selected.connect(_handle_asset_selected)
	_asset_buttons.append(button)
	container_assets.add_child(button)


func _handle_asset_selected(asset: Dictionary) -> void:
	asset_box.asset = asset


# ── Free Characters ───────────────────────────────────────────────────────────

func _make_snek_asset() -> Dictionary:
	return {
		"product_id": "snek",
		"name": "SNEK",
		"snake": {
			"skin": 0,
			"is_custom": false,
		},
		"image": SNEK_ICON,
		"font": SNEK_FONT,
	}


func _make_viper_asset() -> Dictionary:
	return {
		"product_id": "viper",
		"name": "VIPER",
		"snake": {
			"skin": 1,
			"is_custom": false,
		},
		"image": VIPER_ICON,
		"font": SNEK_FONT,
	}


# ── Custom Snakes (IndieNexus) ────────────────────────────────────────────────

## Loads custom snakes owned by the authenticated user from the IndieNexus API.
func _load_custom_snakes() -> void:
	var assets = await indienexus.get_assets()
	if assets == null or not assets is Array:
		return

	for entry in assets:
		var product_id: String = entry.get("product_id", "")
		var asset_id: String = entry.get("asset_id", "")

		# Fetch product details to get metadata
		var product: Variant = await _get_json("/v1/products/" + product_id)
		if product == null:
			continue

		var metadata: Dictionary = product.get("metadata", {})
		var snake: Dictionary = _build_snake_stats(metadata, product_id, asset_id)

		var asset_dict := {
			"product_id": product_id,
			"asset_id": asset_id,
			"name": product.get("name", "Custom Snake"),
			"snake": snake,
			"image": product.get("image", null),
			"font": null,  # custom snakes use default font
		}
		_add_asset_button(asset_dict)


## Fetches a single product from the IndieNexus API.
## Uses the API key to query the collection endpoint.
func _get_json(path: String) -> Variant:
	var api_key := _get_api_key()
	var url := indienexus.base_url + path
	var headers := _dict_to_packed({"X-API-Key": api_key})
	var http := HTTPRequest.new()
	add_child(http)
	http.request(url, headers, HTTPClient.METHOD_GET, "")
	var result: Array = await http.request_completed
	http.queue_free()

	var response_code := result[1] as int
	var body: PackedByteArray = result[3]
	if response_code != 200 or body.size() == 0:
		return null

	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		return null
	return json.get_data()


## Builds snake stats from product metadata.
## Custom snakes get stats in the 0.5–1.0 range (always better than free chars).
func _build_snake_stats(metadata: Dictionary, product_id: String, asset_id: String) -> Dictionary:
	var stats: Dictionary = {
		"is_custom": true,
		"product_id": product_id,
		"asset_id": asset_id,
	}

	if metadata.has("combination_index"):
		stats["serial"] = int(metadata["combination_index"])
		# Derive skin from combination_index using the layer system
		# Layer counts: [5, 5, 5, 6, 6, 3] → 13,500 total combos
		var index: int = int(stats["serial"]) - 1
		var layer_counts := [5, 5, 5, 6, 6, 3]
		var skin_multiplier := 1
		for i in range(2, layer_counts.size()):
			skin_multiplier *= layer_counts[i]
		stats["skin"] = ((index / skin_multiplier) % layer_counts[1]) + 2

	# Copy skill values from metadata (already in 0.5-1.0 range)
	for key in ["collect_amount", "collision_drain", "dry_resistance",
			"fill_amount", "food_growth", "food_health",
			"steering_angle", "wander_drain", "wander_power"]:
		if metadata.has(key):
			stats[key] = float(metadata[key])

	return stats


# ── Unlock Flow ───────────────────────────────────────────────────────────────

## Triggered by the "Unlock Custom Snake" button.
## Authenticates the user, discovers all collections in the project,
## picks a random untaken product, and airdrops it.
func _on_button_unlock_pressed() -> void:
	button_unlock.disabled = true
	button_unlock.text = "Connecting..."
	print("[YASG] Unlock button pressed")

	# Step 1: Authenticate if needed
	if not indienexus.is_authenticated():
		print("[YASG] Not authenticated — starting OAuth...")
		var ok: bool = await indienexus.authenticate()
		if not ok:
			print("[YASG] Authentication failed")
			button_unlock.text = "Unlock Custom Snake"
			button_unlock.disabled = false
			return
		print("[YASG] Authenticated as user ", indienexus.user_id)
	else:
		print("[YASG] Already authenticated as ", indienexus.user_id)

	# Step 2: Get project ID from settings
	button_unlock.text = "Checking configuration..."
	var project_id := _get_project_id()
	print("[YASG] Project ID: '", project_id, "'")
	if project_id.is_empty():
		print("[YASG] ERROR: project_id is empty!")
		button_unlock.text = "Unlock Custom Snake"
		button_unlock.disabled = false
		return

	var api_key := _get_api_key()
	print("[YASG] API key: '", api_key.left(10), "...' (len=", api_key.length(), ")")
	if api_key.is_empty():
		print("[YASG] ERROR: api_key is empty!")
		button_unlock.text = "Unlock Custom Snake"
		button_unlock.disabled = false
		return

	# Step 3: Discover all collections in this project
	button_unlock.text = "Discovering collections..."
	var path := "/v1/projects/" + project_id + "/collections"
	print("[YASG] GET ", path)
	var collections: Variant = await _get_json(path)
	if collections == null:
		print("[YASG] ERROR: collections returned null")
		button_unlock.text = "Unlock Custom Snake"
		button_unlock.disabled = false
		return
	if not collections is Array:
		print("[YASG] ERROR: collections is not an Array, got ", typeof(collections))
		button_unlock.text = "Unlock Custom Snake"
		button_unlock.disabled = false
		return
	print("[YASG] Found ", collections.size(), " collections")
	if collections.size() == 0:
		print("[YASG] ERROR: zero collections")
		button_unlock.text = "Unlock Custom Snake"
		button_unlock.disabled = false
		return

	# Step 4: Build taken set from all collections
	button_unlock.text = "Checking availability..."
	var taken: Array[int] = []
	var first_product_id: String = ""
	for coll in collections:
		if not coll is Dictionary:
			continue
		var coll_id: String = coll.get("id", "")
		print("[YASG] Collection: ", coll.get("name", "?"), " (", coll_id, ")")
		if coll_id.is_empty():
			continue

		# Find one product to airdrop
		if first_product_id.is_empty():
			var products: Variant = await _get_json("/v1/collections/" + coll_id + "/products")
			print("[YASG]   products: ", "null" if products == null else ("Array[" + str(products.size() if products is Array else 0) + "]" if products is Array else str(typeof(products))))
			if products is Array and products.size() > 0 and products[0] is Dictionary:
				first_product_id = products[0].get("id", "")
				print("[YASG]   first_product_id = ", first_product_id)

		# Get issued metadata
		var issued: Variant = await _get_json("/v1/collections/" + coll_id + "/issued-metadata")
		print("[YASG]   issued-metadata: ", "null" if issued == null else ("Array[" + str(issued.size() if issued is Array else 0) + "]" if issued is Array else str(typeof(issued))))
		if issued == null or not issued is Array:
			continue
		for entry in issued:
			if not entry is Dictionary:
				continue
			var meta: Dictionary = entry.get("metadata", {})
			if meta.has("combination_index"):
				taken.append(int(meta["combination_index"]))

	print("[YASG] first_product_id = '", first_product_id, "'")
	if first_product_id.is_empty():
		print("[YASG] ERROR: no products found in any collection")
		button_unlock.text = "Unlock Custom Snake"
		button_unlock.disabled = false
		return

	# Step 5: Pick random untaken combination_index
	const MAX_COMBOS := 13500
	var available: Array[int] = []
	var check_limit: int = min(MAX_COMBOS, max(500, taken.size() * 3))
	for i in range(1, check_limit + 1):
		if not taken.has(i):
			available.append(i)

	print("[YASG] Taken: ", taken.size(), " combos, Available: ", available.size(), " combos (checked up to ", check_limit, ")")
	if available.size() == 0:
		print("[YASG] ERROR: all ", MAX_COMBOS, " combinations taken!")
		button_unlock.text = "Unlock Custom Snake"
		button_unlock.disabled = false
		return

	var combo: int = available[randi() % available.size()]
	print("[YASG] Picked combination #", combo)

	# Step 6: Generate stats and airdrop
	var stats: Dictionary = {
		"combination_index": combo,
		"collect_amount": "%.1f" % randf_range(0.5, 1.0),
		"collision_drain": "%.1f" % randf_range(0.5, 1.0),
		"dry_resistance": "%.1f" % randf_range(0.5, 1.0),
		"fill_amount": "%.1f" % randf_range(0.5, 1.0),
		"food_growth": "%.1f" % randf_range(0.5, 1.0),
		"food_health": "%.1f" % randf_range(0.5, 1.0),
		"steering_angle": "%.1f" % randf_range(0.5, 1.0),
		"wander_drain": "%.1f" % randf_range(0.5, 1.0),
		"wander_power": "%.1f" % randf_range(0.5, 1.0),
	}

	button_unlock.text = "Unlocking..."
	print("[YASG] Calling airdrop(product=", first_product_id, ", combo=", combo, ")")
	var result = await indienexus.airdrop(first_product_id, api_key, "", "", stats)
	if result == null:
		print("[YASG] ERROR: airdrop returned null")
		button_unlock.text = "Unlock Custom Snake"
		button_unlock.disabled = false
		return
	if result is Dictionary and result.has("error"):
		print("[YASG] ERROR: airdrop error: ", result.error)
		button_unlock.text = "Unlock Custom Snake"
		button_unlock.disabled = false
		return
	print("[YASG] Airdrop result: ", result)

	# Step 6: Refresh asset list — the new snake appears instantly
	await _refresh_asset_list()
	button_unlock.text = "Unlock Custom Snake"
	button_unlock.disabled = false


func _get_json(path: String) -> Variant:
	var api_key := _get_api_key()
	var url := indienexus.base_url + path
	var headers := _dict_to_packed({"X-API-Key": api_key})
	var http := HTTPRequest.new()
	add_child(http)
	http.request(url, headers, HTTPClient.METHOD_GET, "")
	var result: Array = await http.request_completed
	http.queue_free()

	var response_code := result[1] as int
	var body: PackedByteArray = result[3]
	if response_code != 200 or body.size() == 0:
		return null

	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		return null
	return json.get_data()


# ── Settings ──────────────────────────────────────────────────────────────────

func _on_button_settings_pressed() -> void:
	panel_settings.visible = true


func _on_button_close_settings_pressed() -> void:
	ConfigfileHandler.set_value("audio", "volume_master", _volume_master)
	ConfigfileHandler.set_value("audio", "volume_bgm", _volume_bgm)
	ConfigfileHandler.set_value("audio", "volume_sfx", _volume_sfx)
	panel_settings.visible = false


func _on_h_slider_master_value_changed(value: float) -> void:
	AudioManager.bus_volume("Master", value)
	_volume_master = value


func _on_h_slider_music_value_changed(value: float) -> void:
	AudioManager.bus_volume("BGM", value)
	_volume_bgm = value


func _on_h_slider_effects_value_changed(value: float) -> void:
	AudioManager.bus_volume("SFX", value)
	_volume_sfx = value


func _on_check_button_full_screen_toggled(toggled_on: bool) -> void:
	if toggled_on:
		if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


# ── Quit ──────────────────────────────────────────────────────────────────────

func _on_button_quit_pressed() -> void:
	var result: bool = await confirm()
	if result:
		AudioManager.audio("bgm_menu").stop()
		color_rect.visible = true
		var tween := get_tree().create_tween()
		tween.set_ease(Tween.EASE_IN)
		tween.tween_property(color_rect, "color", Color.BLACK, 1.0)
		tween.finished.connect(func(): get_tree().quit())


# ── Confirm Buttons ───────────────────────────────────────────────────────────

func _on_button_yes_pressed() -> void:
	confirmed.emit(true)


func _on_button_no_pressed() -> void:
	confirmed.emit(false)


# ── Config Helpers ────────────────────────────────────────────────────────────

func _get_project_id() -> String:
	return ProjectSettings.get_setting("indienexus/config/global/project_id", "")


func _get_api_key() -> String:
	return ProjectSettings.get_setting("indienexus/config/global/api_key", "")


# ── Utilities ─────────────────────────────────────────────────────────────────

func _animate(sprite: Sprite2D, time: float) -> void:
	var tween := get_tree().create_tween()
	tween.set_ease(Tween.EASE_OUT_IN)
	tween.tween_property(sprite, "frame", sprite.hframes - 1, time)
	await get_tree().create_timer(time + time / sprite.hframes).timeout
	sprite.frame = 0


func _dict_to_packed(d: Dictionary) -> PackedStringArray:
	var arr: PackedStringArray = []
	for key in d:
		arr.append(str(key) + ": " + str(d[key]))
	return arr


func _on_button_settings_mouse_entered() -> void:
	button_settings.grab_focus()


func _on_button_quit_mouse_entered() -> void:
	button_quit.grab_focus()


func _on_button_yes_mouse_entered() -> void:
	$PanelConfirm/VBoxContainer/HBoxContainer/ButtonYes.grab_focus()


func _on_button_no_mouse_entered() -> void:
	$PanelConfirm/VBoxContainer/HBoxContainer/ButtonNo.grab_focus()


func _on_button_close_settings_mouse_entered() -> void:
	$PanelSettings/VBoxContainer/ButtonCloseSettings.grab_focus()


func _on_button_unlock_mouse_entered() -> void:
	button_unlock.grab_focus()
