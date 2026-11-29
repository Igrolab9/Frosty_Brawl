class_name FirstAidKit
extends Area3D
## Пикап-аптечка: восстанавливает здоровье тому, кто её коснулся.
## Сетевая модель — как у snow_ball.gd:
##  - лечение применяет ТОЛЬКО пир-владелец игрока (is_multiplayer_authority);
##  - исчезновение рассылается всем пирам одним RPC.

@export var heal_amount: float = 3.0        # "или до максимума" считает HealthComponent
@export var rotate_speed_deg: float = 40.0  # вращение, чтобы аптечку было видно
@export var despawn_delay: float = 0.3      # время на анимацию подхвата
@export var pickup_sfx: StringName = &"pickup"

var _is_collected: bool = false
var _is_despawned: bool = false

@onready var _visual: Node3D = get_node_or_null("Sketchfab_Scene")

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	input_ray_pickable = false

func _process(delta: float) -> void:
	if _is_collected or _visual == null:
		return
	_visual.rotate_y(deg_to_rad(rotate_speed_deg) * delta)

func _on_body_entered(body: Node3D) -> void:
	if _is_collected:
		return
	# Лечим только тех, кто умеет лечиться (Player/боты), без проверки групп
	if not body.has_method(&"heal"):
		return
	# Как и урон от снежка: решение принимает только владелец игрока
	if not body.is_multiplayer_authority():
		return

	_is_collected = true
	body.heal(heal_amount)   # мы на authority-пире — применяем локально
	_rpc_collected.rpc()     # всем пирам: аптечка собрана

@rpc("any_peer", "call_local", "reliable")
func _rpc_collected() -> void:
	if _is_despawned:
		return
	_is_despawned = true

	$CollisionShape3D.set_deferred("disabled", true)
	_play_pickup_effect()

	get_tree().create_timer(despawn_delay).timeout.connect(queue_free)

func _play_pickup_effect() -> void:
	# Звук — у каждого локально, как контакт снежка
	if pickup_sfx != &"":
		Sfx.play(pickup_sfx, global_position)
	# Анимация "втягивания"
	if _visual:
		var tween := create_tween()
		tween.tween_property(_visual, "scale", Vector3.ZERO, despawn_delay)
