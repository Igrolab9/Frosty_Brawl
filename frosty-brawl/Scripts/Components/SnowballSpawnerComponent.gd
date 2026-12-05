class_name SnowballSpawnerComponent
extends RefCounted
## SRP: только создаёт и запускает снежок.
## Попадание/урон/звук/очистка — ответственность snow_ball.gd.
## Сеть: компонент НЕ знает про RPC (RefCounted не может иметь @rpc).
## Он сигналит дирижёру (Player), а тот рассылает spawn_remote() остальным пирам.

signal spawn_replicated(origin: Vector3, direction: Vector3)

const SNOWBALL_SCENE := preload("res://Scenes/Characters/snow_ball.tscn")

var _owner: CharacterBody3D
var _camera: Camera3D
var _throw_socket: Node3D  # ← точка в правой руке

@export var throw_force: float = 50.0
@export var hand_forward_offset: float = 0.25  # вынос вперёд от руки

# --- Кулдаун и замах ---
@export var cooldown_seconds: float = 1.3
var windup_seconds: float = 0.6                # 🆕 было зашито в create_timer(0.6)
var up_bias: float = 0.5                       # 🆕 подъём броска ИГРОКА (как было)
var _last_spawn_time: float = 0.0

func _init(owner: CharacterBody3D, camera: Camera3D, throw_socket: Node3D) -> void:
	_owner = owner
	_camera = camera
	_throw_socket = throw_socket

	assert(_throw_socket != null, "SnowballSpawnerComponent: throw_socket равен null! Проверь путь в Player.gd")

## 🆕 Готов ли бросок. Дирижёр бота спрашивает это ПЕРЕД анимацией замаха,
## чтобы не махать рукой впустую.
func is_ready() -> bool:
	return Time.get_ticks_msec() / 1000.0 - _last_spawn_time >= cooldown_seconds

## Бросок ИГРОКА: направление берём из камеры.
func spawn() -> void:
	if _camera == null:
		push_warning("SnowballSpawnerComponent: камеры нет — используй spawn_directed().")
		return
	if not _begin_throw():
		return

	await _owner.get_tree().create_timer(windup_seconds).timeout
	if not _still_valid():
		return

	# Направление считаем у бросившего: на чужих машинах камера неактивна.
	var direction := -_camera.global_basis.z
	_release((direction + Vector3.UP * up_bias).normalized())

## 🆕 Бросок БОТА: направление уже финальное.
## Упреждение, компенсацию гравитации и разброс считает BotCombatComponent,
## поэтому здесь ничего не домешиваем.
func spawn_directed(final_direction: Vector3) -> void:
	if not _begin_throw():
		return

	await _owner.get_tree().create_timer(windup_seconds).timeout
	if not _still_valid():
		return

	_release(final_direction.normalized())

## 🆕 Общий вход: authority + кулдаун. Ставит метку времени ДО замаха (как было).
func _begin_throw() -> bool:
	if not _owner.is_multiplayer_authority():
		return false
	if not is_ready():
		return false
	_last_spawn_time = Time.get_ticks_msec() / 1000.0
	return true

func _still_valid() -> bool:
	return is_instance_valid(_owner) and is_instance_valid(_throw_socket)

## 🆕 Общий выход: создание + статистика + сигнал дирижёру для RPC.
func _release(throw_direction: Vector3) -> void:
	var origin := _throw_socket.global_position + throw_direction * hand_forward_offset
	_create_snowball(origin, throw_direction)
	BattleStats.report_throw(_owner.name)
	spawn_replicated.emit(origin, throw_direction)

## Вызывается на ОСТАЛЬНЫХ пирах по RPC от Player.
## Визуальная копия: без кулдауна, без статистики, урон не нанесёт.
func spawn_remote(origin: Vector3, direction: Vector3) -> void:
	_create_snowball(origin, direction)

## Общая фабрика: одинаковый снежок на всех пирах.
func _create_snowball(origin: Vector3, direction: Vector3) -> void:
	var snowball: RigidBody3D = SNOWBALL_SCENE.instantiate()

	# Снежки живут на отдельном слое «снаряды» (слой 4).
	snowball.collision_layer = 1 << 3        # только слой 4
	snowball.collision_mask = 1              # видим мир и игроков (слой 1)

	# Кто бросил (для статистики и homing).
	snowball.set(&"thrower_key", _owner.name)

	# Владелец снежка = бросивший пир НА ВСЕХ машинах.
	snowball.set_multiplayer_authority(_owner.get_multiplayer_authority())

	# Чтобы снежки не сбивали друг друга (проверка группы есть в snow_ball.gd).
	snowball.add_to_group(&"snowball")

	snowball.scale = Vector3(0.25, 0.25, 0.25)
	snowball.contact_monitor = true
	snowball.max_contacts_reported = 4
	snowball.gravity_scale = 1.0
	snowball.linear_damp = 0.4

	_owner.get_tree().root.add_child(snowball)

	snowball.global_position = origin
	snowball.add_collision_exception_with(_owner)
	snowball.apply_central_impulse(direction * throw_force)
