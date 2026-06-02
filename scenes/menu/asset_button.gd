class_name AssetButton
extends Button

## A selectable snake in the main menu asset list. Displays the snake's icon,
## name, and emits [signal asset_selected] on focus.
##
## Supports three types:
## - Snek (product_id = "snek"): free, skin 0
## - Viper (product_id = "viper"): free, skin 1
## - Custom snake (real product ID): generated from layer images

signal asset_selected(asset: Dictionary)

const SNEK_FONT := preload("res://scenes/menu/fonts/TitanOne-Regular.ttf")
const SNEK_ICON := preload("res://scenes/menu/images/snek.png")
const VIPER_ICON := preload("res://scenes/menu/images/viper.png")

@export var layer_0: Array[Texture2D]
@export var layer_1: Array[Texture2D]
@export var layer_2: Array[Texture2D]
@export var layer_3: Array[Texture2D]
@export var layer_4: Array[Texture2D]
@export var layer_5: Array[Texture2D]
@export var game_scene: PackedScene

var asset: Dictionary = {}

@onready var texture_rect: TextureRect = $TextureRect


func _ready() -> void:
	if asset.size() == 0:
		return

	var product_id: String = asset.get("product_id", "")
	var snake: Dictionary = asset.get("snake", {})

	if product_id == "snek":
		texture_rect.texture = SNEK_ICON
		add_theme_font_override("font", SNEK_FONT)
		add_theme_font_size_override("font_size", 32)
		text = "SNEK"

	elif product_id == "viper":
		texture_rect.texture = VIPER_ICON
		add_theme_font_override("font", SNEK_FONT)
		add_theme_font_size_override("font_size", 32)
		text = "VIPER"

	else:
		# Custom snake — generate image from layer combination
		var serial: int = snake.get("serial", 1)
		var layers := [layer_0, layer_1, layer_2, layer_3, layer_4, layer_5]
		var indices := _get_image_layers(serial)
		var textures: Array[Texture2D] = []
		for i in range(1, layers.size()):
			textures.append(layers[i][indices[i]])
		var image := ImageTexture.create_from_image(combine_textures(textures))
		texture_rect.texture = image
		asset["image"] = image
		text = "YASG " + str(serial)


func combine_textures(textures: Array[Texture2D]) -> Image:
	if textures.is_empty():
		return null
	var image_size := textures[0].get_size()
	var combined := Image.create(int(image_size.x), int(image_size.y), false, Image.FORMAT_RGBA8)
	combined.fill(Color.TRANSPARENT)
	for tex in textures:
		combined.blend_rect(tex.get_image(), Rect2(Vector2.ZERO, image_size), Vector2.ZERO)
	return combined


func _get_image_layers(image_number: int) -> Array[int]:
	var index := image_number - 1
	var layer_counts := [layer_0.size(), layer_1.size(), layer_2.size(), layer_3.size(), layer_4.size(), layer_5.size()]
	var result: Array[int] = []
	for i in range(layer_counts.size()):
		var multiplier: int = 1
		for j in range(i + 1, layer_counts.size()):
			multiplier *= layer_counts[j]
		result.append((index / multiplier) % layer_counts[i])
	return result


func _on_pressed() -> void:
	ConfigfileHandler.set_value("wallet", "asset", asset, false)
	AudioManager.audio("bgm_menu").stop()
	get_tree().change_scene_to_packed(game_scene)


func _on_mouse_entered() -> void:
	grab_focus()


func _on_focus_entered() -> void:
	AudioManager.audio("sfx_asset_selected").play()
	asset_selected.emit(asset)
