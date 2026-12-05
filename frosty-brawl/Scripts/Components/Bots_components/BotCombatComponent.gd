class_name BotCombatComponent
extends RefCounted
## SRP: выбор цели + решение «когда и куда бросить».
## Снежок НЕ создаёт — сигналит дирижёру (как SnowballSpawnerComponent.spawn_replicated).
## Врагов ищем утиной типизацией, а не через `is Player` — нет циклической
## зависимости скриптов и нет привязки к конкретному классу персонажа.

signal throw_requested(direction: Vector3)

var attack_range: float = 18.0
var target_keep_time: float = 2.0        # гистерезис: не перескакиваем между целями
var throw_interval: Vector2 = Vector2(1.4, 2.2)
var reaction_time: Vector2 = Vector2(0.25, 0.6)
var aim_error_deg: float = 8.0           # разброс, «бот не читер»
var aim_height: float = 1.0              # целимся в грудь
var ball_speed: float = 45.0             # подбери под throw_force / mass снежка
var windup_time: float = 0.6             # = задержка замаха в спавнере
var lead_factor: float = 0.85            # 0 = без упреждения, 1 = полное
var gravity_compensation: float = 1.0
var random_target_chance: float = 0.25   # иногда берём не ближайшего → боты бьются между собой
var require_los: bool = true
var los_mask: int = 1

var _body: CharacterBody3D
var _can_throw: Callable
var _target: Node3D = null
var _target_timer: float = 0.0
var _reaction: float = 0.0
var _cooldown: float = 0.0
var _face_dir: Vector3 = Vector3.ZERO

func _init(body: CharacterBody3D, can_throw: Callable) -> void:
	_body = body
	_can_throw = can_throw

func update(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	_target_timer = maxf(0.0, _target_timer - delta)

	if not _target_valid() or _target_timer <= 0.0:
		_acquire_target()

	if _target == null:
		_face_dir = Vector3.ZERO
		return

	var flat := _target.global_position - _body.global_position
	flat.y = 0.0
	_face_dir = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.ZERO

	if _reaction > 0.0:
		_reaction -= delta
		return

	if _cooldown > 0.0:
		return
	if _can_throw.is_valid() and not _can_throw.call():
		return
	if require_los and not _has_los(_target):
		return

	_cooldown = randf_range(throw_interval.x, throw_interval.y)
	throw_requested.emit(_throw_direction())

func has_target() -> bool:
	return _target != null

func get_face_direction() -> Vector3:
	return _face_dir

func get_target_name() -> String:
	return _target.name if _target != null else "-"

# ─── ЦЕЛЬ ───

func _is_fighter(node: Node) -> bool:
	var body := node as CharacterBody3D
	return body != null and body != _body \
		and body.has_method(&"take_damage") and body.has_method(&"is_dead")

func _target_valid() -> bool:
	if not is_instance_valid(_target):
		return false
	if _target.is_dead():
		return false
	return _body.global_position.distance_to(_target.global_position) <= attack_range * 1.15

func _acquire_target() -> void:
	_target = null
	_face_dir = Vector3.ZERO
	var tree := _body.get_tree()
	if tree == null:
		return

	var me := _body.global_position
	var candidates: Array[Node3D] = []
	for node in tree.get_nodes_in_group(&"damageable"):
		if not _is_fighter(node):
			continue
		var body := node as CharacterBody3D
		if body.is_dead():
			continue
		if me.distance_to(body.global_position) > attack_range:
			continue
		if require_los and not _has_los(body):
			continue
		candidates.append(body)

	if candidates.is_empty():
		_target_timer = 0.3   # никого нет — перепроверим скоро
		return

	candidates.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return me.distance_squared_to(a.global_position) < me.distance_squared_to(b.global_position))

	if candidates.size() > 1 and randf() < random_target_chance:
		_target = candidates[randi() % candidates.size()]
	else:
		_target = candidates[0]

	_target_timer = target_keep_time
	_reaction = randf_range(reaction_time.x, reaction_time.y)

func _has_los(other: Node3D) -> bool:
	var world := _body.get_world_3d()
	if world == null:
		return false
	var from := _body.global_position + Vector3.UP * aim_height
	var to := other.global_position + Vector3.UP * aim_height
	var query := PhysicsRayQueryParameters3D.create(from, to, los_mask, [_body.get_rid()])
	var hit := world.direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.collider == other

# ─── ПРИЦЕЛ ───

func _throw_direction() -> Vector3:
	var origin := _body.global_position + Vector3.UP * aim_height
	var aim_point := _target.global_position + Vector3.UP * aim_height
	var flight := origin.distance_to(aim_point) / maxf(ball_speed, 1.0)

	# Упреждение: цель сместится за замах + полёт
	var mover := _target as CharacterBody3D
	if mover != null:
		var v := mover.velocity
		aim_point += Vector3(v.x, 0.0, v.z) * (windup_time + flight) * lead_factor

	# Компенсация падения снежка: 0.5 * g * t²
	aim_point.y += 0.5 * 9.8 * flight * flight * gravity_compensation

	var dir := aim_point - origin
	if dir.length_squared() < 0.000001:
		return Vector3.FORWARD
	dir = dir.normalized()

	if aim_error_deg > 0.0:
		dir = dir.rotated(Vector3.UP, deg_to_rad(randf_range(-aim_error_deg, aim_error_deg)))
	return dir
