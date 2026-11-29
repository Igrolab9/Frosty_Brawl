class_name VictoryScreen
extends CanvasLayer
## SRP: только показывает итоги боя и две кнопки.
## Про Match/сеть не знает: данные через show_results(), наружу — сигналы (DIP).

signal restart_requested
signal menu_requested

const COLUMNS := ["Боец", "Броски", "Попадания", "Точность"]

var _stats: BattleStatsComponent
var _winner_key: StringName = &""
var _local_key: StringName = &""

var _title: Label
var _grid: GridContainer
var _restart_button: Button
var _restart_hint: Label

func _ready() -> void:
	layer = 20 # выше Scoreboard (10)
	process_mode = Node.PROCESS_MODE_ALWAYS # кнопки живут на паузе
	_build_ui()

func show_results(stats: BattleStatsComponent, winner_key: StringName,
		local_key: StringName, can_restart: bool) -> void:
	if _stats != null and _stats.stats_changed.is_connected(_refresh):
		_stats.stats_changed.disconnect(_refresh)
	_stats = stats
	_winner_key = winner_key
	_local_key = local_key
	if _stats != null:
		# финальный снапшот статистики может догнать экран чуть позже — перерисуем
		_stats.stats_changed.connect(_refresh)
	_restart_button.disabled = not can_restart
	_restart_hint.visible = not can_restart
	_refresh()

func _refresh() -> void:
	var entries: Dictionary = _stats.get_entries() if _stats != null else {}

	if _winner_key == &"":
		_title.text = "НИЧЬЯ"
	else:
		var w: PlayerStats = entries.get(_winner_key)
		var who := w.display_name if w != null else String(_winner_key)
		_title.text = ("ПОБЕДА: " if _winner_key == _local_key else "ПОБЕДИТЕЛЬ: ") + who

	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()

	var aligns := [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER,
		HORIZONTAL_ALIGNMENT_CENTER, HORIZONTAL_ALIGNMENT_CENTER]
	for i in COLUMNS.size():
		_grid.add_child(_make_label(COLUMNS[i], aligns[i], true))

	var keys := entries.keys()
	keys.sort_custom(func(a, b): return entries[a].hits > entries[b].hits)
	for key: StringName in keys:
		var s: PlayerStats = entries[key]
		var acc := "—" if s.throws == 0 else "%.1f%%" % s.accuracy()
		var texts := [s.display_name + (" (вы)" if key == _local_key else ""),
			str(s.throws), str(s.hits), acc]
		for i in texts.size():
			var label := _make_label(texts[i], aligns[i])
			if key == _winner_key:
				label.modulate = Color(1.0, 0.85, 0.35) # победитель — золотом
			elif key == _local_key:
				label.modulate = Color(0.55, 0.85, 1.0)
			_grid.add_child(label)

func _make_label(text: String, align: HorizontalAlignment, header: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = align
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 15 if header else 18)
	if header:
		label.modulate = Color(0.65, 0.8, 1.0)
	return label

func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP # клики не проваливаются в игру
	add_child(root)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.07, 0.12, 0.95)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	panel.add_child(vbox)

	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 28)
	_title.modulate = Color(1.0, 0.9, 0.5)
	vbox.add_child(_title)

	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 32)
	_grid.add_theme_constant_override("v_separation", 8)
	vbox.add_child(_grid)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	vbox.add_child(buttons)

	_restart_button = Button.new()
	_restart_button.text = "Реванш"
	_restart_button.custom_minimum_size = Vector2(220, 46)
	_restart_button.pressed.connect(func() -> void: restart_requested.emit())
	buttons.add_child(_restart_button)

	var menu_button := Button.new()
	menu_button.text = "В меню режимов"
	menu_button.custom_minimum_size = Vector2(220, 46)
	menu_button.pressed.connect(func() -> void: menu_requested.emit())
	buttons.add_child(menu_button)

	_restart_hint = Label.new()
	_restart_hint.text = "Реванш запускает хост — ждём…"
	_restart_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_restart_hint.modulate = Color(1, 1, 1, 0.5)
	_restart_hint.add_theme_font_size_override("font_size", 13)
	vbox.add_child(_restart_hint)
