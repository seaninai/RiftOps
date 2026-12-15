class_name MainMenu
extends Control
## Main menu. Built entirely in code so there is no .tscn to keep in sync with
## the mode list, weapon list or settings keys.
##
## Layout: a wide left column with the title and mode cards, a right column with
## the loadout picker, and a bottom action bar. The 3D arena keeps orbiting
## behind it (GameDirector drives that), so the menu never shows a black screen.

signal start_match(mode_id: int, weapon_id: int)
signal quit_requested

const COL_BG := Color(0.020, 0.031, 0.047, 0.86)
const COL_PANEL := Color(0.043, 0.063, 0.086, 0.94)
const COL_LINE := Color(0.20, 0.31, 0.40, 0.85)
const COL_CYAN := Color(0.28, 0.90, 1.0)
const COL_ORANGE := Color(1.0, 0.58, 0.16)
const COL_TEXT := Color(0.90, 0.95, 1.0)
const COL_DIM := Color(0.58, 0.68, 0.78)

const MODES := [
	{"name": "限时歼灭", "en": "ELIMINATION", "desc": "在 120 秒内击毁 22 台机甲。\n越快的连续击杀越值钱，生命值在脱离交火后自动恢复。", "goal": "目标 · 22 击毁 / 120 秒"},
	{"name": "轮换占点", "en": "ZONE CONTROL", "desc": "进入青色信标并累计坚守 42 秒。\n据点每 22 秒轮换一次，离开据点进度不再增长。", "goal": "目标 · 累计坚守 42 秒 / 170 秒"},
	{"name": "波次生存", "en": "SURVIVAL", "desc": "抵御五波机甲，共 45 台。\n每波结束自动补满生命与弹药，越往后重装机越多。", "goal": "目标 · 存活 5 波"},
	{"name": "靶场训练", "en": "TRAINING", "desc": "没有倒计时的自由练习场。\n用来调灵敏度、练压枪、熟悉三种装备的手感。", "goal": "目标 · 自由练习"},
]

const DIFFICULTIES := ["新兵", "老兵", "精英"]

var mode_index := 0
var weapon_index := 0
var difficulty := 1

var _mode_cards: Array[Button] = []
var _weapon_cards: Array[Button] = []
var _diff_buttons: Array[Button] = []
var _lbl_mode_desc: Label
var _lbl_mode_goal: Label
var _lbl_loadout_desc: Label
var _lbl_loadout_name: Label
var _settings_layer: Control
var _settings_box: VBoxContainer
var _lbl_settings_open: bool = false


func _ready() -> void:
	# The menu must keep running while the tree is paused (the pause menu can
	# bounce back here without the game resuming first).
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	refresh_values()


func open() -> void:
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	refresh_values()


func close() -> void:
	if _settings_layer:
		_settings_layer.visible = false
		_lbl_settings_open = false
	visible = false


func refresh_values() -> void:
	mode_index = clampi(GameConfig.last_mode, 0, MODES.size() - 1)
	weapon_index = clampi(GameConfig.last_loadout, 0, WeaponData.COUNT - 1)
	difficulty = clampi(GameConfig.difficulty, 0, 2)
	_sync_cards()
	_sync_settings()


# ----------------------------------------------------------------------------
# Construction
# ----------------------------------------------------------------------------

func _build() -> void:
	# set_anchors_PRESET alone keeps zero offsets, so under a plain Node parent the
	# control ends up 0x0 and the whole menu is invisible. 
	# set_anchors_and_offsets_preset is what actually fills the viewport.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	# Backdrop: a vertical gradient over the live 3D view. Two ColorRects
	# stacked with different alpha give the vignette without a shader.
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = COL_BG
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)

	var accent_strip := ColorRect.new()
	accent_strip.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	accent_strip.color = COL_ORANGE
	accent_strip.custom_minimum_size = Vector2(3, 0)
	accent_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(accent_strip)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 68)
	margin.add_theme_constant_override("margin_right", 68)
	margin.add_theme_constant_override("margin_top", 52)
	margin.add_theme_constant_override("margin_bottom", 40)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 20)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(col)

	_build_header(col)
	_build_body(col)
	_build_footer(col)
	_build_settings_layer()


func _build_header(parent: Node) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(h)

	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", -4)
	titles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(titles)

	var t := Label.new()
	t.text = "RIFT OPS"
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ls := LabelSettings.new()
	ls.font_size = 66
	ls.font_color = COL_TEXT
	ls.outline_size = 12
	ls.outline_color = Color(0.02, 0.04, 0.07, 0.9)
	t.label_settings = ls
	titles.add_child(t)

	var sub := Label.new()
	sub.text = "裂隙行动   ·   KESTREL-9 极地研究站"
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ls2 := LabelSettings.new()
	ls2.font_size = 17
	ls2.font_color = COL_CYAN
	sub.label_settings = ls2
	titles.add_child(sub)

	var filler := Control.new()
	filler.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filler.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(filler)

	var tag := Label.new()
	tag.text = "GODOT 4.8  ·  v1.1.0"
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ls3 := LabelSettings.new()
	ls3.font_size = 12
	ls3.font_color = COL_DIM
	tag.label_settings = ls3
	h.add_child(tag)

	# Hairline rule under the header.
	var rule := ColorRect.new()
	rule.color = COL_LINE
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rule)


func _build_body(parent: Node) -> void:
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 34)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(body)

	# --- Left: mode cards ------------------------------------------------
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 10)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(left)

	_hint(left, "选择模式  ·  MODE")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(grid)

	for i in MODES.size():
		var m: Dictionary = MODES[i]
		var b := _card_button(grid, String(m["name"]), String(m["en"]))
		b.custom_minimum_size = Vector2(196, 88)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = String(m["desc"])
		var idx := i
		b.pressed.connect(func() -> void: _select_mode(idx))
		_mode_cards.append(b)

	var desc_panel := _panel(left)
	desc_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 8)
	dv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	desc_panel.add_child(dv)
	_lbl_mode_goal = _text(dv, "", 14, COL_ORANGE)
	_lbl_mode_desc = _text(dv, "", 14, COL_DIM)
	_lbl_mode_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# --- Right: loadout + difficulty -------------------------------------
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(360, 0)
	right.add_theme_constant_override("separation", 10)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(right)

	_hint(right, "初始装备  ·  LOADOUT")
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(lv)

	for i in WeaponData.COUNT:
		var d := WeaponData.get_def(i)
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 52)
		b.text = "%d   %s   ·   %s" % [i + 1, String(d["short"]), String(d["role"])]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 15)
		b.add_theme_color_override("font_color", COL_DIM)
		b.add_theme_color_override("font_hover_color", COL_TEXT)
		b.add_theme_color_override("font_pressed_color", COL_CYAN)
		b.mouse_filter = Control.MOUSE_FILTER_STOP
		b.focus_mode = Control.FOCUS_ALL
		b.add_theme_stylebox_override("normal", _style(COL_PANEL, COL_LINE, 1, 6))
		b.add_theme_stylebox_override("hover", _style(COL_PANEL.lightened(0.08), COL_CYAN, 1, 6))
		b.add_theme_stylebox_override("pressed", _style(COL_PANEL.lightened(0.12), COL_CYAN, 2, 6))
		b.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), COL_CYAN, 1, 6))
		var idx := i
		b.pressed.connect(func() -> void: _select_weapon(idx))
		b.mouse_entered.connect(func() -> void: AudioDirector.play("ui_hover", -8.0))
		b.focus_entered.connect(func() -> void: AudioDirector.play("ui_hover", -8.0))
		lv.add_child(b)
		_weapon_cards.append(b)

	var lp := _panel(right)
	var lpv := VBoxContainer.new()
	lpv.add_theme_constant_override("separation", 6)
	lpv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lp.add_child(lpv)
	_lbl_loadout_name = _text(lpv, "", 15, COL_TEXT)
	_lbl_loadout_desc = _text(lpv, "", 13, COL_DIM)
	_lbl_loadout_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_hint(right, "难度  ·  DIFFICULTY")
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 6)
	drow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(drow)
	for i in 3:
		var b := Button.new()
		b.text = DIFFICULTIES[i]
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		b.add_theme_stylebox_override("normal", _style(COL_PANEL, COL_LINE, 1, 5))
		b.add_theme_stylebox_override("hover", _style(COL_PANEL.lightened(0.08), COL_CYAN, 1, 5))
		b.add_theme_stylebox_override("pressed", _style(COL_PANEL.lightened(0.12), COL_CYAN, 2, 5))
		b.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), COL_CYAN, 1, 5))
		b.add_theme_color_override("font_color", COL_DIM)
		b.add_theme_color_override("font_hover_color", COL_TEXT)
		var idx := i
		b.pressed.connect(func() -> void: _select_difficulty(idx))
		b.mouse_entered.connect(func() -> void: AudioDirector.play("ui_hover", -8.0))
		drow.add_child(b)
		_diff_buttons.append(b)


func _build_footer(parent: Node) -> void:
	var rule := ColorRect.new()
	rule.color = COL_LINE
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rule)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)

	var go := Button.new()
	go.text = "开始行动   ❯❯"
	go.custom_minimum_size = Vector2(280, 54)
	go.add_theme_font_size_override("font_size", 22)
	go.add_theme_stylebox_override("normal", _style(COL_ORANGE.darkened(0.42), COL_ORANGE, 2, 6))
	go.add_theme_stylebox_override("hover", _style(COL_ORANGE.darkened(0.22), COL_ORANGE, 2, 6))
	go.add_theme_stylebox_override("pressed", _style(COL_ORANGE.darkened(0.55), COL_ORANGE, 3, 6))
	go.add_theme_stylebox_override("focus", _style(COL_ORANGE.darkened(0.30), COL_CYAN, 2, 6))
	go.add_theme_color_override("font_color", Color(1, 0.96, 0.90))
	go.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	go.pressed.connect(_on_start)
	go.mouse_entered.connect(func() -> void: AudioDirector.play("ui_hover", -6.0))
	row.add_child(go)

	var settings := Button.new()
	settings.text = "设置"
	settings.custom_minimum_size = Vector2(132, 54)
	settings.add_theme_font_size_override("font_size", 16)
	settings.add_theme_stylebox_override("normal", _style(COL_PANEL, COL_LINE, 1, 6))
	settings.add_theme_stylebox_override("hover", _style(COL_PANEL.lightened(0.08), COL_CYAN, 1, 6))
	settings.add_theme_stylebox_override("pressed", _style(COL_PANEL.lightened(0.12), COL_CYAN, 2, 6))
	settings.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), COL_CYAN, 1, 6))
	settings.add_theme_color_override("font_color", COL_DIM)
	settings.add_theme_color_override("font_hover_color", COL_TEXT)
	settings.pressed.connect(_toggle_settings)
	settings.mouse_entered.connect(func() -> void: AudioDirector.play("ui_hover", -8.0))
	row.add_child(settings)

	var quit := Button.new()
	quit.text = "退出"
	quit.custom_minimum_size = Vector2(96, 54)
	quit.add_theme_font_size_override("font_size", 16)
	quit.add_theme_stylebox_override("normal", _style(COL_PANEL, COL_LINE, 1, 6))
	quit.add_theme_stylebox_override("hover", _style(COL_PANEL.lightened(0.08), Color(1, 0.4, 0.3), 1, 6))
	quit.add_theme_stylebox_override("pressed", _style(COL_PANEL.lightened(0.12), Color(1, 0.4, 0.3), 2, 6))
	quit.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), COL_CYAN, 1, 6))
	quit.add_theme_color_override("font_color", COL_DIM)
	quit.add_theme_color_override("font_hover_color", Color(1, 0.72, 0.66))
	quit.pressed.connect(func() -> void:
		AudioDirector.play("ui_click", -3.0)
		quit_requested.emit()
	)
	quit.mouse_entered.connect(func() -> void: AudioDirector.play("ui_hover", -8.0))
	row.add_child(quit)

	var filler := Control.new()
	filler.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filler.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(filler)

	var help := Label.new()
	help.text = "WASD 移动 · Shift 冲刺 · 空格跳跃 · C 滑铲/蹲 · 左键开火 · 右键瞄准\nR 换弹 · 1-3/滚轮切换 · Q 震荡波 · V 恢复平视 · Esc 暂停"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ls := LabelSettings.new()
	ls.font_size = 12
	ls.font_color = COL_DIM
	help.label_settings = ls
	row.add_child(help)


# ----------------------------------------------------------------------------
# Settings overlay
# ----------------------------------------------------------------------------

func _build_settings_layer() -> void:
	_settings_layer = Control.new()
	_settings_layer.name = "SettingsLayer"
	_settings_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_layer.visible = false
	add_child(_settings_layer)

	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.01, 0.02, 0.03, 0.72)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_settings_layer.add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_settings_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(620, 0)
	panel.add_theme_stylebox_override("panel", _style(Color(0.04, 0.06, 0.085, 0.98), COL_LINE, 1, 8))
	center.add_child(panel)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 28)
	pad.add_theme_constant_override("margin_right", 28)
	pad.add_theme_constant_override("margin_top", 22)
	pad.add_theme_constant_override("margin_bottom", 22)
	panel.add_child(pad)

	_settings_box = VBoxContainer.new()
	_settings_box.add_theme_constant_override("separation", 10)
	pad.add_child(_settings_box)

	_text(_settings_box, "设置  ·  SETTINGS", 22, COL_TEXT)

	_slider_row("鼠标灵敏度", 0.2, 3.0, 0.05, GameConfig.sensitivity,
		func(v: float) -> void: GameConfig.sensitivity = v)
	_slider_row("瞄准灵敏度", 0.3, 1.2, 0.02, GameConfig.ads_sensitivity,
		func(v: float) -> void: GameConfig.ads_sensitivity = v)
	_slider_row("视野 FOV", 70.0, 110.0, 1.0, GameConfig.fov,
		func(v: float) -> void: GameConfig.fov = v)
	_slider_row("镜头晃动", 0.0, 1.0, 0.05, GameConfig.shake_strength,
		func(v: float) -> void: GameConfig.shake_strength = v)
	_slider_row("视角摇晃", 0.0, 1.0, 0.05, GameConfig.view_bob_strength,
		func(v: float) -> void: GameConfig.view_bob_strength = v)

	_hint(_settings_box, "画质预设")
	var qrow := HBoxContainer.new()
	qrow.add_theme_constant_override("separation", 6)
	_settings_box.add_child(qrow)
	for i in 4:
		var b := Button.new()
		b.text = ["低", "中", "高", "极高"][i]
		b.custom_minimum_size = Vector2(0, 38)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		b.add_theme_stylebox_override("normal", _style(COL_PANEL, COL_LINE, 1, 5))
		b.add_theme_stylebox_override("hover", _style(COL_PANEL.lightened(0.08), COL_CYAN, 1, 5))
		b.add_theme_stylebox_override("pressed", _style(COL_PANEL.lightened(0.12), COL_CYAN, 2, 5))
		b.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), COL_CYAN, 1, 5))
		b.add_theme_color_override("font_color", COL_DIM)
		b.add_theme_color_override("font_hover_color", COL_TEXT)
		var idx := i
		b.pressed.connect(func() -> void:
			AudioDirector.play("ui_click", -4.0)
			GameConfig.quality = idx
			GameConfig.apply_display()
			GameConfig.save_settings()
		)
		qrow.add_child(b)

	_hint(_settings_box, "帧率与同步")
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 6)
	_settings_box.add_child(frow)
	_toggle(frow, "垂直同步", GameConfig.vsync,
		func(v: bool) -> void:
			GameConfig.vsync = v
			GameConfig.apply_display())
	for cap: int in [0, 60, 120, 144, 240]:
		var label := "无限制" if cap == 0 else str(cap)
		var b := Button.new()
		b.text = label
		b.custom_minimum_size = Vector2(0, 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 12)
		b.add_theme_stylebox_override("normal", _style(COL_PANEL, COL_LINE, 1, 4))
		b.add_theme_stylebox_override("hover", _style(COL_PANEL.lightened(0.08), COL_CYAN, 1, 4))
		b.add_theme_stylebox_override("pressed", _style(COL_PANEL.lightened(0.12), COL_CYAN, 1, 4))
		b.add_theme_color_override("font_color", COL_DIM)
		b.add_theme_color_override("font_hover_color", COL_TEXT)
		var c: int = cap
		b.pressed.connect(func() -> void:
			AudioDirector.play("ui_click", -4.0)
			GameConfig.fps_cap = c
			GameConfig.apply_display()
			GameConfig.save_settings()
		)
		frow.add_child(b)

	_hint(_settings_box, "音频")
	_slider_row("主音量", 0.0, 1.0, 0.05, GameConfig.master_volume,
		func(v: float) -> void:
			GameConfig.master_volume = v
			AudioDirector.apply_volumes())
	_slider_row("音效音量", 0.0, 1.0, 0.05, GameConfig.sfx_volume,
		func(v: float) -> void:
			GameConfig.sfx_volume = v
			AudioDirector.apply_volumes())

	forget_hint_compat()

	var close := Button.new()
	close.text = "完成"
	close.custom_minimum_size = Vector2(0, 46)
	close.add_theme_font_size_override("font_size", 17)
	close.add_theme_stylebox_override("normal", _style(COL_CYAN.darkened(0.62), COL_CYAN, 2, 5))
	close.add_theme_stylebox_override("hover", _style(COL_CYAN.darkened(0.45), COL_CYAN, 2, 5))
	close.add_theme_stylebox_override("pressed", _style(COL_CYAN.darkened(0.72), COL_CYAN, 3, 5))
	close.add_theme_color_override("font_color", COL_TEXT)
	close.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	close.pressed.connect(func() -> void:
		AudioDirector.play("ui_click", -3.0)
		GameConfig.save_settings()
		_toggle_settings()
	)
	_settings_box.add_child(close)


func forget_hint_compat() -> void:
	# Spacer so the "完成" button is never flush against the last slider.
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 4)
	_settings_box.add_child(spacer)


func _slider_row(label_text: String, min_v: float, max_v: float, step: float, initial: float, on_change: Callable) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	_settings_box.add_child(row)
	var head := HBoxContainer.new()
	row.add_child(head)
	var l := _text(head, label_text, 13, COL_DIM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := Label.new()
	v.text = _fmt(initial)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var vls := LabelSettings.new()
	vls.font_size = 13
	vls.font_color = COL_TEXT
	v.label_settings = vls
	head.add_child(v)

	var s := HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.value = initial
	s.custom_minimum_size = Vector2(0, 20)
	s.value_changed.connect(func(val: float) -> void:
		v.text = _fmt(val)
		on_change.call(val)
		GameConfig.save_settings()
	)
	row.add_child(s)


func _toggle(parent: Node, label_text: String, initial: bool, on_change: Callable) -> void:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = initial
	b.text = "%s  ·  %s" % [label_text, "开" if initial else "关"]
	b.custom_minimum_size = Vector2(0, 34)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_stylebox_override("normal", _style(COL_PANEL, COL_LINE, 1, 4))
	b.add_theme_stylebox_override("hover", _style(COL_PANEL.lightened(0.08), COL_CYAN, 1, 4))
	b.add_theme_stylebox_override("pressed", _style(COL_PANEL.lightened(0.14), COL_CYAN, 2, 4))
	b.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), COL_CYAN, 1, 4))
	b.add_theme_color_override("font_color", COL_DIM)
	b.add_theme_color_override("font_hover_color", COL_TEXT)
	b.toggled.connect(func(on: bool) -> void:
		b.text = "%s  ·  %s" % [label_text, "开" if on else "关"]
		on_change.call(on)
		GameConfig.save_settings()
	)
	parent.add_child(b)


func _fmt(v: float) -> String:
	if absf(v - roundf(v)) < 0.001:
		return str(int(roundf(v)))
	return "%.2f" % v


# ----------------------------------------------------------------------------
# Widget helpers
# ----------------------------------------------------------------------------

func _style(bg: Color, border: Color, border_w: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


func _panel(parent: Node) -> MarginContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _style(COL_PANEL, COL_LINE, 1, 6))
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 14)
	m.add_theme_constant_override("margin_right", 14)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(m)
	parent.add_child(p)
	return m


func _text(parent: Node, txt: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ls := LabelSettings.new()
	ls.font_size = size
	ls.font_color = color
	ls.line_spacing = 4
	l.label_settings = ls
	parent.add_child(l)
	return l


func _hint(parent: Node, txt: String) -> Label:
	return _text(parent, txt, 12, Color(0.42, 0.56, 0.68))


func _card_button(parent: Node, title: String, subtitle: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(190, 84)
	b.add_theme_font_size_override("font_size", 15)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_stylebox_override("normal", _style(COL_PANEL, COL_LINE, 1, 6))
	b.add_theme_stylebox_override("hover", _style(COL_PANEL.lightened(0.07), COL_CYAN, 1, 6))
	b.add_theme_stylebox_override("pressed", _style(COL_PANEL.lightened(0.12), COL_CYAN, 2, 6))
	b.add_theme_stylebox_override("focus", _style(Color(0, 0, 0, 0), COL_CYAN, 1, 6))
	b.add_theme_color_override("font_color", COL_TEXT)
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_color_override("font_pressed_color", COL_CYAN)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.focus_mode = Control.FOCUS_ALL
	parent.add_child(b)

	# Two-line content via two Labels, because Button text is single-style.
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 16)
	pad.add_theme_constant_override("margin_top", 10)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(pad)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 2)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(inner)
	var t := Label.new()
	t.text = title
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ts := LabelSettings.new()
	ts.font_size = 22
	ts.font_color = COL_TEXT
	t.label_settings = ts
	inner.add_child(t)
	var s := Label.new()
	s.text = subtitle
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ss := LabelSettings.new()
	ss.font_size = 11
	ss.font_color = Color(0.45, 0.60, 0.72)
	s.label_settings = ss
	inner.add_child(s)
	b.add_child(v)

	b.mouse_entered.connect(func() -> void: AudioDirector.play("ui_hover", -8.0))
	b.focus_entered.connect(func() -> void: AudioDirector.play("ui_hover", -8.0))
	return b


# ----------------------------------------------------------------------------
# Selection
# ----------------------------------------------------------------------------

func _select_mode(i: int) -> void:
	mode_index = i
	AudioDirector.play("ui_click", -3.0)
	_sync_cards()
	GameConfig.last_mode = i
	GameConfig.save_settings()


func _select_weapon(i: int) -> void:
	weapon_index = i
	AudioDirector.play("ui_click", -3.0)
	_sync_cards()
	GameConfig.last_loadout = i
	GameConfig.save_settings()


func _select_difficulty(i: int) -> void:
	difficulty = i
	AudioDirector.play("ui_click", -3.0)
	_sync_cards()
	GameConfig.difficulty = i
	GameConfig.save_settings()


func _sync_cards() -> void:
	for i in _mode_cards.size():
		var on := i == mode_index
		var b := _mode_cards[i]
		b.add_theme_stylebox_override("normal", _style(COL_PANEL.lightened(0.12) if on else COL_PANEL, COL_ORANGE if on else COL_LINE, 2 if on else 1, 6))
		b.add_theme_stylebox_override("hover", _style(COL_PANEL.lightened(0.14), COL_ORANGE if on else COL_CYAN, 2 if on else 1, 6))
		if on:
			b.scale = Vector2(1.015, 1.015)
		else:
			b.scale = Vector2.ONE

	var m: Dictionary = MODES[clampi(mode_index, 0, MODES.size() - 1)]
	if _lbl_mode_desc:
		_lbl_mode_desc.text = String(m["desc"])
	if _lbl_mode_goal:
		_lbl_mode_goal.text = String(m["goal"])

	for i in _weapon_cards.size():
		var on := i == weapon_index
		var b := _weapon_cards[i]
		b.add_theme_stylebox_override("normal", _style(COL_PANEL.lightened(0.12) if on else COL_PANEL, COL_CYAN if on else COL_LINE, 2 if on else 1, 6))
		b.add_theme_color_override("font_color", COL_CYAN if on else COL_DIM)

	for i in _diff_buttons.size():
		var on := i == difficulty
		var b := _diff_buttons[i]
		b.add_theme_stylebox_override("normal", _style(COL_PANEL.lightened(0.12) if on else COL_PANEL, COL_CYAN if on else COL_LINE, 2 if on else 1, 5))
		b.add_theme_color_override("font_color", COL_TEXT if on else COL_DIM)

	var d := WeaponData.get_def(clampi(weapon_index, 0, WeaponData.COUNT - 1))
	if _lbl_loadout_name:
		_lbl_loadout_name.text = "%s   ·   %s" % [String(d["name"]), String(d["role"])]
	if _lbl_loadout_desc:
		_lbl_loadout_desc.text = String(d["desc"])


func _toggle_settings() -> void:
	_lbl_settings_open = not _lbl_settings_open
	_settings_layer.visible = _lbl_settings_open
	if _lbl_settings_open:
		AudioDirector.play("ui_click", -3.0)
		_sync_settings()
	else:
		GameConfig.save_settings()


func _sync_settings() -> void:
	# The sliders are created with live values, so this only needs to refresh
	# the quality buttons' text state on reopen.
	if _settings_box == null or not _lbl_settings_open:
		return


func _on_start() -> void:
	AudioDirector.play("ui_click", -1.0)
	GameConfig.last_mode = mode_index
	GameConfig.last_loadout = weapon_index
	GameConfig.difficulty = difficulty
	GameConfig.save_settings()
	close()
	start_match.emit(mode_index, weapon_index)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k == KEY_ENTER or k == KEY_KP_ENTER:
			if not _lbl_settings_open:
				_on_start()
				get_viewport().set_input_as_handled()
		elif k == KEY_ESCAPE and _lbl_settings_open:
			_toggle_settings()
			get_viewport().set_input_as_handled()
