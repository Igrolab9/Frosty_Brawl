class_name SnowballSpawnerComponent
extends RefCounted
## SRP: только создаёт и запускает снежок.
## Попадание/урон/звук/очистка — ответственность snow_ball.gd.
## 🆕 Сеть: компонент НЕ знает про RPC (RefCounted не может иметь @rpc).
## Он сигналит дирижёру (Player), а тот рассылает spawn_remote() остальным пирам.

signal spawn_replicated(origin: Vector3, direction: Vector3)

const SNOWBALL_SCENE := preload("res://Scenes/Characters/snow_ball.tscn")

var _owner: CharacterBody3D
var _camera: Camera3D
var _throw_socket: Node3D  # ← точка в правой руке

@export var throw_force: float = 50.0
@export var hand_forward_offset: float = 0.25  # вынос вперёд от руки, чтобы не задевать её

# --- Настройка кулдауна ---
@export var cooldown_seconds: float = 1.3
var _last_spawn_time: float = 0.0

func _init(owner: CharacterBody3D, camera: Camera3D, throw_socket: Node3D) -> void:
	_owner = owner
	_camera = camera
	_throw_socket = throw_socket

	assert(_throw_socket != null, "SnowballSpawnerComponent: throw_socket равен null! Проверь путь в Player.gd")

## Вызывается ТОЛЬКО у владельца (бросившего): кулдаун, замах, создание, статистика, рассылка.
func spawn() -> void:
	if not _owner.is_multiplayer_authority():
		return

	var current_time: float = Time.get_ticks_msec() / 1000.0
	if current_time - _last_spawn_time < cooldown_seconds:
		return

	_last_spawn_time = current_time

	await _owner.get_tree().create_timer(0.6).timeout

	if not is_instance_valid(_owner) or not is_instance_valid(_throw_socket):
		return

	# 🆕 Направление и точку считаем ЗДЕСЬ, у бросившего:
	# на чужих машинах камера неактивна и её basis устаревший.
	var direction := -_camera.global_basis.z
	var throw_direction := (direction + Vector3.UP * 0.5).normalized()
	var origin := _throw_socket.global_position + throw_direction * hand_forward_offset

	_create_snowball(origin, throw_direction)
	BattleStats.report_throw(_owner.name)  # +1 бросок — только у бросившего, без задвоения

	# 🆕 Дирижёр (Player) поймает сигнал и разошлёт RPC остальным пирам.
	spawn_replicated.emit(origin, throw_direction)

## 🆕 Вызывается на ОСТАЛЬНЫХ пирах по RPC от Player.
## Создаёт визуальную копию: без кулдауна, без статистики.
## Урон она не нанесёт — в snow_ball.gd стоит гейт is_multiplayer_authority().
func spawn_remote(origin: Vector3, direction: Vector3) -> void:
	_create_snowball(origin, direction)

## 🆕 Общая фабрика: одинаковый снежок на всех пирах.
func _create_snowball(origin: Vector3, direction: Vector3) -> void:
	var snowball: RigidBody3D = SNOWBALL_SCENE.instantiate()
	
	# 🆕 Снежки живут на отдельном слое «снаряды» (слой 4).
# Игроки видят его для регистрации попаданий, но НЕ считают платформой.
	snowball.collision_layer = 1 << 3        # только слой 4
	snowball.collision_mask = 1              # видим мир и игроков (слой 1)
	# Кто бросил (для статистики и homing). Через set(), т.к. переменная объявлена
	# в скрипте снежка, а тип тут RigidBody3D.
	snowball.set(&"thrower_key", _owner.name)

	# Владелец снежка = бросивший пир НА ВСЕХ машинах.
	# ВНИМАНИЕ: это НЕ создаёт узел на других пирах — только помечает хозяина.
	# Создание на чужих машинах обеспечивает spawn_remote() по RPC.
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
