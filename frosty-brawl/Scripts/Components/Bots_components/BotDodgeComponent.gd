class_name BotDodgeComponent
extends RefCounted
## SRP: только уклонение. Сканирует летящие снежки и выдаёт боковой шаг + прыжок.
## Навигацией не управляет — отдаёт данные через BotMoveIntent.

# --- Настройки «естественности» ---
var threat_radius: float = 12.0          # дальше этого не реагируем
var threat_cone_deg: float = 55.0        # летит «примерно в меня»
var min_ball_speed: float = 4.0          # лежащий снежок не пугает
var max_time_to_impact: float = 0.5      # реагируем только на реальную угрозу
var reaction_delay: Vector2 = Vector2(0.05, 0.13)  # задержка реакции, с
var dodge_duration: float = 0.45         # сколько держим боковой шаг
var dodge_cooldown: float = 0.35         # пауза между уворотами (против дребезга)
var strafe_strength: float = 0.7         # вес подмешивания к движению
var jump_chance: float = 0.35
var jump_cooldown: float = 1.2
var scan_interval: float = 0.05          # 20 Гц, а не каждый физический тик

# --- Выход (читает дирижёр) ---
var strafe_dir: Vector3 = Vector3.ZERO
var weight: float = 0.0

var _body: CharacterBody3D
var _own_key: StringName = &""
var _scan_accum: float = 0.0
var _pending: float = -1.0               # таймер задержки реакции
var _active: float = 0.0                 # сколько ещё длится уворот
var _cool: float = 0.0
var _jump_cool: float = 0.0
var _jump_request: bool = false
var _side_sign: float = 1.0
var _threat_dir: Vector3 = Vector3.ZERO

func _init(body: CharacterBody3D) -> void:
	_body = body
	_own_key = StringName(body.name)

func update(delta: float) -> void:
	_jump_cool = maxf(0.0, _jump_cool - delta)
	_cool = maxf(0.0, _cool - delta)
	weight = 0.0
	strafe_dir = Vector3.ZERO

	# 1. Уворот уже идёт — держим выбранную сторону до конца
	if _active > 0.0:
		_active -= delta
		weight = strafe_strength
		strafe_dir = _side_vector()
		if _active <= 0.0:
			_cool = dodge_cooldown
		return

	# 2. Заметили угрозу, «осознаём» её
	if _pending >= 0.0:
		_pending -= delta
		if _pending <= 0.0:
			_pending = -1.0
			_begin_dodge()
		return

	if _cool > 0.0:
		return

	_scan_accum += delta
	if _scan_accum < scan_interval:
		return
	_scan_accum = 0.0

	var threat := _find_threat()
	if threat != Vector3.ZERO:
		_threat_dir = threat
		_pending = randf_range(reaction_delay.x, reaction_delay.y)

## Реакция на уже полученный урон (вызывает дирижёр из _on_health_changed).
func notify_hit() -> void:
	if _active > 0.0 or _cool > 0.0 or _pending >= 0.0:
		return
	if _threat_dir == Vector3.ZERO:
		_threat_dir = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
	_pending = randf_range(reaction_delay.x, reaction_delay.y)

func consume_jump() -> bool:
	var r := _jump_request
	_jump_request = false
	return r

func is_dodging() -> bool:
	return _active > 0.0

func _begin_dodge() -> void:
	_side_sign = 1.0 if randf() < 0.5 else -1.0
	_active = dodge_duration
	weight = strafe_strength
	strafe_dir = _side_vector()
	if randf() < jump_chance and _jump_cool <= 0.0:
		_jump_request = true
		_jump_cool = jump_cooldown

## Перпендикуляр к направлению полёта снежка, в горизонтальной плоскости.
func _side_vector() -> Vector3:
	var flat := Vector3(_threat_dir.x, 0.0, _threat_dir.z)
	if flat.length_squared() < 0.0001:
		flat = Vector3.FORWARD
	flat = flat.normalized()
	return Vector3(-flat.z, 0.0, flat.x) * _side_sign

## Возвращает velocity самого опасного снежка (или ZERO).
func _find_threat() -> Vector3:
	var tree := _body.get_tree()
	if tree == null:
		return Vector3.ZERO

	var me := _body.global_position + Vector3.UP * 0.9
	var cone_cos := cos(deg_to_rad(threat_cone_deg))
	var best_tti := max_time_to_impact
	var best_dir := Vector3.ZERO

	for node in tree.get_nodes_in_group(&"snowball"):
		var ball := node as RigidBody3D
		if ball == null:
			continue
		if ball.get(&"thrower_key") == _own_key:
			continue   # свои снежки не пугают

		var v := ball.linear_velocity
		var speed := v.length()
		if speed < min_ball_speed:
			continue

		var to_me := me - ball.global_position
		var dist := to_me.length()
		if dist > threat_radius or dist < 0.01:
			continue

		var tti := dist / speed
		if tti > best_tti:
			continue
		if (v / speed).dot(to_me / dist) < cone_cos:
			continue

		best_tti = tti
		best_dir = v

	return best_dir
