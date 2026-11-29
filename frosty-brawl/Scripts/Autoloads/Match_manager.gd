extends Node
## Дирижёр хода матча: тонкий RPC-слой + правила в MatchFlowComponent.
## Все @rpc живут ЗДЕСЬ (autoload переживает смену сцен).
## Соединение и лобби НЕ трогает — реванш идёт поверх живого Net.

signal match_finished(winner_key: StringName)

const GAME_SCENE := "res://Scenes/Levels/chill_zone.tscn"
const MODE_MENU_SCENE := "res://Scenes/Levels/game_mode_menu.tscn"

enum State { IDLE, PLAYING, FINISHED }

var _rules := MatchFlowComponent.new()
var _state: State = State.IDLE
var _winner: StringName = &""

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
	# Статистику сбросит chill_zone._ready() через BattleStats.reset_match().
	if _has_network():
		_rpc_restart.rpc()
	_restart_local()

func leave_to_menu() -> void:
	_state = State.IDLE
	get_tree().paused = false
	Net.leave() # соединение рвём ТОЛЬКО здесь
	get_tree().change_scene_to_file(MODE_MENU_SCENE)

func is_finished() -> bool:
	return _state == State.FINISHED

func is_host() -> bool:
	return _is_server()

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
	_state = State.IDLE # PLAYING вернётся из chill_zone._ready → begin_match()
	_winner = &""
	get_tree().paused = false
	if get_tree().change_scene_to_file(GAME_SCENE) != OK:
		push_error("Match: не удалось перезагрузить арену")

func _on_server_closed() -> void:
	# Хост вышел во время боя/итогов — клиентов уводим в меню режимов.
	if _state == State.IDLE:
		return # в меню это обрабатывают сами меню-сцены
	_state = State.IDLE
	get_tree().paused = false
	get_tree().change_scene_to_file(MODE_MENU_SCENE)

func _on_peer_disconnected(peer_id: int) -> void:
	# Игрок ливнул из боя — считаем его выбывшим, иначе бой не завершится.
	# Онлайн имя узла игрока == str(peer_id) — см. chill_zone._spawn_network_player.
	if _is_server() and _state == State.PLAYING:
		_rules.mark_dead(StringName(str(peer_id)))

func _is_server() -> bool:
	return not _has_network() or multiplayer.is_server()

func _has_network() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not (peer is OfflineMultiplayerPeer)
