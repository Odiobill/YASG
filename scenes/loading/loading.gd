extends Control

## Loading screen for YASG — the game's entry point.
##
## Acts as a UX gate: lets the browser/OS know the user interacted with the page
## (unlocking audio and fullscreen), then transitions to the main menu.
## No authentication, no API calls. Just a button press.

@export var next_scene: PackedScene

var _tween_panel: Tween
var _style_panel: StyleBoxFlat

@onready var button_game: Button = $VBoxContainer/ButtonGame
@onready var panel: Panel = $Panel
@onready var panel_message: Panel = $PanelMessage
@onready var panel_message_label: Label = $PanelMessage/Label
@onready var panel_message_button: Button = $PanelMessage/Button


func _ready() -> void:
	panel_message.visible = false
	button_game.grab_focus()
	_style_panel = panel.get_theme_stylebox("panel") as StyleBoxFlat
	await get_tree().create_timer(1.0).timeout

	if _style_panel.bg_color != Color.TRANSPARENT:
		_tween_panel = get_tree().create_tween()
		_tween_panel.set_ease(Tween.EASE_OUT_IN)
		_tween_panel.tween_property(_style_panel, "bg_color", Color.TRANSPARENT, 1.0)
		_tween_panel.finished.connect(func(): panel.visible = false)


func _message(text := "") -> void:
	if text.length() > 0:
		panel_message.visible = true
		panel_message_button.grab_focus()
		panel_message_label.text = text
	else:
		panel_message_label.text = ""
		panel_message.visible = false
		button_game.grab_focus()


func _on_button_game_pressed() -> void:
	# Store default Snek asset so game_controller knows which snake to use
	var default_asset := {
		"snake": {
			"skin": 0,           # Snek skin index
			"is_custom": false,  # Free character
		}
	}
	ConfigfileHandler.set_value("wallet", "asset", default_asset)

	if _tween_panel != null:
		_tween_panel.stop()

	panel.visible = true
	_style_panel.bg_color = Color.TRANSPARENT
	_tween_panel = get_tree().create_tween()
	_tween_panel.set_ease(Tween.EASE_OUT_IN)
	_tween_panel.tween_property(_style_panel, "bg_color", Color.BLACK, 1.0)
	_tween_panel.finished.connect(func(): get_tree().change_scene_to_packed(next_scene))


func _on_panel_message_button_pressed() -> void:
	_message()
