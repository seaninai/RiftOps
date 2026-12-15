class_name ResultsScreen
extends Control
## Code-built end-of-match summary. The director hands over a Dictionary from
## GameModeBase.build_stats(); every field is read with .get() + a default so a
## mode that grows new stats never breaks this screen.

signal replay_requested
signal main_menu_requested

const COL_OVERLAY := Color(0.02, 0.03, 0.05, 0.72)
const COL_PANEL := Color(0.045, 0.06, 0.085, 0.96)
const COL_BORDER := Color(0.18, 0.62, 0.66, 0.50)
const COL_CYAN := Color(0.32, 0.92, 0.90, 1.0)
const COL_RED := Color(0.94, 0.32, 0.34, 1.0)
const COL_CYAN_DIM := Color(0.05, 0.32, 0.34, 0.95)
const COL_TEXT := Color(0.87, 0.91, 0.94, 1.0)
const COL_MUTED := Color(0.58, 0.66, 0.72, 1.0)
const COL_BTN_BG := Color(0.09, 0.11, 0.145, 0.92)
const COL_BTN_HOVER := Color(0.14, 0.18, 0.23, 1.0)
const ROW_DELAY := 0.08
const ROW_FADE := 0.24
const PANEL_WIDTH := 420

var _title: Label
var _subtitle: Label
var _rows_box: VBoxContainer
var _btn_replay: Button
var _tween: Tween


func _ready() -> void:
	# Results can be reached while the tree is still paused by a previous state.
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	visible = false


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func open() -> void:
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _btn_replay != null and _btn_replay.is_inside_tree():
		_btn_replay.grab_focus()


func show_results(victory: bool, stats: Dictionary) -> void:
	var mode_name: String = str(stats.get("mode_name", "行动"))
	var kills: int = int(stats.get("kills", 0))
	var crits: int = int(stats.get("crits", 0))
	var accuracy: float = float(stats.get("accuracy", 0.0))
	var score: int = int(stats.get("score", 0))
	var time_spent: float = float(stats.get("time", 0.0))
	var wave: int = int(stats.get("wave", 0))
	var best_streak: int = int(stats.get("best_streak", 0))

	_title.text = "任务完成" if victory else "行动失败"
	_title.add_theme_color_override("font_color", COL_CYAN if victory else COL_RED)
	_subtitle.text = mode_name
	_subtitle.add_theme_color_override("font_color", COL_CYAN if victory else COL_MUTED)

	_clear_rows()
	_add_row("击毁", "%d" % kills, false)
	_add_row("爆头", "%d" % crits, false)
	_add_row("命中率", "%.1f%%" % (clampf(accuracy, 0.0, 1.0) * 100.0), false)
	if wave > 0:
		_add_row("波次", "%d" % wave, false)
	if best_streak > 0:
		_add_row("最高连杀", "%d" % best_streak, false)
	_add_row("得分", _format_score(score), true)
	_add_row("用时", _format_time(time_spent), false)

	_play_reveal()


# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------

func _build() -> void:
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = COL_OVERLAY
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.name = "Center"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(panel)

	var pad := MarginContainer.new()
	pad.name = "Pad"
	pad.add_theme_constant_override("margin_left", 32)
	pad.add_theme_constant_override("margin_right", 32)
	pad.add_theme_constant_override("margin_top", 26)
	pad.add_theme_constant_override("margin_bottom", 26)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.name = "Column"
	col.add_theme_constant_override("separation", 10)
	pad.add_child(col)

	_title = Label.new()
	_title.name = "Title"
	_title.text = "任务完成"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 46)
	_title.add_theme_color_override("font_color", COL_CYAN)
	col.add_child(_title)

	_subtitle = Label.new()
	_subtitle.name = "Subtitle"
	_subtitle.text = ""
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.add_theme_font_size_override("font_size", 20)
	_subtitle.add_theme_color_override("font_color", COL_MUTED)
	col.add_child(_subtitle)

	var sep := HSeparator.new()
	sep.name = "Separator"
	col.add_child(sep)

	_rows_box = VBoxContainer.new()
	_rows_box.name = "Rows"
	_rows_box.add_theme_constant_override("separation", 6)
	_rows_box.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	col.add_child(_rows_box)

	var gap := Control.new()
	gap.name = "Gap"
	gap.custom_minimum_size = Vector2(0, 8)
	col.add_child(gap)

	_btn_replay = _make_button("再来一局", true)
	_btn_replay.pressed.connect(_on_replay_pressed)
	col.add_child(_btn_replay)

	var btn_menu := _make_button("返回大厅", false)
	btn_menu.pressed.connect(_on_main_menu_pressed)
	col.add_child(btn_menu)


func _make_button(text: String, primary: bool) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_ALL
	btn.custom_minimum_size = Vector2(PANEL_WIDTH, 46)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	btn.add_theme_stylebox_override("normal", _button_style(COL_CYAN_DIM if primary else COL_BTN_BG, COL_BORDER, 1))
	btn.add_theme_stylebox_override("hover", _button_style(Color(0.08, 0.44, 0.46, 1.0) if primary else COL_BTN_HOVER, COL_CYAN, 2))
	btn.add_theme_stylebox_override("pressed", _button_style(Color(0.08, 0.44, 0.46, 1.0) if primary else COL_BTN_HOVER, COL_CYAN, 2))
	btn.add_theme_stylebox_override("focus", _button_style(Color(0.0, 0.0, 0.0, 0.0), COL_CYAN, 2))
	btn.add_theme_font_size_override("font_size", 20)
	btn.add_theme_color_override("font_color", COL_CYAN if primary else COL_TEXT)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", COL_CYAN)

	btn.mouse_entered.connect(_play_hover)
	btn.focus_entered.connect(_play_hover)
	btn.pressed.connect(_play_click)
	return btn


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = COL_PANEL
	style.border_color = COL_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	return style


func _button_style(bg: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(6)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	return style


func _add_row(label_text: String, value_text: String, emphasize: bool) -> void:
	var row := HBoxContainer.new()
	row.name = "Row_" + label_text
	row.add_theme_constant_override("separation", 12)
	row.modulate = Color(1.0, 1.0, 1.0, 0.0)

	var name_label := Label.new()
	name_label.text = label_text
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 19)
	name_label.add_theme_color_override("font_color", COL_MUTED)
	row.add_child(name_label)

	var value_label := Label.new()
	value_label.text = value_text
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.custom_minimum_size = Vector2(120, 0)
	value_label.add_theme_font_size_override("font_size", 22 if emphasize else 19)
	value_label.add_theme_color_override("font_color", COL_CYAN if emphasize else COL_TEXT)
	row.add_child(value_label)

	_rows_box.add_child(row)


func _clear_rows() -> void:
	for child: Node in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()


func _play_reveal() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_title.modulate = Color(1.0, 1.0, 1.0, 1.0)
	_tween = create_tween()
	_tween.set_parallel(true)
	_title.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_tween.tween_property(_title, "modulate:a", 1.0, ROW_FADE)
	var index := 0
	for child: Node in _rows_box.get_children():
		var row := child as Control
		if row == null:
			continue
		_tween.tween_property(row, "modulate:a", 1.0, ROW_FADE).set_delay(ROW_DELAY * float(index + 1))
		index += 1


func _format_score(score: int) -> String:
	# 12500 -> "12,500"; keeps big scores readable without a locale dependency.
	var digits := str(absi(score))
	var grouped := ""
	while digits.length() > 3:
		grouped = "," + digits.substr(digits.length() - 3, 3) + grouped
		digits = digits.substr(0, digits.length() - 3)
	grouped = digits + grouped
	return ("-" + grouped) if score < 0 else grouped


func _format_time(seconds: float) -> String:
	var total := int(maxf(seconds, 0.0))
	var minutes := total / 60
	var secs := total % 60
	return "%02d:%02d" % [minutes, secs]


# ---------------------------------------------------------------------------
# Feedback + handlers
# ---------------------------------------------------------------------------

func _play_hover() -> void:
	AudioDirector.play("ui_hover", -6.0)


func _play_click() -> void:
	AudioDirector.play("ui_click", -3.0)


func _on_replay_pressed() -> void:
	replay_requested.emit()


func _on_main_menu_pressed() -> void:
	main_menu_requested.emit()
