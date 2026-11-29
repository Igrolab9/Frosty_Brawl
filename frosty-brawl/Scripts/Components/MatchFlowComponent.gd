class_name MatchFlowComponent
extends RefCounted
## SRP: чистые правила боя — кто ещё жив и кто победил.
## Ни сети, ни UI: данные через методы, результат через сигнал (DIP).

signal finished(winner_key: StringName) # &"" = ничья

var _alive: Dictionary = {} # StringName -> true
var _running: bool = false

func begin(keys: Array[StringName]) -> void:
	_alive.clear()
	for key in keys:
		_alive[key] = true
	_running = _alive.size() >= 2

func mark_dead(key: StringName) -> void:
	if not _running or not _alive.has(key):
		return
	_alive.erase(key)
	if _alive.size() > 1:
		return
	_running = false
	var winner: StringName = &""
	if _alive.size() == 1:
		winner = _alive.keys()[0]
	finished.emit(winner)
