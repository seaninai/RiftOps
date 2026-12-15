class_name PauseMenu
extends Control
## Code-built pause overlay. Root owns visibility and lifecycle; this node only
## renders state and asks for transitions through its three signals. Settings
## write straight into GameConfig (the single source of truth) and save once per
## change so an alt-F4 during a match never loses a tuning tweak.

signal resume_requested
signal restart_requested
signal main_menu_requested

const COL_OVERLAY := Color(0.02, 0.03, 0.05, 0.72)
const COL_PANEL := Color(0.045, 0.06, 0.085, 0.96)
const COL_BORDER := Color(0.18, 0.62, 0.66, 0.50)
const COL_CYAN := Color(0.32, 0.92, 0.90, 1.0)
const COL_CYAN_DIM := Color(0.05, 0.32, 0.34, 0.95)
const COL_TEXT := Color(0.87, 0.91, 0.94, 1.0)
const COL_MUTED := Color(0.58, 0.66, 0.72, 1.0)
const COL_BTN_BG := Color(0.09, 0.11, 0.145, 0.92)
const COL_BTN_HOVER := Color(0.14, 0.18, 0.23, 1.0)
const PANEL_WIDTH := 380

var _panel: PanelContainer
var _title: Label
var _status: Label
var _settings_button: Button
var _settings_box: VBoxContainer
var _btn_resume: Button
var _btn_restart: Button
var _btn_menu: Button


func _ready() -> void:
	# The tree is paused while this screen is up, so it must ignore the pause.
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
	if _btn_resume != null and _btn_resume.is_inside_tree():
		_btn_resume.grab_focus()


func close() -> void:
	visible = false


func set_status(text: String) -> void:
	if _status == null:
		return
	_status.text = text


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

	_panel = PanelContainer.new()
	_panel.name = "Panel"
	_panel.add_theme_stylebox_override("panel", _panel_style())
	center.add_child(_panel)

	var pad := MarginContainer.new()
	pad.name = "Pad"
	pad.add_theme_constant_override("margin_left", 28)
	pad.add_theme_constant_override("margin_right", 28)
	pad.add_theme_constant_override("margin_top", 24)
	pad.add_theme_constant_override("margin_bottom", 24)
	_panel.add_child(pad)

	var col := VBoxContainer.new()
	col.name = "Column"
	col.add_theme_constant_override("separation", 12)
	pad.add_child(col)

	_title = Label.new()
	_title.name = "Title"
	_title.text = "行动暂停"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 44)
	_title.add_theme_color_override("font_color", COL_TEXT)
	col.add_child(_title)

	_status = Label.new()
	_status.name = "Status"
	_status.text = ""
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	_status.add_theme_font_size_override("font_size", 19)
	_status.add_theme_color_override("font_color", COL_MUTED)
	col.add_child(_status)

	# No HSeparator here: the default theme draws it with a raised shadow that
	# clipped into the primary button's top edge and read as overlapping text.
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	col.add_child(spacer)

	_btn_resume = _make_button("继续行动", true)
	_btn_resume.pressed.connect(_on_resume_pressed)
	col.add_child(_btn_resume)

	_btn_restart = _make_button("重新开始", false)
	_btn_restart.pressed.connect(_on_restart_pressed)
	col.add_child(_btn_restart)

	_btn_menu = _make_button("返回大厅", false)
	_btn_menu.pressed.connect(_on_main_menu_pressed)
	col.add_child(_btn_menu)

	_settings_button = _make_button("设置", false)
	_settings_button.pressed.connect(_on_settings_pressed)
	col.add_child(_settings_button)

	_settings_box = VBoxContainer.new()
	_settings_box.name = "Settings"
	_settings_box.add_theme_constant_override("separation", 10)
	_settings_box.visible = false
	col.add_child(_settings_box)

	_add_setting("灵敏度", 0.2, 3.0, 0.05, 2, GameConfig.sensitivity, _on_sensitivity_changed)
	_add_setting("瞄准灵敏度", 0.3, 1.2, 0.01, 2, GameConfig.ads_sensitivity, _on_ads_sensitivity_changed)
	_add_setting("视场 FOV", 70.0, 110.0, 1.0, 0, GameConfig.fov, _on_fov_changed)
	_add_setting("镜头晃动", 0.0, 1.0, 0.01, 2, GameConfig.shake_strength, _on_shake_strength_changed)


func _add_setting(
	title: String,
	min_value: float,
	max_value: float,
	step: float,
	decimals: int,
	start: float,
	apply: Callable
) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var name_label := Label.new()
	name_label.text = title
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.add_theme_color_override("font_color", COL_MUTED)
	row.add_child(name_label)

	var value_label := Label.new()
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.custom_minimum_size = Vector2(70, 0)
	value_label.text = _format_value(start, decimals)
	value_label.add_theme_font_size_override("font_size", 16)
	value_label.add_theme_color_override("font_color", COL_CYAN)
	row.add_child(value_label)
	_settings_box.add_child(row)

	var slider := HSlider.new()
	slider.name = "Slider_" + title
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.value = clampf(start, min_value, max_value)
	slider.custom_minimum_size = Vector2(PANEL_WIDTH, 22)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(_on_slider_changed.bind(value_label, apply, decimals))
	_settings_box.add_child(slider)


func _format_value(value: float, decimals: int) -> String:
	if decimals <= 0:
		return "%d" % int(round(value))
	return "%.2f" % value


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


func _make_button(text: String, primary: bool) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_ALL
	btn.custom_minimum_size = Vector2(PANEL_WIDTH, 46)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var normal := _button_style(COL_CYAN_DIM if primary else COL_BTN_BG, COL_BORDER, 1)
	var hover := _button_style(COL_BTN_HOVER if not primary else Color(0.08, 0.44, 0.46, 1.0), COL_CYAN, 2)
	var focus_style := _button_style(Color(0.0, 0.0, 0.0, 0.0), COL_CYAN, 2)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", focus_style)
	btn.add_theme_font_size_override("font_size", 20)
	btn.add_theme_color_override("font_color", COL_CYAN if primary else COL_TEXT)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", COL_CYAN)

	btn.mouse_entered.connect(_play_hover)
	btn.focus_entered.connect(_play_hover)
	btn.pressed.connect(_play_click)
	return btn


# ---------------------------------------------------------------------------
# Feedback + handlers
# ---------------------------------------------------------------------------

func _play_hover() -> void:
	AudioDirector.play("ui_hover", -6.0)


func _play_click() -> void:
	AudioDirector.play("ui_click", -3.0)


func _on_slider_changed(value: float, value_label: Label, apply: Callable, decimals: int) -> void:
	value_label.text = _format_value(value, decimals)
	apply.call(value)


func _on_resume_pressed() -> void:
	resume_requested.emit()


func _on_restart_pressed() -> void:
	restart_requested.emit()


func _on_main_menu_pressed() -> void:
	main_menu_requested.emit()


func _on_settings_pressed() -> void:
	_settings_box.visible = not _settings_box.visible
	_settings_button.text = "收起设置" if _settings_box.visible else "设置"


func _on_sensitivity_changed(value: float) -> void:
	GameConfig.sensitivity = value
	GameConfig.save_settings()


func _on_ads_sensitivity_changed(value: float) -> void:
	GameConfig.ads_sensitivity = value
	GameConfig.save_settings()


func _on_fov_changed(value: float) -> void:
	GameConfig.fov = value
	GameConfig.save_settings()


func _on_shake_strength_changed(value: float) -> void:
	GameConfig.shake_strength = value
	GameConfig.save_settings()
