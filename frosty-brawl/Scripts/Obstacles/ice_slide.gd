extends Node3D

var _ice_zone: IceZoneComponent

func _ready() -> void:
	_ice_zone = IceZoneComponent.new($Area3D)
