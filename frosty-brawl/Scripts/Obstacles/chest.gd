extends StaticBody3D
class_name Chest

var _health: HealthComponent
var _is_destroyed: bool = false

@export var chest_health: float = 1.0  # Сундук выдержит 5 ударов
@export var firstaid_kit_scene: PackedScene

func _ready() -> void:
	# Создаем компонент здоровья
	_health = HealthComponent.new(self, chest_health)
	
	# Подключаем сигналы
	_health.health_changed.connect(_on_health_changed)
	_health.died.connect(_on_died)

# Этот метод будет вызывать снежок при попадании
func take_damage(amount: float) -> void:
	if _is_destroyed:
		return
	
	print("[CHEST] Получен урон: ", amount)
	_health.take_damage(amount)

func _on_health_changed(current: float, max: float) -> void:
	print("[CHEST] Здоровье: ", current, " / ", max)

func _on_died() -> void:
	if _is_destroyed:
		return
	_is_destroyed = true
	print("[CHEST] Сундук разрушен!")
	
	$CollisionShape3D.set_deferred("disabled", true)
	_rpc_spawn_kit.rpc()
	
	get_tree().create_timer(1.0).timeout.connect(queue_free)

# Вызывается на authority-пире сундука → аптечка появляется на ВСЕХ пирах
@rpc("authority", "call_local", "reliable")
func _rpc_spawn_kit() -> void:
	if firstaid_kit_scene == null:
		push_warning("[CHEST] firstaid_kit_scene не назначен!")
		return
	
	var kit := firstaid_kit_scene.instantiate()
	get_parent().add_child(kit)
	kit.global_position = global_position + Vector3.UP 
