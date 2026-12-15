class_name MaterialLibrary
extends RefCounted
## Central PBR material factory. Every surface in the level pulls from here so a
## palette change propagates everywhere at once, and so the quality preset can
## swap detail levels without touching each builder.
##
## Textures come from assets/external/textures (CC0, see ASSETS.md). If a
## texture is missing the material still works — it falls back to a flat PBR
## tint — so a partially downloaded asset folder cannot break the level.

const TEX_DIR := "res://assets/external/textures/"

static var _cache: Dictionary = {}
static var _warned: Dictionary = {}


static func get_material(key: String) -> Material:
	if _cache.has(key):
		return _cache[key]
	var m := _build(key)
	_cache[key] = m
	return m


static func clear_cache() -> void:
	_cache.clear()


static func _load_tex(name: String) -> Texture2D:
	var candidates := [
		TEX_DIR + name + "/" + name + "_Color.jpg",
		TEX_DIR + name + "/" + name + "_Color.png",
		TEX_DIR + name + "/" + name + "_color.jpg",
	]
	for c: String in candidates:
		if ResourceLoader.exists(c):
			return load(c) as Texture2D
	if not _warned.has(name):
		_warned[name] = true
		# Missing optional texture: fall back silently. The level must load.
	return null


static func _load_normal(name: String) -> Texture2D:
	for c: String in [
		TEX_DIR + name + "/" + name + "_NormalGL.jpg",
		TEX_DIR + name + "/" + name + "_NormalGL.png",
		TEX_DIR + name + "/" + name + "_Normal.jpg",
	]:
		if ResourceLoader.exists(c):
			return load(c) as Texture2D
	return null


static func _load_rough(name: String) -> Texture2D:
	for c: String in [
		TEX_DIR + name + "/" + name + "_Roughness.jpg",
		TEX_DIR + name + "/" + name + "_Roughness.png",
		TEX_DIR + name + "/" + name + "_AO.jpg",
	]:
		if ResourceLoader.exists(c):
			return load(c) as Texture2D
	return null


static func _load_metal(name: String) -> Texture2D:
	for c: String in [
		TEX_DIR + name + "/" + name + "_Metalness.jpg",
		TEX_DIR + name + "/" + name + "_Metalness.png",
	]:
		if ResourceLoader.exists(c):
			return load(c) as Texture2D
	return null


## Standard PBR surface with optional texture set.
static func _pbr(
	albedo: Color,
	roughness: float,
	metallic: float,
	tex_name: String = "",
	normal_scale: float = 1.0,
	uv_scale: float = 1.0,
	triplanar: bool = false
) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = roughness
	m.metallic = metallic
	m.metallic_specular = 0.5
	if tex_name != "":
		var alb := _load_tex(tex_name)
		if alb:
			m.albedo_texture = alb
			m.albedo_color = Color(1, 1, 1)
			m.uv1_scale = Vector3(uv_scale, uv_scale, 1.0)
			if triplanar:
				m.uv1_triplanar = true
				m.uv1_triplanar_sharpness = 0.8
			var nrm := _load_normal(tex_name)
			if nrm:
				m.normal_enabled = true
				m.normal_texture = nrm
				m.normal_scale = normal_scale
			var rgh := _load_rough(tex_name)
			if rgh:
				# The roughness map is a grayscale image, so no channel override is
				# needed. Setting `roughness_channel` triggers a "Godot 3.x
				# SpatialMaterial remapped parameter" warning in exported builds.
				m.roughness_texture = rgh
				m.roughness = 1.0
			var mtl := _load_metal(tex_name)
			if mtl:
				# Same for metalness: only present on the plate-plate kits, and the
				# stored channel already is the value, so no override either.
				m.metallic_texture = mtl
				m.metallic = 1.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.cull_mode = BaseMaterial3D.CULL_BACK
	return m


static func _build(key: String) -> Material:
	match key:
		# --- Ground / terrain ------------------------------------------------
		"snow":
			return _pbr(Color(0.92, 0.95, 1.0), 0.82, 0.0, "Snow", 0.75, 22.0, true)
		"snow_tight":
			return _pbr(Color(0.92, 0.95, 1.0), 0.78, 0.0, "Snow", 1.0, 6.0, false)
		"rock":
			return _pbr(Color(0.42, 0.45, 0.49), 0.88, 0.0, "Rock", 1.2, 5.0, true)
		"concrete":
			return _pbr(Color(0.55, 0.57, 0.60), 0.80, 0.05, "Concrete", 1.0, 3.5, true)
		"concrete_dark":
			return _pbr(Color(0.30, 0.32, 0.35), 0.78, 0.08, "Concrete", 1.0, 2.0, false)

		# --- Structure ------------------------------------------------------
		"metal_panel":
			# Facility walls: cold steel with a normal map so rockers and seams
			# catch the low sun instead of reading as flat boxes.
			return _pbr(Color(0.52, 0.55, 0.59), 0.44, 0.85, "MetalPlates", 0.9, 2.6, true)
		"metal_dark":
			return _pbr(Color(0.24, 0.26, 0.30), 0.55, 0.9, "MetalPlates", 0.8, 3.2, true)
		"metal_rust":
			return _pbr(Color(0.55, 0.40, 0.31), 0.72, 0.6, "Rust", 1.1, 2.4, true)
		"grate":
			return _pbr(Color(0.34, 0.36, 0.39), 0.40, 0.95, "DiamondPlate", 1.0, 3.0, true)
		"tile":
			return _pbr(Color(0.46, 0.47, 0.48), 0.35, 0.1, "Tiles", 1.0, 4.0, false)

		# --- Accents --------------------------------------------------------
		"accent_orange":
			var o := _pbr(Color(0.86, 0.30, 0.06), 0.42, 0.35)
			return o
		"accent_cyan":
			var c := _pbr(Color(0.06, 0.42, 0.55), 0.38, 0.40)
			return c
		"emissive_orange":
			var e := _pbr(Color(0.9, 0.42, 0.10), 0.3, 0.0)
			e.emission_enabled = true
			e.emission = Color(1.0, 0.46, 0.10)
			e.emission_energy_multiplier = 3.2
			return e
		"emissive_cyan":
			var ec := _pbr(Color(0.10, 0.62, 0.80), 0.25, 0.0)
			ec.emission_enabled = true
			ec.emission = Color(0.24, 0.88, 1.0)
			ec.emission_energy_multiplier = 3.6
			return ec
		"emissive_white":
			var ew := _pbr(Color(0.9, 0.94, 1.0), 0.2, 0.0)
			ew.emission_enabled = true
			ew.emission = Color(0.86, 0.93, 1.0)
			ew.emission_energy_multiplier = 4.0
			return ew

		# --- Glass and signage ----------------------------------------------
		"glass":
			var g := _pbr(Color(0.28, 0.42, 0.52, 0.35), 0.06, 0.35)
			g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			g.albedo_color = Color(0.30, 0.46, 0.56, 0.30)
			g.metallic = 0.4
			g.roughness = 0.05
			g.cull_mode = BaseMaterial3D.CULL_DISABLED
			return g

		# --- Decoration -----------------------------------------------------
		"ice":
			var i := _pbr(Color(0.70, 0.86, 0.95, 0.62), 0.12, 0.05)
			i.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			i.rim_enabled = true
			i.rim = 0.6
			return i

	# Unknown key: neutral grey so a typo shows as a flat surface, not as a
	# missing-material warning spam in the console.
	return _pbr(Color(0.5, 0.5, 0.5), 0.8, 0.0)


static func emissive(color: Color, energy: float = 3.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.roughness = 0.3
	return m
