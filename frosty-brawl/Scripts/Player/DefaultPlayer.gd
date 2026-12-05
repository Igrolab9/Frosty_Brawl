class_name Player
extends CharacterBody3D

@export var move_speed: float = 10.0
@export var jump_force: float = 7.0
@export var player_health: float = 10.0
@export var throw_socket_path: NodePath

# Флаг роли: true = бот, false = человек (управляется через CharacterSpawner)
@export var is_bot: bool = false

@export_group("Audio")
@export var audio_container_path: NodePath = ^"Audio"
@export var audio_bus: StringName = &"Master"
@export var apply_3d_audio_settings: bool = true
@export var audio_unit_size: float = 12.0
@export var audio_max_distance: float = 45.0

@export_group("Footsteps")
@export var footstep_mode: FootstepComponent.Mode = FootstepComponent.Mode.AUTO
@export var step_interval: float = 0.35
@export_range(0.0, 0.3) var step_pitch_jitter: float = 0.08

@export_group("Overhead Health")
@export var overhead_bar_enabled: bool = true
@export var overhead_bar_height: float = 3.0
@export var overhead_bar_show_own: bool = false
@export var overhead_bar_through_walls: bool = false

var _movement: MovementComponent
var _bot_movement: BotMovementComponent
var _bot_combat: BotCombatComponent      # 🆕 выбор цели + бросок
var _bot_dodge: BotDodgeComponent        # 🆕 уворот от снежков
var _bot_intent: BotMoveIntent           # 🆕 данные для BotMovementComponent
var _animation: AnimationComponent
var _snowball_spawner: SnowballSpawnerComponent
var _player_health: HealthComponent
var _health_ui: HealthUIComponent
var _overhead_health: OverheadHealthComponent
var _audio: AudioComponent
var _footsteps: FootstepComponent
var _throw_socket: Node3D
var _net_sync: NetworkSyncComponent

var _is_dead: bool = false
var _last_health: float = -1.0
var _prev_airborne: bool = false

# ─── Реплицированное состояние локомоции ───
var _net_is_moving: bool = false
var _net_is_airborne: bool = false
var _sent_moving: bool = false
var _sent_airborne: bool = false
var _sent_dead: bool = false

# Кэш одиночных фраз
var _hit_phrase_tracks: Array[AudioStream] = []

@onready var camera: Camera3D = $Camera3D
@onready var health_slider: Slider = $CanvasLayer/Health_slider
@onready var health_label: Label = $CanvasLayer/Health_label
@onready var start_dialog: AudioStreamPlayer3D = $Audio/Start_dialog
@onready var hit_phrase: AudioStreamPlayer3D = $Audio/Hit_phrase

signal died

func _ready() -> void:
	var animator := _find_animator(self)
	assert(animator != null, "Player: внутри модели нет CharacterAnimator!")

	if is_bot:
		_bot_movement = BotMovementComponent.new(self)
		if camera:
			camera.current = false
		$CanvasLayer.visible = false
	else:
		_movement = MovementComponent.new(self, camera)
		$CanvasLayer.visible = is_multiplayer_authority()
		if camera:
			camera.current = is_multiplayer_authority()

	_animation = AnimationComponent.new(animator)

	# ─── ЗВУК ───
	_audio = AudioComponent.new(self, get_node_or_null(audio_container_path))
	_audio.set_bus(audio_bus)
	if apply_3d_audio_settings:
		_audio.configure_3d(audio_unit_size, audio_max_distance)
	_audio.set_pitch_jitter(&"walk", step_pitch_jitter)
	_audio.set_cooldown(&"jump", 0.20)
	_audio.set_cooldown(&"land", 0.25)
	_audio.set_cooldown(&"hurt", 0.15)

	_footsteps = FootstepComponent.new(_audio, &"walk")
	_footsteps.mode = footstep_mode
	_footsteps.step_interval = step_interval

	# ─── Здоровье ───
	_player_health = HealthComponent.new(self, player_health)
	_player_health.health_changed.connect(_on_health_changed)
	_player_health.died.connect(_on_died)

	_throw_socket = _resolve_throw_socket()
	assert(_throw_socket != null, "В Player.gd: throw_socket не найден! Проверь путь $...")

	_snowball_spawner = SnowballSpawnerComponent.new(self, camera, _throw_socket)
	_snowball_spawner.spawn_replicated.connect(_on_snowball_replicated)

	# ─── 🆕 AI БОТА ───
	# Создаём ПОСЛЕ спавнера: боевому компоненту нужен его кулдаун.
	if is_bot:
		_bot_intent = BotMoveIntent.new()
		_bot_dodge = BotDodgeComponent.new(self)
		_bot_combat = BotCombatComponent.new(self, Callable(self, &"_bot_can_throw"))
		_bot_combat.throw_requested.connect(_on_bot_throw_requested)

	_health_ui = HealthUIComponent.new(health_slider, health_label)
	_health_ui.bind(_player_health)

	# ─── Шкала над головой ───
	if overhead_bar_enabled:
		_overhead_health = OverheadHealthComponent.new(self, overhead_bar_height, overhead_bar_through_walls)
		_overhead_health.set_health(_player_health.get_health(), _player_health.get_max_health())
		_overhead_health.set_visible(overhead_bar_show_own or is_bot or not is_multiplayer_authority())

	add_to_group(&"damageable")

	if GameState.is_multiplayer() and not is_bot:
		_net_sync = NetworkSyncComponent.new(self)

	_setup_hit_phrases()

	start_dialog.play()

func _physics_process(delta: float) -> void:
	# ── 1. Симуляция: только у владельца ──
	if is_multiplayer_authority():
		if _is_dead:
			if not is_on_floor():
				velocity += get_gravity() * delta
				move_and_slide()
		else:
			if is_bot:
				_update_bot_ai(delta)                                        # 🆕
				_bot_movement.update(delta, move_speed, jump_force, _bot_intent)  # 🆕
			else:
				_movement.update(delta, move_speed, jump_force)
				_attack()

		_broadcast_locomotion()

	# ── 2. Визуал и звук: у ВСЕХ, по реплицированным флагам ──
	_animation.update(_net_is_airborne, _net_is_moving)

	var speed_ratio := 1.0
	if is_multiplayer_authority():
		speed_ratio = Vector2(velocity.x, velocity.z).length() / maxf(move_speed, 0.01)
	_footsteps.update(delta, _net_is_moving, _net_is_airborne, speed_ratio)

	if _net_is_airborne != _prev_airborne:
		_prev_airborne = _net_is_airborne
		if not _is_dead:
			_audio.play(&"jump" if _net_is_airborne else &"land")

func get_audio() -> AudioComponent:
	return _audio

# ─── 🆕 AI БОТА ───

## Дирижёр: тикает компоненты и перекладывает их решения в BotMoveIntent.
## Сам ничего не решает — только соединяет (композиция над наследованием).
func _update_bot_ai(delta: float) -> void:
	_bot_dodge.update(delta)
	_bot_combat.update(delta)

	_bot_intent.strafe_dir = _bot_dodge.strafe_dir
	_bot_intent.strafe_weight = _bot_dodge.weight
	_bot_intent.jump = _bot_dodge.consume_jump()
	_bot_intent.has_face = _bot_combat.has_target()
	_bot_intent.face_dir = _bot_combat.get_face_direction()

## Инжект зависимости: боевой компонент не знает про SnowballSpawnerComponent.
func _bot_can_throw() -> bool:
	return _snowball_spawner != null and _snowball_spawner.is_ready()

## Бот попросил бросок — дирижёр делает то же, что _attack() у человека.
func _on_bot_throw_requested(direction: Vector3) -> void:
	if _is_dead:
		return
	_play_throw_net()
	_snowball_spawner.spawn_directed(direction)
	_play_sound_net(&"throw")

# ─── СЕТЬ ───

func _broadcast_locomotion() -> void:
	var current_is_moving := false
	var current_is_jump := false

	if is_bot and _bot_movement != null:
		current_is_moving = _bot_movement.is_moving
		current_is_jump = _bot_movement.is_jump
	elif not is_bot and _movement != null:
		current_is_moving = _movement.is_moving
		current_is_jump = _movement.is_jump

	var moving := current_is_moving and not _is_dead
	var airborne := current_is_jump

	if moving == _sent_moving and airborne == _sent_airborne and _is_dead == _sent_dead:
		return

	_sent_moving = moving
	_sent_airborne = airborne
	_sent_dead = _is_dead

	_net_is_moving = moving
	_net_is_airborne = airborne
	_rpc_locomotion.rpc(moving, airborne, _is_dead)

@rpc("authority", "call_remote", "reliable", 2)
func _rpc_locomotion(moving: bool, airborne: bool, dead: bool) -> void:
	_net_is_moving = moving
	_net_is_airborne = airborne
	if dead:
		_on_died()

func _play_sound_net(id: StringName) -> void:
	_audio.play(id)
	if is_multiplayer_authority() and multiplayer.get_peers().size() > 0:
		_rpc_sound.rpc(id)

@rpc("authority", "call_remote", "reliable", 2)
func _rpc_sound(id: StringName) -> void:
	_audio.play(id)

func _play_throw_net() -> void:
	_animation.play_throw()
	if is_multiplayer_authority() and multiplayer.get_peers().size() > 0:
		_rpc_throw_anim.rpc()

@rpc("authority", "call_remote", "reliable", 2)
func _rpc_throw_anim() -> void:
	_animation.play_throw()

func _on_snowball_replicated(origin: Vector3, direction: Vector3) -> void:
	if multiplayer.get_peers().size() > 0:
		_rpc_spawn_snowball.rpc(origin, direction)

@rpc("authority", "call_remote", "reliable", 2)
func _rpc_spawn_snowball(origin: Vector3, direction: Vector3) -> void:
	_snowball_spawner.spawn_remote(origin, direction)

@rpc("authority", "call_remote", "reliable", 2)
func _rpc_health(current: float, max_health: float) -> void:
	if _overhead_health:
		_overhead_health.set_health(current, max_health)

func _attack() -> void:
	if Input.is_action_just_pressed("ui_throw"):
		_play_throw_net()
		_snowball_spawner.spawn()
		_play_sound_net(&"throw")

# ─── ЗДОРОВЬЕ ───

@rpc("any_peer", "call_local", "reliable")
func take_damage(amount: float) -> void:
	if not is_multiplayer_authority():
		return
	if _is_dead:
		return
	_player_health.take_damage(amount)

@rpc("any_peer", "call_local", "reliable")
func heal(amount: float) -> void:
	if not is_multiplayer_authority():
		return
	if _is_dead:
		return
	_player_health.heal(amount)

func _on_health_changed(current: float, max_health: float) -> void:
	if _last_health >= 0.0 and current < _last_health:
		_play_sound_net(&"hurt")
		# 🆕 Бот реагирует на попадание уворотом
		if is_bot and _bot_dodge != null:
			_bot_dodge.notify_hit()
		# Фраза только если персонаж выжил (на смертельном ударе — крик смерти)
		if current > 0.0:
			_play_random_hit_phrase()
	_last_health = current

	if _overhead_health:
		_overhead_health.set_health(current, max_health)
	if is_multiplayer_authority() and multiplayer.get_peers().size() > 0:
		_rpc_health.rpc(current, max_health)

func _on_died() -> void:
	if _is_dead:
		return
	_is_dead = true
	print("Персонаж ", name, " погиб!")

	_animation.play_death()
	_footsteps.stop()
	_audio.stop_all()
	hit_phrase.stop()
	_audio.play(&"death")

	if _overhead_health:
		_overhead_health.set_visible(false)

	$CollisionShape3D.set_deferred("disabled", true)

	if is_multiplayer_authority():
		died.emit()

	if _movement:
		_movement.set_on_ice(false)

# ─── ФРАЗЫ ПРИ ПОПАДАНИИ ───

func _setup_hit_phrases() -> void:
	_hit_phrase_tracks.clear()

	var playlist := hit_phrase.stream as AudioStreamPlaylist
	if playlist:
		for i in playlist.stream_count:
			var s := playlist.get_list_stream(i)
			if s:
				_hit_phrase_tracks.append(s)
	elif hit_phrase.stream:
		_hit_phrase_tracks.append(hit_phrase.stream)

	hit_phrase.bus = audio_bus
	if apply_3d_audio_settings:
		hit_phrase.unit_size = audio_unit_size
		hit_phrase.max_distance = audio_max_distance
		hit_phrase.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE

func _play_random_hit_phrase() -> void:
	if _hit_phrase_tracks.is_empty():
		return
	var idx: int = randi() % _hit_phrase_tracks.size()
	_play_phrase_index(idx)
	if is_multiplayer_authority() and multiplayer.get_peers().size() > 0:
		_rpc_hit_phrase.rpc(idx)

func _play_phrase_index(idx: int) -> void:
	if idx < 0 or idx >= _hit_phrase_tracks.size():
		return
	hit_phrase.stream = _hit_phrase_tracks[idx]
	hit_phrase.play()

@rpc("authority", "call_remote", "reliable", 2)
func _rpc_hit_phrase(idx: int) -> void:
	_play_phrase_index(idx)

# ─── ВСПОМОГАТЕЛЬНЫЕ ───

func _find_animator(node: Node) -> CharacterAnimator:
	for child in node.get_children():
		if child is CharacterAnimator:
			return child
		var found := _find_animator(child)
		if found != null:
			return found
	return null

func _resolve_throw_socket() -> Node3D:
	if not throw_socket_path.is_empty():
		var explicit := get_node_or_null(throw_socket_path)
		if explicit is Node3D:
			return explicit

	var named := find_child("ThrowSocket", true, false)
	if named is Node3D:
		return named

	var slot := find_child("handslot_r", true, false)
	if slot is Node3D:
		return slot

	return null

func is_dead() -> bool:
	return _is_dead

func set_on_ice(value: bool) -> void:
	if not is_multiplayer_authority():
		return
	if _movement:
		_movement.set_on_ice(value)
	if _bot_movement and _bot_movement.has_method("set_on_ice"):
		_bot_movement.set_on_ice(value)
