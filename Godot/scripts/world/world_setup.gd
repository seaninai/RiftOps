class_name WorldSetup
extends Node3D
## Sky, sun, fog, post-processing and the sky shader. Kept separate from the
## level geometry so the lighting can be tuned without touching the map.
##
## Uses a real CC0 HDRI from Poly Haven when present (assets/external/hdri) —
## a photographed sky with correct sun direction does more for perceived
## quality than any amount of extra geometry.

const HDRI_PREFS := [
	"res://assets/external/hdri/passendorf_snow_2k.hdr",
	"res://assets/external/hdri/qwantani_dusk_2_puresky_2k.hdr",
	"res://assets/external/hdri/kloppenheim_06_puresky_2k.hdr",
]

var environment: Environment


func _ready() -> void:
	_build_environment()
	_build_sun()
	_build_fill()
	_build_ambient_props()


func _build_environment() -> void:
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.add_to_group("game_environment")

	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	# ACES + exposure 0.78: the snow was clipping to pure white at 1.05, which
	# flattened every surface into one bright mass.
	environment.tonemap_exposure = 0.38
	environment.tonemap_white = 1.0

	var sky := Sky.new()
	# Godot 4 renamed SkyMaterial to ProceduralSkyMaterial.
	var sm := ProceduralSkyMaterial.new()
	var hdr := _first_existing(HDRI_PREFS)
	if hdr != "":
		var tex := load(hdr) as Texture2D
		if tex:
			# A photographed CC0 HDR panorama. This is what gives the map a real
			# sky instead of a gradient: correct horizon colour, correct cloud
			# detail, and a physically plausible ambient value for reflections.
			var pano := PanoramaSkyMaterial.new()
			pano.panorama = tex
			pano.energy_multiplier = 0.55
			pano.filter = true
			sky.sky_material = pano
			sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
			# RADIANCE_SIZE_256 is enough for ambient light; 512 quadruples the
			# bake cost for a difference nobody sees on a cloudy sky.
			sky.radiance_size = Sky.RADIANCE_SIZE_256
		else:
			sky.sky_material = sm
	else:
		# Deterministic procedural sky fallback: cold overcast with a warm sun
		# break, which is what the reference photographs all have in common.
		sm.sky_top_color = Color(0.16, 0.36, 0.66)
		sm.sky_horizon_color = Color(0.80, 0.85, 0.90)
		sm.ground_bottom_color = Color(0.13, 0.15, 0.18)
		sm.ground_horizon_color = Color(0.74, 0.79, 0.86)
		sm.sun_angle_max = 12.0
		sm.sun_curve = 0.12
		sky.sky_material = sm

	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_color = Color(0.55, 0.66, 0.82)
	environment.ambient_light_energy = 0.24
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	# Fog: exponential, cold blue. Tight enough to hide the arena boundary but
	# loose enough that long-range shots stay readable.
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.62, 0.72, 0.84)
	environment.fog_light_energy = 0.55
	environment.fog_density = 0.0055
	environment.fog_aerial_perspective = 0.45
	environment.fog_sky_affect = 0.35

	# Glow: only for the emissive accents. A high threshold keeps it from
	# washing the snow out.
	environment.glow_enabled = true
	environment.glow_intensity = 0.38
	environment.glow_strength = 0.8
	environment.glow_bloom = 0.02
	environment.glow_hdr_threshold = 1.45
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE

	environment.ssao_enabled = true
	environment.ssao_radius = 1.35
	environment.ssao_intensity = 1.6
	environment.ssao_power = 1.4

	environment.adjustment_enabled = true
	environment.adjustment_brightness = 0.98
	environment.adjustment_contrast = 1.14
	environment.adjustment_saturation = 1.10

	we.environment = environment
	add_child(we)


func _first_existing(paths: Array) -> String:
	for p: String in paths:
		if ResourceLoader.exists(p):
			return p
	return ""


func _build_sun() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.add_to_group("sun")
	# Low winter sun from the south-west: long shadows, warm rim on the steel.
	sun.rotation = Vector3(deg_to_rad(-32.0), deg_to_rad(128.0), 0.0)
	sun.light_color = Color(1.0, 0.93, 0.82)
	sun.light_energy = 1.15
	sun.light_angular_distance = 0.55
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 110.0
	sun.shadow_bias = 0.02
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.2
	add_child(sun)


func _build_fill() -> void:
	# Cool bounce light from the opposite direction. Without it the shadowed
	# faces of the buildings go pure black, which reads as unlit rather than
	# as shaded.
	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.rotation = Vector3(deg_to_rad(-14.0), deg_to_rad(-48.0), 0.0)
	fill.light_color = Color(0.52, 0.68, 0.92)
	fill.light_energy = 0.32
	fill.shadow_enabled = false
	fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(fill)


func _build_ambient_props() -> void:
	# Snow particles: a slow drifting volume around the arena. Uses one
	# GPUParticles3D sized to the whole map, so it is a single draw call.
	var snow := GPUParticles3D.new()
	snow.name = "Snowfall"
	snow.amount = 420
	snow.lifetime = 14.0
	snow.preprocess = 8.0
	snow.local_coords = false
	snow.position = Vector3(0, 22, 0)
	snow.visibility_aabb = AABB(Vector3(-70, -30, -70), Vector3(140, 55, 140))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(56, 2, 56)
	pm.direction = Vector3(0.15, -1.0, 0.1)
	pm.spread = 28.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 1.1
	pm.gravity = Vector3(0.35, -1.4, 0.2)
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.4
	pm.turbulence_noise_scale = 8.0
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	fade.add_point(0.2, Color(1, 1, 1, 0.85))
	fade.add_point(0.8, Color(1, 1, 1, 0.85))
	var gt := GradientTexture1D.new()
	gt.gradient = fade
	pm.color_ramp = gt
	pm.color = Color(0.94, 0.97, 1.0)
	snow.process_material = pm

	var quad := QuadMesh.new()
	quad.size = Vector2(0.045, 0.045)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1, 1, 1, 0.9)
	quad.material = mat
	snow.draw_pass_1 = quad
	add_child(snow)
