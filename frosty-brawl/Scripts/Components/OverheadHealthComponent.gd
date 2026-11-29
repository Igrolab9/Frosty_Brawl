class_name OverheadHealthComponent
extends RefCounted
## SRP: только визуальная шкала здоровья над головой (billboard).
## Про сеть и урон НЕ знает — дирижёр (Player) вызывает set_health().
## Узлы живут в дереве сцены, RefCounted лишь строит и обновляет их.
##
## Устройство: ProgressBar + Label рисуются в мини-SubViewport (2D),
## а Sprite3D показывает текстуру viewport в 3D и всегда смотрит в камеру.
## Viewport перерисовывается ТОЛЬКО при изменении HP (UPDATE_ONCE) — дёшево.

const VIEWPORT_SIZE := Vector2i(200, 28)
const PIXEL_SIZE := 0.01   # ширина шкалы в мире: 160 px * 0.005 = 0.8 м

const COLOR_FULL := Color(0.25, 0.85, 0.35)  # зелёный
const COLOR_MID  := Color(0.95, 0.80, 0.20)  # жёлтый
const COLOR_LOW  := Color(0.90, 0.25, 0.20)  # красный

var _root: Node3D
var _viewport: SubViewport
var _bar: ProgressBar
var _label: Label
var _fill_style: StyleBoxFlat

func _init(owner: Node3D, height: float, through_walls: bool = false) -> void:
	_root = Node3D.new()
	_root.name = "OverheadHealth"
	_root.position = Vector3(0.0, height, 0.0)  # над головой, в локальных координатах игрока

	# ── 2D-начинка ──
	_viewport = SubViewport.new()
	_viewport.size = VIEWPORT_SIZE
	_viewport.transparent_bg = true
	_viewport.disable_3d = true
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_root.add_child(_viewport)

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	bg.set_corner_radius_all(7)

	_fill_style = StyleBoxFlat.new()
	_fill_style.bg_color = COLOR_FULL
	_fill_style.set_corner_radius_all(7)

	_bar = ProgressBar.new()
	_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bar.show_percentage = false
	_bar.min_value = 0.0
	_bar.max_value = 100.0
	_bar.value = 100.0
	_bar.add_theme_stylebox_override(&"background", bg)
	_bar.add_theme_stylebox_override(&"fill", _fill_style)
	_viewport.add_child(_bar)

	_label = Label.new()
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override(&"font_size", 18)
	_label.add_theme_color_override(&"font_color", Color.WHITE)
	_label.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.9))
	_label.add_theme_constant_override(&"outline_size", 5)
	_viewport.add_child(_label)

	# ── 3D-витрина ──
	var sprite := Sprite3D.new()
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED  # всегда лицом к активной камере
	sprite.no_depth_test = through_walls               # true = видно сквозь стены
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.pixel_size = PIXEL_SIZE
	_root.add_child(sprite)

	owner.add_child(_root)
	# Текстуру подключаем ПОСЛЕ входа viewport в дерево — так надёжнее.
	sprite.texture = _viewport.get_texture()

## Единственная точка входа: дирижёр передаёт актуальное HP.
func set_health(current: float, max_health: float) -> void:
	var ratio := clampf(current / maxf(max_health, 0.01), 0.0, 1.0)
	_bar.value = ratio * 100.0
	_label.text = "%d / %d" % [roundi(current), roundi(max_health)]
	_fill_style.bg_color = _color_for(ratio)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE  # перерисовать один кадр

func set_visible(value: bool) -> void:
	_root.visible = value

## Плавный градиент: зелёный → жёлтый → красный.
func _color_for(ratio: float) -> Color:
	if ratio >= 0.5:
		return COLOR_MID.lerp(COLOR_FULL, (ratio - 0.5) * 2.0)
	return COLOR_LOW.lerp(COLOR_MID, ratio * 2.0)
