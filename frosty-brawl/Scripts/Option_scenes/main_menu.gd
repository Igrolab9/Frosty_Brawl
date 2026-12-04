extends CanvasLayer

@onready var _start_button: Button = $Start_game_button
@onready var _authors_button: Button = $Authors_button

const GAME_MODE_LEVEL: String = "res://Scenes/Levels/game_mode_menu.tscn"
const AUTHOR_SCENE: String = "res://Scenes/Levels/authors_scene.tscn"

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	_start_button.pressed.connect(_on_start_game_pressed)
	_authors_button.pressed.connect(_on_authors_button_pressed)


func _on_start_game_pressed() -> void:
	_change_scene(GAME_MODE_LEVEL)
	
func _on_authors_button_pressed() -> void:
	_change_scene(AUTHOR_SCENE)

func _change_scene(scene_path: String) -> void:
	# ResourceLoader.exists корректно понимает, что в экспорте .tscn превращается в .scn
	if not ResourceLoader.exists(scene_path):
		push_error("ChoosePlayer: ресурс сцены не найден — %s" % scene_path)
		return
	# Безопасная смена сцены через call_deferred
	get_tree().call_deferred("change_scene_to_file", scene_path)
