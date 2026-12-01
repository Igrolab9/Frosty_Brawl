class_name MovementComponent
extends RefCounted

const ICE_ACCEL := 6.0      # м/с² — подруливание на льду (дрифт)
const ICE_FRICTION := 0.0   # нулевое трение
const ICE_SNAP := 0.1
const AIM_EPS_SQ := 0.001   # не дёргаемся, когда курсор прямо на персонаже

var is_jump: bool = false
var is_moving: bool = false

var look_at_cursor: bool = true

## «Чувствительность» прицела — масштаб отклонения курсора от центра экрана.
## 1.0 = точный прицел 1:1 (персонаж смотрит ровно под курсор).
## 0.5 = в 2 раза спокойнее: курсор у края экрана, а взгляд — на полпути.
## Это НЕ сглаживание: поворот по-прежнему мгновенный.
var aim_sensitivity: float = 0.02

var _body: CharacterBody3D
var _camera: Camera3D
var on_ice: bool = false

func _init(body: CharacterBody3D, camera: Camera3D = null) -> void:
	_body = body
	_camera = camera

func set_camera(camera: Camera3D) -> void:
	_camera = camera

func set_on_ice(value: bool) -> void:
	on_ice = value
	_body.floor_stop_on_slope = not value
	_body.floor_snap_length = ICE_SNAP if value else 0.3

func update(delta: float, speed: float, jump_velocity: float) -> void:
	# Гравитация: на льду ВСЕГДА, иначе не будет разгона вниз по склону
	if not _body.is_on_floor() or on_ice:
		_body.velocity += _body.get_gravity() * delta

	# Прыжок
	if Input.is_action_just_pressed("ui_accept") and _body.is_on_floor():
		_body.velocity.y = jump_velocity

	# Прицел — ДО расчёта движения: WASD считается от уже нового разворота,
	# как в CS (W — туда, куда смотрим)
	if look_at_cursor and _camera != null:
		_aim_at_cursor()

	# Направление движения
	var input_dir := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var direction := (_body.transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	var horizontal := Vector2(_body.velocity.x, _body.velocity.z)

	if direction != Vector3.ZERO:
		var target := Vector2(-direction.x, -direction.z) * speed
		if on_ice:
			# На льду скорость не прыгает к цели, а медленно подтягивается — дрифт
			horizontal = horizontal.move_toward(target, ICE_ACCEL * delta)
		else:
			horizontal = target
	else:
		if on_ice:
			horizontal = horizontal.move_toward(Vector2.ZERO, ICE_FRICTION * delta) # = 0, не гасим
		else:
			horizontal = horizontal.move_toward(Vector2.ZERO, speed)

	_body.velocity.x = horizontal.x
	_body.velocity.z = horizontal.y

	_body.move_and_slide()

	is_jump = not _body.is_on_floor()
	# На льду считаем "движется", даже если едет по инерции без ввода
	is_moving = direction != Vector3.ZERO or (on_ice and horizontal.length() > 0.5)

## Мгновенный разворот на курсор: луч из камеры через курсор пересекаем
## с горизонтальной плоскостью на высоте персонажа — точная точка прицела
## при любом наклоне камеры. Никакого lerp — поворот в том же кадре.
func _aim_at_cursor() -> void:
	var viewport := _body.get_viewport()
	var mouse_pos := viewport.get_mouse_position()

	# Усиление прицела: жмём отклонение курсора от центра экрана.
	# 1.0 — курсор = прицел; < 1.0 — спокойнее; > 1.0 — резче.
	if not is_equal_approx(aim_sensitivity, 1.0):
		var center := viewport.get_visible_rect().size * 0.5
		mouse_pos = center + (mouse_pos - center) * aim_sensitivity

	var ray_from := _camera.project_ray_origin(mouse_pos)
	var ray_dir := _camera.project_ray_normal(mouse_pos)
	var aim_plane := Plane(Vector3.UP, _body.global_position.y)

	var hit = aim_plane.intersects_ray(ray_from, ray_dir)
	if hit == null:
		return  # курсор выше горизонта — держим текущий разворот

	var to_target: Vector3 = hit - _body.global_position
	to_target.y = 0.0
	if to_target.length_squared() > AIM_EPS_SQ:
		_body.rotation.y = atan2(to_target.x, to_target.z)
