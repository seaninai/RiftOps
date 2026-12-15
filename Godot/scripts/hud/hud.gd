class_name GameHUD
extends CanvasLayer
## In-match HUD. Split into a self-drawn layer (crosshair, damage arcs, vignette)
## and regular Control nodes for text and bars.
##
## Drawing split:
##   * `_draw()` on this CanvasLayer's own Control node covers everything that
##     needs per-frame geometry: the crosshair, hit markers, damage direction,
##     the health vignette, the reload ring. These are cheap immediate-mode
##     primitives with zero node churn.
##   * Label / ProgressBar nodes cover text, because glyph shaping per frame in
##     `_draw()` would cost more than it saves.
##
## Every value arrives through EventBus. The HUD never reads gameplay state
## directly, which is what lets the game run with the HUD hidden.

const COL_CYAN := Color(0.28, 0.90, 1.0)
const COL_ORANGE := Color(1.0, 0.62, 0.22)
const COL_CRIT := Color(1.0, 0.82, 0.24)
const COL_HEALTH := Color(0.55, 0.94, 0.74)
const COL_HEALTH_LOW := Color(1.0, 0.30, 0.24)
const COL_TEXT := Color(0.90, 0.95, 1.0)
const COL_DIM := Color(0.62, 0.70, 0.80)

## Crosshair geometry is authored against this reference height and then scaled,
## so the reticle keeps its proportions at 1080p or 1440p.
const REF_HEIGHT := 900.0

var health := 100.0
var health_max := 100.0
var mag := 32
var reserve := 320
var capacity := 32
var weapon_id := 0

var crosshair_min := 7.0
var crosshair_max := 34.0
var crosshair_spread := 9.0

var debug := false

# --- Self-drawn state --------------------------------------------------
var _drawer: Control
var _hit_marker := 0.0        # 0..1 fade
var _hit_marker_kind := 0
var _damage_dir := 0.0        # radians, screen space
var _damage_fade := 0.0
var _vignette := 0.0
var _reload_t := 0.0
var _reload_active := false
var _ability_ready := false
var _ability_ratio := 1.0
var _streak := 0
var _streak_fade := 0.0
var _muzzle_pulse := 0.0
var _spread_target := 9.0

# --- Node refs ---------------------------------------------------------
var _lbl_objective: Label
var _lbl_objective_prog: Label
var _lbl_wave: Label
var _lbl_toast: Label
var _lbl_streak: Label
var _lbl_health: Label
var _lbl_mag: Label
var _lbl_reserve: Label
var _lbl_weapon_role: Label
var _lbl_ability: Label
var _lbl_debug: Label
var _health_bar: Control
var _prog_objective: ProgressBar
var _weapon_slots: Array[Label] = []
var _crosshair_color := Color(1, 1, 1, 0.92)

var _fps_accum := 0.0
var _fps_frames := 0
var _fps := 0.0
var _frame_ms := 0.0

var director: GameDirector
var weapon: WeaponManager
var player: PlayerController
var camera: Camera3D


func _ready() -> void:
	layer = 2
	_build()
	_connect_bus()


func project_references(refs: Dictionary) -> void:
	director = refs.get("director")
	weapon = refs.get("weapon")
	player = refs.get("player")
	camera = refs.get("camera")


func _connect_bus() -> void:
	EventBus.player_health_changed.connect(_on_health)
	EventBus.ammo_changed.connect(_on_ammo)
	EventBus.weapon_switched.connect(_on_weapon)
	EventBus.weapon_hit_confirmed.connect(_on_hit)
	EventBus.weapon_fired.connect(_on_fired)
	EventBus.reload_started.connect(_on_reload_start)
	EventBus.reload_finished.connect(_on_reload_end)
	EventBus.player_damaged.connect(_on_damaged)
	EventBus.objective_changed.connect(_on_objective)
	EventBus.mode_progress.connect(_on_progress)
	EventBus.wave_changed.connect(_on_wave)
	EventBus.toast.connect(_on_toast)
	EventBus.kill_streak.connect(_on_streak)
	EventBus.ability_state.connect(_on_ability)
	EventBus.match_started.connect(func(_m: int) -> void: on_match_start())


func set_debug(v: bool) -> void:
	debug = v
	if _lbl_debug:
		_lbl_debug.visible = v


# ----------------------------------------------------------------------------
# Construction
# ----------------------------------------------------------------------------

func _build() -> void:
	_drawer = Control.new()
	_drawer.name = "Drawer"
	_drawer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_drawer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The drawer must paint before the labels so text stays legible on top.
	add_child(_drawer)
	_drawer.draw.connect(_paint)
	_drawer.call_deferred("queue_redraw")

	# Root layout container.
	var root := Control.new()
	root.name = "Layout"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# --- Top centre: objective ------------------------------------------
	var top := VBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.position = Vector2(-260, 18)
	top.custom_minimum_size = Vector2(520, 60)
	top.add_theme_constant_override("separation", 4)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)

	_lbl_objective = _label(top, "", 19, COL_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_lbl_objective_prog = _label(top, "", 13, COL_DIM, HORIZONTAL_ALIGNMENT_CENTER)

	_prog_objective = ProgressBar.new()
	_prog_objective.show_percentage = false
	_prog_objective.custom_minimum_size = Vector2(360, 4)
	_prog_objective.max_value = 1.0
	_prog_objective.value = 0.0
	_prog_objective.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.0, 0.0, 0.0, 0.35)
	bg.corner_radius_top_left = 2
	bg.corner_radius_top_right = 2
	bg.corner_radius_bottom_left = 2
	bg.corner_radius_bottom_right = 2
	_prog_objective.add_theme_stylebox_override("background", bg)
	var fill := StyleBoxFlat.new()
	fill.bg_color = COL_CYAN
	fill.corner_radius_top_left = 2
	fill.corner_radius_top_right = 2
	fill.corner_radius_bottom_left = 2
	fill.corner_radius_bottom_right = 2
	_prog_objective.add_theme_stylebox_override("fill", fill)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_prog_objective)
	top.add_child(center)

	# --- Top left: wave -------------------------------------------------
	_lbl_wave = _label(root, "", 15, COL_ORANGE, HORIZONTAL_ALIGNMENT_LEFT)
	_lbl_wave.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_lbl_wave.position = Vector2(34, 24)
	_lbl_wave.custom_minimum_size = Vector2(220, 28)

	# --- Centre: toast / streak -----------------------------------------
	_lbl_toast = _label(root, "", 22, COL_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_lbl_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_lbl_toast.offset_left = -320
	_lbl_toast.offset_right = 320
	_lbl_toast.offset_top = 104
	_lbl_toast.offset_bottom = 138
	_lbl_toast.custom_minimum_size = Vector2(640, 34)

	_lbl_streak = _label(root, "", 34, COL_CRIT, HORIZONTAL_ALIGNMENT_CENTER)
	_lbl_streak.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_lbl_streak.offset_left = -260
	_lbl_streak.offset_right = 260
	_lbl_streak.offset_top = 40
	_lbl_streak.offset_bottom = 88
	_lbl_streak.custom_minimum_size = Vector2(520, 48)

	# --- Bottom left: health --------------------------------------------
	var bl := VBoxContainer.new()
	bl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl.position = Vector2(38, -104)
	bl.custom_minimum_size = Vector2(320, 88)
	bl.add_theme_constant_override("separation", 2)
	bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bl)

	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 10)
	hrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bl.add_child(hrow)

	_lbl_health = _label(hrow, "100", 40, COL_HEALTH, HORIZONTAL_ALIGNMENT_LEFT)
	_lbl_health.custom_minimum_size = Vector2(96, 46)

	var hcol := VBoxContainer.new()
	hcol.add_theme_constant_override("separation", 3)
	hcol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hrow.add_child(hcol)

	_label(hcol, "生命 · VITALS", 11, COL_DIM, HORIZONTAL_ALIGNMENT_LEFT)
	_health_bar = Control.new()
	_health_bar.custom_minimum_size = Vector2(196, 12)
	_health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_health_bar.draw.connect(_paint_health_bar)
	hcol.add_child(_health_bar)

	_lbl_ability = _label(bl, "Q · 震荡波  就绪", 12, COL_DIM, HORIZONTAL_ALIGNMENT_LEFT)

	# --- Bottom right: ammo + weapons -----------------------------------
	var br := VBoxContainer.new()
	br.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	br.position = Vector2(-286, -104)
	br.custom_minimum_size = Vector2(250, 88)
	br.add_theme_constant_override("separation", 0)
	br.mouse_filter = Control.MOUSE_FILTER_IGNORE
	br.add_theme_constant_override("separation", 2)
	root.add_child(br)

	_lbl_weapon_role = _label(br, "自动步枪", 12, COL_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	var ammo_row := HBoxContainer.new()
	ammo_row.alignment = BoxContainer.ALIGNMENT_END
	ammo_row.add_theme_constant_override("separation", 6)
	ammo_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	br.add_child(ammo_row)

	_lbl_mag = _label(ammo_row, "32", 42, COL_TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	_lbl_mag.custom_minimum_size = Vector2(74, 48)
	_lbl_reserve = _label(ammo_row, "/ 320", 17, COL_DIM, HORIZONTAL_ALIGNMENT_LEFT)

	var slots := HBoxContainer.new()
	slots.alignment = BoxContainer.ALIGNMENT_END
	slots.add_theme_constant_override("separation", 8)
	slots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	br.add_child(slots)
	for i in WeaponData.COUNT:
		var s := _label(slots, "%d %s" % [i + 1, WeaponData.short_name(i)], 12, COL_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
		s.custom_minimum_size = Vector2(62, 18)
		_weapon_slots.append(s)

	# --- Debug -----------------------------------------------------------
	_lbl_debug = _label(root, "", 12, COL_CYAN, HORIZONTAL_ALIGNMENT_RIGHT)
	_lbl_debug.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_lbl_debug.offset_left = -260
	_lbl_debug.offset_right = -16
	_lbl_debug.offset_top = 14
	_lbl_debug.offset_bottom = 76
	_lbl_debug.custom_minimum_size = Vector2(232, 60)
	_lbl_debug.visible = false


func _label(parent: Node, text: String, size: int, color: Color, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ls := LabelSettings.new()
	ls.font_size = size
	ls.font_color = color
	# Outline keeps text readable over bright snow. Sizes scale with the font so
	# a 40px number and a 12px hint both stay crisp.
	ls.outline_size = maxi(3, int(size * 0.22))
	ls.outline_color = Color(0.02, 0.04, 0.07, 0.88)
	l.label_settings = ls
	parent.add_child(l)
	return l


# ----------------------------------------------------------------------------
# Event handlers
# ----------------------------------------------------------------------------

func _on_health(current: float, maximum: float) -> void:
	health = current
	health_max = maxf(maximum, 1.0)
	if _lbl_health:
		_lbl_health.text = str(int(ceil(health)))
		var k := clampf(health / health_max, 0.0, 1.0)
		_lbl_health.label_settings.font_color = COL_HEALTH.lerp(COL_HEALTH_LOW, 1.0 - k * 2.2 if k < 0.5 else 0.0)
		if k < 0.5:
			_lbl_health.label_settings.font_color = COL_HEALTH_LOW.lerp(COL_HEALTH, k * 2.0)
	if _health_bar:
		_health_bar.queue_redraw()
	_vignette = 1.0 if health / health_max < 0.35 else 0.0


func _on_ammo(m: int, r: int, cap: int) -> void:
	mag = m
	reserve = r
	capacity = maxi(cap, 1)
	if _lbl_mag:
		_lbl_mag.text = str(mag)
		_lbl_mag.label_settings.font_color = COL_HEALTH_LOW if mag <= capacity / 4 else COL_TEXT
	if _lbl_reserve:
		_lbl_reserve.text = "/ %d" % reserve


func _on_weapon(id: int, display_name: String) -> void:
	weapon_id = id
	var d := WeaponData.get_def(id)
	if _lbl_weapon_role:
		_lbl_weapon_role.text = "%s · %s" % [display_name, String(d["role"])]
	_crosshair_color = Color(d["hud_color"]) if d.has("hud_color") else Color(1, 1, 1, 0.92)
	crosshair_min = 5.0 if id == WeaponData.SR else (13.0 if id == WeaponData.KR else 8.0)
	crosshair_max = 30.0 if id != WeaponData.KR else 44.0
	for i in _weapon_slots.size():
		_weapon_slots[i].label_settings.font_color = COL_CYAN if i == id else COL_DIM


func _on_fired(_id: int, _muzzle: Vector3, _shots: int) -> void:
	# The crosshair blooms out on each shot; the exact spread value comes from
	# the weapon manager through set_crosshair_spread below.
	_spread_target = crosshair_max
	_muzzle_pulse = 1.0


func _on_hit(kind: int) -> void:
	if kind < 0:
		return
	_hit_marker = 1.0
	_hit_marker_kind = kind


func _on_reload_start(duration: float) -> void:
	_reload_active = true
	_reload_t = duration


func _on_reload_end() -> void:
	_reload_active = false


func _on_damaged(_amount: float, from_position: Vector3, _lethal: bool) -> void:
	# Screen-space direction: angle from +Y (up) around the view centre.
	if camera == null:
		return
	var to := from_position - camera.global_position
	var local := camera.global_transform.basis.inverse() * to
	# basis.z is forward, so the angle in the XZ plane maps to screen X/Y.
	_damage_dir = atan2(local.z, local.x)
	_damage_fade = 1.0
	_vignette = maxf(_vignette, 0.7)


func _on_objective(text: String, _progress: float) -> void:
	if _lbl_objective:
		_lbl_objective.text = text


func _on_progress(value: float, goal: float) -> void:
	if _lbl_objective_prog:
		_lbl_objective_prog.text = "%d / %d" % [int(value), int(goal)]
	if _prog_objective:
		var g := maxf(goal, 0.001)
		_prog_objective.value = clampf(value / g, 0.0, 1.0)


func _on_wave(wave: int, total: int) -> void:
	if _lbl_wave:
		_lbl_wave.text = "第 %d / %d 波" % [wave, total]


func _on_toast(text: String) -> void:
	if _lbl_toast == null:
		return
	_lbl_toast.text = text
	_lbl_toast.modulate.a = 1.0
	_lbl_toast.scale = Vector2(1.06, 1.06)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_lbl_toast, "scale", Vector2.ONE, 0.18)
	tw.tween_property(_lbl_toast, "modulate:a", 0.0, 0.55).set_delay(0.75)


func _on_streak(streak: int) -> void:
	_streak = streak
	_streak_fade = 1.0
	if _lbl_streak and streak >= 2:
		_lbl_streak.text = "× %d  连击" % streak
		_lbl_streak.modulate.a = 1.0
		_lbl_streak.scale = Vector2(1.3, 1.3)
		var tw := create_tween()
		tw.tween_property(_lbl_streak, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_lbl_streak, "modulate:a", 0.0, 0.4).set_delay(0.7)


func _on_ability(ready: bool, ratio: float) -> void:
	_ability_ready = ready
	_ability_ratio = ratio
	if _lbl_ability:
		if ready:
			_lbl_ability.text = "Q · 震荡波  就绪"
			_lbl_ability.label_settings.font_color = COL_CYAN
		else:
			_lbl_ability.text = "Q · 震荡波  充能 %d%%" % int(ratio * 100)
			_lbl_ability.label_settings.font_color = COL_DIM


func on_match_start() -> void:
	hit_marker_reset()
	_streak = 0
	# Clear every readout that belongs to a previous match. The wave counter
	# specifically stayed visible when switching from survival to another mode.
	if _lbl_wave:
		_lbl_wave.text = ""
		_lbl_wave.modulate.a = 0.0
	if _lbl_toast:
		_lbl_toast.modulate.a = 0.0
		_lbl_toast.text = ""
	if _lbl_streak:
		_lbl_streak.modulate.a = 0.0
	if _lbl_objective:
		_lbl_objective.text = ""
	if _lbl_objective_prog:
		_lbl_objective_prog.text = ""
	if _prog_objective:
		_prog_objective.value = 0.0
	_on_health(player.health if player else health_max, health_max)
	if weapon:
		_on_weapon(weapon.current_id, WeaponData.display_name(weapon.current_id))
		_on_ammo(weapon.mag[weapon.current_id], weapon.reserve[weapon.current_id],
			int(WeaponData.get_def(weapon.current_id)["mag"]))


func hit_marker_reset() -> void:
	_hit_marker = 0.0
	_damage_fade = 0.0
	_spread_target = crosshair_min


## Called by the director every frame with the weapon's live spread in radians.
func set_crosshair_spread(radians: float) -> void:
	# Convert radians to pixels using the camera's vertical FOV so the reticle
	# matches the real bullet cone — that is what makes the crosshair honest.
	var vfov := 90.0
	if camera:
		vfov = camera.fov
	var px_per_rad := REF_HEIGHT * 0.5 / maxf(tan(deg_to_rad(vfov) * 0.5), 0.01)
	_spread_target = clampf(radians * px_per_rad * 1.0, crosshair_min, crosshair_max)


# ----------------------------------------------------------------------------
# Per-frame
# ----------------------------------------------------------------------------

func _process(delta: float) -> void:
	_fps_accum += delta
	_fps_frames += 1
	_frame_ms = delta * 1000.0
	if _fps_accum >= 0.5:
		_fps = _fps_frames / _fps_accum
		_fps_accum = 0.0
		_fps_frames = 0

	# Smooth the crosshair toward its target so bloom eases rather than jitters.
	crosshair_spread = lerpf(crosshair_spread, _spread_target, 1.0 - exp(-14.0 * delta))

	if _hit_marker > 0.0:
		_hit_marker = maxf(0.0, _hit_marker - delta * 4.2)
	if _damage_fade > 0.0:
		_damage_fade = maxf(0.0, _damage_fade - delta * 1.15)
	if _reload_active and _reload_t > 0.0:
		_reload_t = maxf(0.0, _reload_t - delta)

	if weapon and weapon.is_reloading():
		_reload_active = true
		_reload_t = weapon.reload_time_left()

	if _lbl_debug and debug:
		_lbl_debug.text = "%d FPS · %.2f ms\n绘制调用 %d\n基础 %d · 图元 %d" % [
			int(_fps), _frame_ms,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		]

	if _drawer:
		_drawer.queue_redraw()
	if _health_bar:
		_health_bar.queue_redraw()


# ----------------------------------------------------------------------------
# Immediate-mode painting
# ----------------------------------------------------------------------------

func _paint() -> void:
	var d := _drawer
	var size := d.size
	var centre := size * 0.5
	_draw_vignette(d, size)
	_draw_damage_arc(d, centre)
	_draw_crosshair(d, centre)
	_draw_hit_marker(d, centre)
	_draw_reload_ring(d, centre)
	_draw_ability_ring(d, size)


func _draw_vignette(d: Control, size: Vector2) -> void:
	var ratio := health / health_max
	var target := 0.0
	if ratio < 0.40:
		target = (1.0 - ratio / 0.40) * 0.45
	var pulse := 0.86 + sin(Time.get_ticks_msec() * 0.004) * 0.14
	var a := maxf(target * pulse, _damage_fade * 0.30)
	if a <= 0.01:
		return
	# Stacked bands with a lower alpha each step: a readable gradient built from
	# four cheap rects. A single band with a hard edge reads as a UI panel
	# clamped over the screen, which is exactly how the first pass looked.
	var h := size.y
	var steps := 7
	var depth := h * 0.30
	for i in steps:
		var t := float(i) / float(steps - 1)
		var alpha := a * (1.0 - t) * (1.0 - t)
		var strip := depth / float(steps)
		d.draw_rect(Rect2(0, t * depth - strip, size.x, strip + 1.0),
			Color(0.72, 0.07, 0.04, alpha * 0.75))
		d.draw_rect(Rect2(0, h - t * depth, size.x, strip + 1.0),
			Color(0.72, 0.07, 0.04, alpha * 0.75))
		d.draw_rect(Rect2(t * depth * 0.55 - strip, 0, strip + 1.0, h),
			Color(0.72, 0.07, 0.04, alpha * 0.55))
		d.draw_rect(Rect2(size.x - t * depth * 0.55, 0, strip + 1.0, h),
			Color(0.72, 0.07, 0.04, alpha * 0.55))


func _draw_damage_arc(d: Control, centre: Vector2) -> void:
	if _damage_fade <= 0.01:
		return
	var radius := size_h() * 0.19
	var col := Color(1.0, 0.22, 0.14, _damage_fade * 0.85)
	# A 48-degree arc centred on the source's azimuth. Width scales with
	# proximity so a shotgun blast reads heavier than a sniper shot.
	d.draw_arc(centre, radius, _damage_dir - 0.42, _damage_dir + 0.42, 22, col, 5.0, true)
	d.draw_arc(centre, radius + 3.0, _damage_dir - 0.30, _damage_dir + 0.30, 16,
		Color(col.r, col.g, col.b, _damage_fade * 0.35), 2.0, true)


func size_h() -> float:
	return _drawer.size.y


func _draw_crosshair(d: Control, centre: Vector2) -> void:
	var gap := crosshair_spread
	var col := _crosshair_color
	var outline := Color(0.02, 0.03, 0.05, 0.55)

	if weapon_id == WeaponData.SR:
		# Scoped weapon: fine cross with a centre dot, gap exaggerated.
		gap += 6.0
		var len_ := 8.0
		for a: float in [0.0, PI * 0.5, PI, PI * 1.5]:
			var dir := Vector2(cos(a), sin(a))
			d.draw_line(centre + dir * gap, centre + dir * (gap + len_ + 6.0),
				Color(outline.r, outline.g, outline.b, 0.5), 2.6)
			d.draw_line(centre + dir * gap, centre + dir * (gap + len_ + 6.0), col, 1.3)
		d.draw_circle(centre, 1.6, col)
	else:
		var thickness := 2.0 if weapon_id != WeaponData.KR else 2.4
		for i in 4:
			var dir := Vector2(cos(PI * 0.5 * i), sin(PI * 0.5 * i))
			var a := centre + dir * gap
			var b := centre + dir * (gap + 11.0)
			# Outline pass then colour pass: keeps the reticle visible against
			# both bright snow and dark metal without a shader.
			d.draw_line(a, b, Color(outline.r, outline.g, outline.b, 0.62), thickness + 1.8)
			d.draw_line(a, b, col, thickness)
		d.draw_circle(centre, 1.8, Color(outline.r, outline.g, outline.b, 0.6))
		d.draw_circle(centre, 1.1, col)


func _draw_hit_marker(d: Control, centre: Vector2) -> void:
	if _hit_marker <= 0.01:
		return
	var col := COL_CRIT if _hit_marker_kind >= 1 else Color(1, 1, 1, 0.9)
	if _hit_marker_kind == 2:
		col = Color(1.0, 0.45, 0.22)
	var a := _hit_marker * 0.95
	var sz := 9.0 + (1.0 - _hit_marker) * 7.0
	var w := 2.4
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var tip := centre + Vector2(sx * sz, sy * sz)
			var inner := centre + Vector2(sx * (sz - 6.0), sy * (sz - 6.0))
			d.draw_line(inner, tip, Color(col.r, col.g, col.b, a), w)
	if _hit_marker_kind >= 1:
		# Critical hits get a thin ring so the eye registers "headshot" without
		# needing to read a damage number.
		d.draw_arc(centre, sz + 4.0, 0, TAU, 24, Color(col.r, col.g, col.b, a * 0.42), 1.6, true)


func _draw_reload_ring(d: Control, centre: Vector2) -> void:
	if not _reload_active:
		return
	var radius := 30.0
	var total := 1.0
	var remaining := _reload_t
	if weapon:
		total = maxf(0.01, float(WeaponData.get_def(weapon.current_id)["reload_time"]))
	remaining = clampf(remaining / total, 0.0, 1.0)
	var start := -PI * 0.5
	d.draw_arc(centre, radius, start, start + TAU, 48, Color(0.05, 0.08, 0.12, 0.5), 3.0, true)
	d.draw_arc(centre, radius, start, start + TAU * (1.0 - remaining), 48, COL_CYAN, 3.0, true)
	# Tick dots so the progress reads as mechanical rather than as a loader.
	for i in 8:
		var a := start + TAU * i / 8.0
		d.draw_circle(centre + Vector2(cos(a), sin(a)) * radius, 1.5,
			Color(0.55, 0.85, 1.0, 0.35 if remaining > 0.5 else 0.8))


func _draw_ability_ring(d: Control, size: Vector2) -> void:
	var centre := Vector2(56.0, size.y - 128.0)
	var radius := 13.0
	var col := COL_CYAN if _ability_ready else Color(0.35, 0.44, 0.55, 0.85)
	d.draw_arc(centre, radius, 0, TAU, 24, Color(0.03, 0.05, 0.08, 0.55), 2.4, true)
	d.draw_arc(centre, radius, -PI * 0.5, -PI * 0.5 + TAU * clampf(_ability_ratio, 0.0, 1.0), 24, col, 2.4, true)
	if _ability_ready:
		d.draw_circle(centre, 4.2, col)


func _paint_health_bar() -> void:
	var bar := _health_bar
	var size := bar.size
	var segments := 10
	var gap := 2.0
	var seg_w := (size.x - gap * (segments - 1)) / float(segments)
	var ratio := clampf(health / health_max, 0.0, 1.0)
	var col := COL_HEALTH if ratio > 0.5 else (COL_HEALTH_LOW if ratio <= 0.28 else COL_HEALTH.lerp(COL_HEALTH_LOW, 0.55))
	for i in segments:
		var x := i * (seg_w + gap)
		var filled := float(i) / float(segments) < ratio
		var partial := (float(i + 1) / float(segments)) > ratio and (float(i) / float(segments)) < ratio
		var bg := Color(0.04, 0.07, 0.10, 0.55)
		# Segments read as a magazine of health cells rather than a bar, and the
		# last partly-full cell shows the exact value without sub-pixel mush.
		bar.draw_rect(Rect2(x, 0, seg_w, size.y), bg)
		if filled:
			bar.draw_rect(Rect2(x, 0, seg_w, size.y), col)
		elif partial:
			var frac := (ratio - float(i) / float(segments)) / (1.0 / float(segments))
			bar.draw_rect(Rect2(x, 0, seg_w * clampf(frac, 0.0, 1.0), size.y), col.darkened(0.15))
		if i < segments - 1:
			bar.draw_rect(Rect2(x + seg_w, 0, gap, size.y), Color(0.02, 0.03, 0.05, 0.7))
