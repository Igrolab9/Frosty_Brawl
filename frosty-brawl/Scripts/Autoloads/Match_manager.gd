extends Node
## Дирижёр хода матча: тонкий RPC-слой + правила в MatchFlowComponent.
## Все @rpc живут ЗДЕСЬ (autoload переживает смену сцен).
## Реванш идёт поверх живого Net, но со строгой очерёдностью:
##   1) сервер снимает игроков со спавнера (despawn-пакеты уходят ПЕРВЫМИ);
##   2) только потом рассылается restart RPC (тот же надёжный канал 0);
##   3) новые игроки спавнятся лишь после того, как КАЖДЫЙ пир загрузил арену.
## Это убирает гонку change_scene_to_* ↔ spawn/despawn (godotengine/godot#68407).

signal match_finished(winner_key: StringName)
signal restart_preparing            # сервер: сейчас снимем игроков со спавнера
signal arenas_ready                 # сервер: все пиры загрузили арену — можно спавнить

const GAME_SCENE := "res://Scenes/Levels/chill_zone.tscn"
const MODE_MENU_SCENE := "res://Scenes/Levels/game_mode_menu.tscn"
const ARENA_WAIT_TIMEOUT := 5.0     # страховка, если клиент не подтвердил арену

enum State { IDLE, PLAYING, FINISHED }

var _rules := MatchFlowComponent.new()
var _state: State = State.IDLE
var _winner: StringName = &""

# ─── Готовность арен (ведёт только сервер) ───
var _arena_ready: Dictionary = {}   # peer_id -> true
var _arena_gate_open: bool = false
var _arena_gate_gen: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # RPC обязаны работать на паузе!
	_rules.finished.connect(_on_rules_finished)
	Net.server_closed.connect(_on_server_closed)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

# ─── API для геймплея ───

func begin_match(keys: Array[StringName]) -> void:
	_state = State.PLAYING
	_winner = &""
	if _is_server():
		_rules.begin(keys) # правила ведёт только сервер

func report_death(key: StringName) -> void:
	if _state != State.PLAYING:
		return
	if _is_server():
		_rules.mark_dead(key)
	else:
		_rpc_report_death.rpc_id(1, String(key))

func request_restart() -> void:
	# Реванш запускает только хост и только после конца боя.
	if not _is_server() or _state != State.FINISHED:
		return
	# Сбрасываем гейт готовности под новую арену.
	_arena_ready.clear()
	_arena_gate_open = false
	# 1) Сервер снимает игроков со спавнера СЕЙЧАС → despawn-пакеты (канал 0)
	#    уходят РАНЬШЕ restart RPC и обрабатываются клиентом на живой старой сцене.
	restart_preparing.emit()
	# 2) Рассылаем перезагрузку (тот же надёжный канал 0 → порядок гарантирован).
	if _has_network():
		_rpc_restart.rpc()
	_restart_local()

func leave_to_menu() -> void:
	_state = State.IDLE
	_arena_ready.clear()
	_arena_gate_open = false
	get_tree().paused = false
	Net.leave() # соединение рвём ТОЛЬКО здесь
	_change_scene(MODE_MENU_SCENE)

func is_finished() -> bool:
	return _state == State.FINISHED

func is_host() -> bool:
	return _is_server()

# ─── Готовность арены (вызывает chill_zone._ready у КАЖДОГО пира) ───

func notify_arena_ready() -> void:
	if _is_server():
		_arena_gate_gen += 1
		_arena_ready[multiplayer.get_unique_id()] = true
		_check_arena_gate()
		if not _arena_gate_open:
			_arm_gate_timeout(_arena_gate_gen)
	else:
		if _has_network():
			_rpc_arena_ready.rpc_id(1)

func arenas_all_ready() -> bool:
	return _arena_gate_open

# ─── RPC (тонкие, вся логика в компоненте/дирижёре) ───

@rpc("any_peer", "call_remote", "reliable")
func _rpc_report_death(key: String) -> void:
	if _is_server():
		_rules.mark_dead(StringName(key))

@rpc("authority", "call_remote", "reliable")
func _rpc_finished(winner_key: String) -> void:
	_finish_local(StringName(winner_key))

@rpc("authority", "call_remote", "reliable")
func _rpc_restart() -> void:
	_restart_local()

@rpc("any_peer", "call_remote", "reliable")
func _rpc_arena_ready() -> void:
	if not _is_server():
		return
	_arena_ready[multiplayer.get_remote_sender_id()] = true
	_check_arena_gate()

# ─── внутреннее ───

func _on_rules_finished(winner_key: StringName) -> void:
	if _has_network():
		_rpc_finished.rpc(String(winner_key))
	_finish_local(winner_key)

func _finish_local(winner_key: StringName) -> void:
	if _state != State.PLAYING:
		return # защита от запоздалых RPC после выхода/реванша
	_state = State.FINISHED
	_winner = winner_key
	get_tree().paused = true # бой заморожен; Net/BattleStats/Match — ALWAYS
	match_finished.emit(winner_key)

func _restart_local() -> void:
	if _state != State.FINISHED:
		return
	_state = State.IDLE # PLAYING вернётся из chill_zone через begin_match()
	_winner = &""
	get_tree().paused = false
	_change_scene(GAME_SCENE)

func _check_arena_gate() -> void:
	if _arena_gate_open:
		return
	for pid in multiplayer.get_peers():
		if not _arena_ready.has(pid):
			return
	_open_arena_gate()

func _open_arena_gate() -> void:
	if _arena_gate_open:
		return
	_arena_gate_open = true
	arenas_ready.emit()

func _arm_gate_timeout(gen: int) -> void:
	get_tree().create_timer(ARENA_WAIT_TIMEOUT).timeout.connect(_on_gate_timeout.bind(gen))

func _on_gate_timeout(gen: int) -> void:
	if gen == _arena_gate_gen and not _arena_gate_open:
		push_warning("Match: не все пиры подтвердили арену — спавню по таймауту")
		_open_arena_gate()

func _on_server_closed() -> void:
	# Хост вышел во время боя/итогов — клиентов уводим в меню режимов.
	if _state == State.IDLE:
		return # в меню это обрабатывают сами меню-сцены
	_state = State.IDLE
	_arena_ready.clear()
	_arena_gate_open = false
	get_tree().paused = false
	_change_scene(MODE_MENU_SCENE)

func _on_peer_disconnected(peer_id: int) -> void:
	if not _is_server():
		return
	_arena_ready.erase(peer_id)
	_check_arena_gate() # если ждали ушедшего — гейт откроется без него
	# Игрок ливнул из боя — считаем его выбывшим, иначе бой не завершится.
	if _state == State.PLAYING:
		_rules.mark_dead(StringName(str(peer_id)))

func _is_server() -> bool:
	return not _has_network() or multiplayer.is_server()

func _has_network() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not (peer is OfflineMultiplayerPeer)

# ─── Безопасная смена сцены (работает и в экспорте) ───
func _change_scene(scene_path: String) -> void:
	# ResourceLoader.exists понимает ремап .tscn → .scn/.remap в экспорте.
	if not ResourceLoader.exists(scene_path):
		push_error("Match: ресурс сцены не найден — %s" % scene_path)
		return
	get_tree().call_deferred("change_scene_to_file", scene_path)
