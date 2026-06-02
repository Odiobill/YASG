@tool
extends EditorPlugin

## IndieNexus editor plugin for Godot 4.x.
##
## Registers project settings for the IndieNexus REST API (base URL, debug toggle)
## and adds the [IndieNexusClient] custom node type to the editor.

const KEEP_SETTINGS := false

const SETTINGS := [
	{
		"name": "indienexus/config/global/base_url",
		"type": TYPE_STRING,
		"value": "http://localhost:3002",
		"hint_string": "Base URL for IndieNexus API calls (e.g. http://localhost:3002)",
	},
	{
		"name": "indienexus/config/global/debug",
		"type": TYPE_BOOL,
		"value": false,
		"hint_string": "If true, logs all HTTP requests and responses to the Godot console",
	},
	{
		"name": "indienexus/config/global/api_key",
		"type": TYPE_STRING,
		"value": "",
		"hint_string": "Project API key from the IndieNexus Dashboard (sk_live_...)",
	},
	{
		"name": "indienexus/config/global/collection_id",
		"type": TYPE_STRING,
		"value": "",
		"hint_string": "UUID of the collection containing custom snake products",
	},
]


func _enter_tree() -> void:
	add_custom_type("IndieNexusClient", "Node", preload("indienexus.gd"), preload("icon.svg"))


func _exit_tree() -> void:
	remove_custom_type("IndieNexusClient")


func _enable_plugin() -> void:
	if not _has_settings():
		_add_settings()
	print_rich("[color=#6366f1][b]IndieNexus[/b][/color]: Plugin initialized")


func _disable_plugin() -> void:
	if not KEEP_SETTINGS:
		_remove_settings()
	print_rich("[color=#6366f1][b]IndieNexus[/b][/color]: Plugin cleaned up")


func _has_settings() -> bool:
	for setting in SETTINGS:
		if not ProjectSettings.has_setting(setting["name"]):
			return false
	return true


func _add_settings() -> void:
	for _setting in SETTINGS:
		var setting: Dictionary = _setting
		var property_info := {
			"name": setting["name"],
			"type": setting["type"],
		}
		if setting.has("hint_string"):
			property_info["hint_string"] = setting["hint_string"]
		ProjectSettings.set(setting["name"], setting["value"])
		ProjectSettings.add_property_info(property_info)


func _remove_settings() -> void:
	for _setting in SETTINGS:
		var setting: Dictionary = _setting
		if ProjectSettings.has_setting(setting["name"]):
			ProjectSettings.clear(setting["name"])
