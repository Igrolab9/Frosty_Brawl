class_name BotMoveIntent
extends RefCounted
## SRP: только данные «что подмешать к движению». Логики нет.
## DIP: BotMovementComponent зависит от этой абстракции, а не от боя/уворота.

var strafe_dir: Vector3 = Vector3.ZERO   # мировой вектор бокового шага
var strafe_weight: float = 0.0           # 0..1 — насколько сильно подмешиваем
var jump: bool = false                   # разовый запрос прыжка
var face_dir: Vector3 = Vector3.ZERO     # куда смотреть (плоский)
var has_face: bool = false               # если false — смотрим по направлению движения
