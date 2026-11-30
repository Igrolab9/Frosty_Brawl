class_name MovementComponent
extends RefCounted

const ICE_ACCEL := 6.0      # м/с² — как быстро можно подруливать на льду (дрифт)
const ICE_FRICTION := 0.0   # нулевое трение
const ICE_SNAP := 0.1       # маленький snap против дребезга is_on_floor()

var is_jump: bool = false
var is_moving: bool = false

var look_at_cursor: bool = true
var rotation_speed: float = 1.0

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

	# Поворот за курсором мыши
	if look_at_cursor and _camera != null:
		_rotate_toward_cursor(delta)

	_body.move_and_slide()

	is_jump = not _body.is_on_floor()
	# На льду считаем "движется", даже если едет по инерции без ввода —
	# иначе анимация/шаги будут стоять, пока персонаж катится
	is_moving = direction != Vector3.ZERO or (on_ice and horizontal.length() > 0.5)

func _rotate_toward_cursor(delta: float) -> void:
	var mouse_pos := _body.get_viewport().get_mouse_position()
	var distance := _camera.global_position.distance_to(_body.global_position)
	var target_world_pos := _camera.project_position(mouse_pos, distance)

	var to_target := target_world_pos - _body.global_position
	to_target.y = 0.0

	if to_target.length_squared() > 0.001:
		var target_angle := atan2(to_target.x, to_target.z)
		var current_angle := _body.rotation.y
		_body.rotation.y = lerp_angle(current_angle, target_angle, rotation_speed * delta)
