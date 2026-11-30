class_name IceZoneComponent
extends RefCounted

var _area: Area3D

func _init(area: Area3D) -> void:
	_area = area
	_area.body_entered.connect(_on_body_entered)
	_area.body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node3D) -> void:
	_set_ice(body, true)

func _on_body_exited(body: Node3D) -> void:
	_set_ice(body, false)

func _set_ice(body: Node3D, value: bool) -> void:
	if body.has_method("set_on_ice"):
		body.set_on_ice(value)
