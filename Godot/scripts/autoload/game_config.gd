extends Node
## Persistent player settings + quality presets.
## Written to user://settings.cfg so an exported build keeps its config.

signal settings_changed(section: String)

const PATH := "user://settings.cfg"

# --- Sensitivity (mouse only, never gamepad) ---
@export_range(0.05, 8.0, 0.01) var sensitivity := 1.0
@export_range(0.05, 8.0, 0.01) var ads_sensitivity := 0.72
@export var invert_y := false
@export var raw_input := true

# --- View ---
@export_range(70.0, 110.0, 1.0) var fov := 90.0
@export_range(0.0, 1.0, 0.01) var shake_strength := 0.65
@export_range(0.0, 1.0, 0.01) var view_bob_strength := 0.7

# --- Display ---
enum Quality { LOW, MEDIUM, HIGH, ULTRA }
var quality: Quality = Quality.HIGH
var vsync := true
var fps_cap := 0            # 0 = unlimited
var render_scale := 1.0     # 0.5 - 1.5
var fullscreen := false

# --- Audio ---
@export_range(0.0, 1.0, 0.01) var master_volume := 0.85
@export_range(0.0, 1.0, 0.01) var sfx_volume := 1.0
@export_range(0.0, 1.0, 0.01) var music_volume := 0.55

# --- Gameplay ---
var difficulty := 1           # 0 recruit, 1 veteran, 2 elite
var last_mode := 0
var last_loadout := 0


func _ready() -> void:
	load_settings()
	apply_display()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	sensitivity = cfg.get_value("input", "sensitivity", sensitivity)
	ads_sensitivity = cfg.get_value("input", "ads_sensitivity", ads_sensitivity)
	invert_y = cfg.get_value("input", "invert_y", invert_y)
	raw_input = cfg.get_value("input", "raw_input", raw_input)
	fov = cfg.get_value("camera", "fov", fov)
	shake_strength = cfg.get_value("camera", "shake", shake_strength)
	view_bob_strength = cfg.get_value("camera", "bob", view_bob_strength)
	quality = cfg.get_value("video", "quality", quality)
	vsync = cfg.get_value("video", "vsync", vsync)
	fps_cap = cfg.get_value("video", "fps_cap", fps_cap)
	render_scale = cfg.get_value("video", "render_scale", render_scale)
	fullscreen = cfg.get_value("video", "fullscreen", fullscreen)
	master_volume = cfg.get_value("audio", "master", master_volume)
	sfx_volume = cfg.get_value("audio", "sfx", sfx_volume)
	music_volume = cfg.get_value("audio", "music", music_volume)
	difficulty = cfg.get_value("game", "difficulty", difficulty)
	last_mode = cfg.get_value("game", "mode", last_mode)
	last_loadout = cfg.get_value("game", "loadout", last_loadout)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("input", "sensitivity", sensitivity)
	cfg.set_value("input", "ads_sensitivity", ads_sensitivity)
	cfg.set_value("input", "invert_y", invert_y)
	cfg.set_value("input", "raw_input", raw_input)
	cfg.set_value("camera", "fov", fov)
	cfg.set_value("camera", "shake", shake_strength)
	cfg.set_value("camera", "bob", view_bob_strength)
	cfg.set_value("video", "quality", quality)
	cfg.set_value("video", "vsync", vsync)
	cfg.set_value("video", "fps_cap", fps_cap)
	cfg.set_value("video", "render_scale", render_scale)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("game", "difficulty", difficulty)
	cfg.set_value("game", "mode", last_mode)
	cfg.set_value("game", "loadout", last_loadout)
	cfg.save(PATH)


func apply_display() -> void:
	var win := get_window()
	if fullscreen:
		win.mode = Window.MODE_FULLSCREEN
	else:
		if win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
			win.mode = Window.MODE_WINDOWED
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED
	)
	Engine.max_fps = fps_cap
	apply_quality()
	settings_changed.emit("display")


## Quality presets drive Environment + directional shadow quality at runtime.
## Kept explicit here so PERFORMANCE.md can quote exactly what each preset does.
func apply_quality() -> void:
	var env_list := get_tree().get_nodes_in_group("game_environment")
	for n: Node in env_list:
		if n is WorldEnvironment:
			var env: Environment = (n as WorldEnvironment).environment
			if env == null:
				continue
			match quality:
				Quality.LOW:
					env.ssao_enabled = false
					env.ssil_enabled = false
					env.ssr_enabled = false
					env.glow_enabled = false
					env.volumetric_fog_enabled = false
					env.sdfgi_enabled = false
					env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
				Quality.MEDIUM:
					env.ssao_enabled = true
					env.ssao_radius = 1.2
					env.ssil_enabled = false
					env.ssr_enabled = false
					env.glow_enabled = true
					env.volumetric_fog_enabled = false
					env.sdfgi_enabled = false
				Quality.HIGH:
					env.ssao_enabled = true
					env.ssil_enabled = false
					env.ssr_enabled = false
					env.glow_enabled = true
					env.volumetric_fog_enabled = true
					env.volumetric_fog_density = 0.012
					env.sdfgi_enabled = false
				Quality.ULTRA:
					env.ssao_enabled = true
					env.ssil_enabled = true
					env.ssr_enabled = true
					env.glow_enabled = true
					env.volumetric_fog_enabled = true
					env.volumetric_fog_density = 0.014
					env.sdfgi_enabled = true
			env.tonemap_exposure = 1.0
	_apply_shadow_quality()
	settings_changed.emit("quality")


func _quality_scale() -> float:
	# Render-scale multiplier per preset. ULTRA stays at 1.0: supersampling a
	# 1440p panel costs more than the sharpness it returns.
	return [0.85, 0.95, 1.0, 1.0][quality]


func _apply_shadow_quality() -> void:
	var dir_light := get_tree().get_first_node_in_group("sun")
	if dir_light is DirectionalLight3D:
		var d := dir_light as DirectionalLight3D
		d.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		d.directional_shadow_split_1 = 0.06
		d.directional_shadow_split_2 = 0.18
		d.directional_shadow_split_3 = 0.45
		d.directional_shadow_max_distance = [45.0, 70.0, 110.0, 150.0][quality]
		d.shadow_bias = 0.02
		d.shadow_normal_bias = 1.0


func quality_label() -> String:
	return ["低", "中", "高", "极高"][quality]
