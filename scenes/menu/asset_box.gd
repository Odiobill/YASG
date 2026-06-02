class_name AssetBox
extends VBoxContainer

## Displays the currently selected snake's icon, name, and stats (agility,
## efficiency, resistance) as star ratings.
##
## [b]Snek/Viper:[/b] always base stats (no stars filled for skill bonuses).
## [b]Custom snakes:[/b] stats derived from product metadata.

const SNEK_FONT := preload("res://scenes/menu/fonts/TitanOne-Regular.ttf")
const SNEK_ICON := preload("res://scenes/menu/images/snek.png")
const VIPER_ICON := preload("res://scenes/menu/images/viper.png")
const STAR_FULL := preload("res://scenes/menu/images/ui_star_full.png")
const STAR_EMPTY := preload("res://scenes/menu/images/ui_star_empty.png")

@export_range(1, 7) var skill_max_stars: int = 5
@export var game_scene: PackedScene
@export var hide_distance: float

var _show_position: Vector2

@onready var texture_rect: TextureRect = $TextureRect
@onready var label_name: Label = $TextureRect/LabelName
@onready var efficiency: HBoxContainer = $Efficiency
@onready var agility: HBoxContainer = $Agility
@onready var resistance: HBoxContainer = $Resistance


var asset: Dictionary:
	get:
		return asset
	set(value):
		if value.size() == 0 or not value.has("snake"):
			texture_rect.texture = null
			label_name.text = ""
			efficiency.visible = false
			agility.visible = false
			resistance.visible = false
		else:
			position = Vector2(_show_position.x, _show_position.y - hide_distance)
			var product_id: String = value.get("product_id", "")
			var snake: Dictionary = value["snake"]

			if product_id == "snek":
				texture_rect.texture = SNEK_ICON
				label_name.add_theme_font_override("font", SNEK_FONT)
				label_name.add_theme_font_size_override("font_size", 32)
				label_name.text = "SNEK"
			elif product_id == "viper":
				texture_rect.texture = VIPER_ICON
				label_name.add_theme_font_override("font", SNEK_FONT)
				label_name.add_theme_font_size_override("font_size", 32)
				label_name.text = "VIPER"
			else:
				# Custom snake — use generated image or default
				if value.has("image") and value["image"] != null:
					texture_rect.texture = value["image"]
				label_name.remove_theme_font_override("font")
				label_name.remove_theme_font_size_override("font_size")
				var serial: int = int(snake.get("serial", 0))
				label_name.text = "YASG " + str(serial) if serial > 0 else value.get("name", "Custom Snake")

			efficiency.visible = true
			agility.visible = true
			resistance.visible = true
			texture_stars(agility, calculate_agility(snake))
			texture_stars(efficiency, calculate_efficacy(snake))
			texture_stars(resistance, calculate_resistance(snake))

			var tween := get_tree().create_tween()
			tween.set_ease(Tween.EASE_OUT)
			tween.tween_property(self, "position", _show_position, 0.3)

		asset = value


func _ready() -> void:
	_show_position = position
	asset = {}


func calculate_agility(skills: Dictionary) -> float:
	var value: float = 0.0
	if skills.has("collect_amount"):
		value += float(skills["collect_amount"])
	if skills.has("steering_angle"):
		value += float(skills["steering_angle"])
	if skills.has("wander_power"):
		value += float(skills["wander_power"])
	return value / 3


func calculate_efficacy(skills: Dictionary) -> float:
	var value: float = 0.0
	if skills.has("fill_amount"):
		value += float(skills["fill_amount"])
	if skills.has("food_growth"):
		value += float(skills["food_growth"])
	if skills.has("food_health"):
		value += float(skills["food_health"])
	return value / 3


func calculate_resistance(skills: Dictionary) -> float:
	var value: float = 0.0
	if skills.has("wander_drain"):
		value += float(skills["wander_drain"])
	if skills.has("dry_resistance"):
		value += float(skills["dry_resistance"])
	if skills.has("collision_drain"):
		value += float(skills["collision_drain"])
	return value / 3


func texture_stars(container: HBoxContainer, value: float, max_value: float = 1.0) -> void:
	value = clamp(value, 0, max_value)
	var textures: Array[TextureRect] = []
	for child in container.get_children():
		if child is TextureRect:
			textures.append(child)
	var full_stars := int(round(value / max_value * textures.size()))
	for i in textures.size():
		textures[i].texture = STAR_FULL if i < full_stars else STAR_EMPTY


func range_to_stars(value: float, max_stars: int, max_value: float = 1.0, full_star := "★", empty_star := "☆") -> String:
	var stars: String = ""
	value = clamp(value, 0, max_value)
	var full_stars := int(round(value / max_value * max_stars))
	full_stars = clamp(full_stars, 0, max_stars)
	for i in range(full_stars):
		stars += " " + full_star
	for i in range(max_stars - full_stars):
		stars += " " + empty_star
	return stars.strip_edges()
