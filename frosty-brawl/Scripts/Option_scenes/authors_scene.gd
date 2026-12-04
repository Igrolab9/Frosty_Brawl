extends CanvasLayer

@onready var _back_button: Button = $Back_button

const MAIN_MENU_LEVEL: String = "res://Scenes/Levels/main_menu.tscn"

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	_back_button.pressed.connect(_on_back_pressed)

func _on_back_pressed() -> void:
	_change_scene(MAIN_MENU_LEVEL)

func _change_scene(scene_path: String) -> void:
	# ResourceLoader.exists корректно понимает, что в экспорте .tscn превращается в .scn
	if not ResourceLoader.exists(scene_path):
		push_error("ChoosePlayer: ресурс сцены не найден — %s" % scene_path)
		return
	# Безопасная смена сцены через call_deferred
	get_tree().call_deferred("change_scene_to_file", scene_path)
