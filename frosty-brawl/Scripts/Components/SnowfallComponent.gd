class_name SnowfallComponent
extends RefCounted
## SRP: только визуальный снег над ареной + расписание циклов.
## Про сеть НЕ знает — дирижёр (chill_zone) решает, кто ведёт тайминг и кому слать RPC.
## Частицы живут в дереве сцены, RefCounted строит их и обновляет состояние.
##
## Цикл: WAITING (5-10 с) → SNOWING (10-15 с) → WAITING → ...
## 🆕 Снежинки долетают до пола и тают на нём (collision hide-on-contact).

signal phase_changed(snowing: bool)

enum Phase { WAITING, SNOWING }

# ── Расписание (секунды) ──
var pause_min: float = 5.0
var pause_max: float = 10.0
var snow_min: float = 10.0
var snow_max: float = 15.0

# ── Форма зоны ──
var area_size: Vector2 = Vector2(50, 50)
var area_center: Vector3 = Vector3.ZERO
var fall_height: float = 18.0
var margin: float = 8.0
var _floor_y: float = 0.0   # 🆕 реальная высота пола арены

# ── Вид снега ──
var amount: int = 3500
var flake_scale_min: float = 0.06
var flake_scale_max: float = 0.16

var _particles: GPUParticles3D
var _phase: int = Phase.WAITING
var _timer: float = 0.0
var _rng := RandomNumberGenerator.new()

func _init(parent: Node3D, spawn_points: Array = [], cfg: Dictionary = {}) -> void:
	_rng.randomize()
	pause_min = cfg.get("pause_min", 5.0)
	pause_max = cfg.get("pause_max", 10.0)
	snow_min = cfg.get("snow_min", 10.0)
	snow_max = cfg.get("snow_max", 15.0)
	fall_height = cfg.get("height", 18.0)
	amount = cfg.get("amount", 3500)
	margin = cfg.get("margin", 8.0)

	_fit_area(spawn_points)
	_particles = _build_particles()
	parent.add_child(_particles)
	_particles.global_position = area_center + Vector3.UP * fall_height
	_add_ground_collision(parent)   # 🆕 плоскость, на которой тают снежинки

	# Старт раунда: первая пауза 5-10 с, снег ещё не идёт.
	_phase = Phase.WAITING
	_timer = _rng.randf_range(pause_min, pause_max)
	_particles.emitting = false

## Ведёт расписание. Дирижёр вызывает ТОЛЬКО у сервера (или офлайн).
func update(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	if _phase == Phase.WAITING:
		_phase = Phase.SNOWING
		_timer = _rng.randf_range(snow_min, snow_max)
		phase_changed.emit(true)
	else:
		_phase = Phase.WAITING
		_timer = _rng.randf_range(pause_min, pause_max)
		phase_changed.emit(false)

## Визуал: применяет состояние на ЛЮБОМ пире (по RPC или локально).
func set_snowing(snowing: bool) -> void:
	if _particles:
		_particles.emitting = snowing

# ─── ПОСТРОЕНИЕ ───

## Подгоняет зону под точки спавна арены (+ запас по краям).
func _fit_area(points: Array) -> void:
	if points.is_empty():
		return
	var min_p := Vector3(INF, INF, INF)
	var max_p := Vector3(-INF, -INF, -INF)
	for p in points:
		var pos: Vector3 = p.global_position
		min_p.x = minf(min_p.x, pos.x)
		min_p.y = minf(min_p.y, pos.y)
		min_p.z = minf(min_p.z, pos.z)
		max_p.x = maxf(max_p.x, pos.x)
		max_p.y = maxf(max_p.y, pos.y)
		max_p.z = maxf(max_p.z, pos.z)
	var center := (min_p + max_p) * 0.5
	var size := max_p - min_p
	_floor_y = min_p.y                       # 🆕 пол = самая низкая точка спавна
	area_center = Vector3(center.x, _floor_y, center.z)
	area_size = Vector2(size.x + margin * 2.0, size.z + margin * 2.0)

func _build_particles() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Snowfall"
	p.amount = amount
	p.lifetime = 10.0                        # 🆕 живёт дольше — точно долетит
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(
		Vector3(-area_size.x * 0.5 - 2.0, -fall_height - 4.0, -area_size.y * 0.5 - 2.0),
		Vector3(area_size.x + 4.0, fall_height + 8.0, area_size.y + 4.0))

	var mat := ParticleProcessMaterial.new()
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	mat.emission_box_extents = Vector3(area_size.x * 0.5, 0.5, area_size.y * 0.5)
	mat.direction = Vector3(0, -1, 0)
	mat.spread = 10.0
	mat.initial_velocity_min = 1.0
	mat.initial_velocity_max = 2.0
	mat.gravity = Vector3(0, -3.5, 0)        # 🆕 бодрее падает, «парение» меньше
	mat.scale_min = flake_scale_min
	mat.scale_max = flake_scale_max
	# 🆕 КЛЮЧЕВОЕ: снежинки сталкиваются с полом и исчезают на нём.
	mat.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	# Турбулентность = органичный дрейф, но не мешает падению.
	mat.turbulence_enabled = true
	mat.turbulence_noise_strength = 0.5
	mat.turbulence_noise_scale = 2.0
	mat.turbulence_noise_speed = Vector3(0.3, 0.1, 0.3)
	mat.color_ramp = _make_fade_ramp()
	p.process_material = mat

	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	var sm := StandardMaterial3D.new()
	sm.albedo_texture = _make_flake_texture()
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sm.vertex_color_use_as_albedo = true
	sm.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	quad.material = sm
	p.draw_pass_1 = quad
	return p

## 🆕 Невидимая плоскость у пола: снежинки тают ровно на земле.
func _add_ground_collision(parent: Node3D) -> void:
	var box := GPUParticlesCollisionBox3D.new()
	box.name = "SnowGround"
	box.size = Vector3(area_size.x + 4.0, 0.5, area_size.y + 4.0)
	parent.add_child(box)
	# Верхняя грань бокса = уровень пола, снежинки гаснут при касании.
	box.global_position = Vector3(area_center.x, _floor_y - 0.25, area_center.z)

## Мягкая круглая снежинка (радиальный градиент), генерируется в коде.
func _make_flake_texture() -> ImageTexture:
	var size := 32
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(size * 0.5, size * 0.5)
	for y in size:
		for x in size:
			var d := Vector2(x, y).distance_to(c) / (size * 0.5)
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)  # smoothstep — мягкий край
			img.set_pixel(x, y, Color(0.95, 0.97, 1.0, a))
	return ImageTexture.create_from_image(img)

## 🆕 Появление вверху, видимость почти до конца, растворение в самом конце.
func _make_fade_ramp() -> GradientTexture1D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.04, 0.92, 1.0])
	grad.colors = PackedColorArray([
		Color(1, 1, 1, 0), Color(1, 1, 1, 0.95),
		Color(1, 1, 1, 0.95), Color(1, 1, 1, 0)])
	var tex := GradientTexture1D.new()
	tex.gradient = grad
	return tex
