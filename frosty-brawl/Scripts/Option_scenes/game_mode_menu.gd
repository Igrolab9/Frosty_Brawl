extends CanvasLayer # если корень сцены у тебя Node — поставь extends Node
## Дирижёр: клик → режим в GameState → следующая сцена.

@export_file("*.tscn") var choose_player_path: String = "res://Scenes/Levels/choose_player_scene.tscn"
@export_file("*.tscn") var multiplayer_menu_path: String = "res://Scenes/Levels/multiplayer_menu.tscn"

@onready var _bots_button: BaseButton = $Against_bots_mode_button
@onready var _multiplayer_button: BaseButton = $Multiplayer_mode_button

func _ready() -> void:
	_bots_button.pressed.connect(_on_bots_pressed)
	_multiplayer_button.pressed.connect(_on_multiplayer_pressed)

func _on_bots_pressed() -> void:
	GameState.mode = GameState.Mode.BOTS
	_change_scene(choose_player_path)

func _on_multiplayer_pressed() -> void:
	GameState.mode = GameState.Mode.MULTIPLAYER
	_change_scene(multiplayer_menu_path)

# ─── Безопасная смена сцены (работает и в экспорте) ───
func _change_scene(scene_path: String) -> void:
	# ResourceLoader.exists корректно понимает, что в экспорте .tscn превращается в .scn
	if not ResourceLoader.exists(scene_path):
		push_error("GameModeMenu: ресурс сцены не найден — %s" % scene_path)
		return
	# Безопасная смена сцены через call_deferred
	get_tree().call_deferred("change_scene_to_file", scene_path)
