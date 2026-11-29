extends StaticBody3D
class_name Chest

var _health: HealthComponent
var _is_destroyed: bool = false

@export var chest_health: float = 1.0
@export var firstaid_kit_scene: PackedScene
@export var despawn_delay: float = 2.0

func _ready() -> void:
	_health = HealthComponent.new(self, chest_health)
	_health.health_changed.connect(_on_health_changed)
	_health.died.connect(_on_died)

@rpc("any_peer", "call_local", "reliable")
func take_damage(amount: float) -> void:
	if not is_multiplayer_authority():
		return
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
	# Единственная точка, где «сломан» превращается в событие для всех
	_rpc_destroyed.rpc()

# Выполняется на КАЖДОМ пиру: и на сервере (call_local), и на клиентах
@rpc("authority", "call_local", "reliable")
func _rpc_destroyed() -> void:
	# 1. Убираем коллизию, чтобы снежки не тыкали в «призрак»
	$CollisionShape3D.set_deferred("disabled", true)

	# 2. Прячем модель сразу (иначе 2 сек висит целым сундуком)
	var visual := get_node_or_null("Sketchfab_Scene")
	if visual:
		visual.visible = false

	# 3. Спавним аптечку локально на каждом пиру
	if firstaid_kit_scene:
		var kit := firstaid_kit_scene.instantiate()
		get_parent().add_child(kit)
		kit.global_position = global_position + Vector3.UP 

	# 4. Удаляем СВОЮ копию сундука — теперь на всех пирах
	get_tree().create_timer(despawn_delay).timeout.connect(queue_free)
