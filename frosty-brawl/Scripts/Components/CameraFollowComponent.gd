class_name CameraFollowComponent
extends RefCounted
## SRP: камера следует за персонажем, но НЕ вращается вместе с ним.
## Иначе курсор-прицел «убегает»: тело повернулось → камера повернулась →
## точка под курсором сместилась → вечная погоня за курсором.

var position_smoothing: float = 0.0  # 0 = жёстко, как была камера-ребёнок

var _body: Node3D
var _camera: Camera3D
var _world_offset: Vector3

func _init(body: Node3D, camera: Camera3D) -> void:
	_body = body
	_camera = camera
	# Фиксируем стартовый кадр из сцены (учитывает разворот на спавне)
	_world_offset = camera.global_position - body.global_position
	var fixed_basis := camera.global_basis
	camera.top_level = true             # отвязка от поворота тела
	camera.global_basis = fixed_basis   # ориентация зафиксирована навсегда
	camera.global_position = body.global_position + _world_offset

func update(delta: float) -> void:
	var target := _body.global_position + _world_offset
	if position_smoothing <= 0.0:
		_camera.global_position = target
	else:
		var t := 1.0 - exp(-position_smoothing * delta)
		_camera.global_position = _camera.global_position.lerp(target, t)
