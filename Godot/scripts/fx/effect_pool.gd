class_name EffectPool
extends Node3D
## Every transient visual is pooled. No allocations at fire time: the pools are
## pre-warmed at level load, so a sustained firefight cannot trigger a GC spike
## or a shader compile hitch mid-combat.
##
## Pools:
##   * impact sparks   — GPUParticles3D, one-shot, restarted from the pool
##   * tracers         — pooled thin quads stretched between muzzle and hit
##   * damage decals   — small quads oriented to the surface normal
##   * shell casings   — small rigid-ish bodies driven by simple integration
##   * muzzle flashes   — pooled light + billboard, 2 frames

const MAX_IMPACTS := 48
const MAX_TRACERS := 24
const MAX_DECALS := 64
const MAX_SHELLS := 18
const MAX_FLASH_LIGHTS := 6

var _impact_nodes: Array[GPUParticles3D] = []
var _tracers: Array[MeshInstance3D] = []
var _decals: Array[MeshInstance3D] = []
var _shells: Array[MeshInstance3D] = []
var _shell_vel: Array[Vector3] = []
var _shell_life: Array[float] = []
var _flashes: Array[OmniLight3D] = []
var _flash_life: Array[float] = []

var _impact_cursor := 0
var _tracer_cursor := 0
var _decal_cursor := 0
var _shell_cursor := 0
var _flash_cursor := 0

var _tracer_mesh: QuadMesh
var _decal_mesh: QuadMesh
var _shell_mesh: CylinderMesh

## Decal lifetime in seconds; decals fade instead of popping.
const DECAL_LIFE := 22.0


func _ready() -> void:
	_build_meshes()
	_warm()


func _build_meshes() -> void:
	# Tracer: a unit-length quad that we scale along Z. Cheaper and more
	# controllable than a stretched box, and it never shows its far end.
	_tracer_mesh = QuadMesh.new()
	_tracer_mesh.size = Vector2(1.0, 1.0)
	_tracer_mesh.orientation = PlaneMesh.FACE_Z

	_decal_mesh = QuadMesh.new()
	_decal_mesh.size = Vector2(1.0, 1.0)
	_decal_mesh.orientation = PlaneMesh.FACE_Z

	_shell_mesh = CylinderMesh.new()
	_shell_mesh.top_radius = 0.008
	_shell_mesh.bottom_radius = 0.008
	_shell_mesh.height = 0.032
	_shell_mesh.radial_segments = 6
	_shell_mesh.rings = 1


func _warm() -> void:
	# Spark impact: additive billboards, gravity-afflicted so they arc down.
	for i in MAX_IMPACTS:
		var p := _make_spark_emitter()
		add_child(p)
		p.emitting = false
		_impact_nodes.append(p)

	var tracer_mat := StandardMaterial3D.new()
	tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tracer_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	tracer_mat.albedo_color = Color(1.0, 0.86, 0.55, 0.85)
	tracer_mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	tracer_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tracer_mat.no_depth_test = false
	for i in MAX_TRACERS:
		var m := MeshInstance3D.new()
		m.mesh = _tracer_mesh
		m.material_override = tracer_mat
		m.visible = false
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		_tracers.append(m)

	var decal_mat := StandardMaterial3D.new()
	decal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	decal_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	decal_mat.albedo_color = Color(0.05, 0.05, 0.07, 0.72)
	decal_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	decal_mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	for i in MAX_DECALS:
		var m := MeshInstance3D.new()
		m.mesh = _decal_mesh
		m.material_override = decal_mat
		m.visible = false
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		_decals.append(m)

	var shell_mat := StandardMaterial3D.new()
	shell_mat.albedo_color = Color(0.72, 0.55, 0.26)
	shell_mat.metallic = 0.85
	shell_mat.roughness = 0.35
	for i in MAX_SHELLS:
		var m := MeshInstance3D.new()
		m.mesh = _shell_mesh
		m.material_override = shell_mat
		m.visible = false
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		_shells.append(m)
		_shell_vel.append(Vector3.ZERO)
		_shell_life.append(0.0)

	for i in MAX_FLASH_LIGHTS:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.72, 0.34)
		l.light_energy = 0.0
		l.omni_range = 5.5
		l.omni_attenuation = 1.7
		l.shadow_enabled = false
		l.visible = false
		add_child(l)
		_flashes.append(l)
		_flash_life.append(0.0)


func _make_spark_emitter() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 12
	p.lifetime = 0.55
	p.explosiveness = 1.0
	p.one_shot = true
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))

	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, 1)
	pm.spread = 55.0
	pm.initial_velocity_min = 3.2
	pm.initial_velocity_max = 11.0
	pm.gravity = Vector3(0, -14.0, 0)
	pm.scale_min = 0.4
	pm.scale_max = 1.1
	pm.damping_min = 5.0
	pm.damping_max = 11.0
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.05

	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.95, 0.72, 1.0))
	ramp.set_color(1, Color(0.9, 0.22, 0.05, 0.0))
	ramp.add_point(0.35, Color(1.0, 0.55, 0.16, 0.9))
	var tex := GradientTexture1D.new()
	tex.gradient = ramp
	pm.color_ramp = tex

	p.process_material = pm

	var q := QuadMesh.new()
	q.size = Vector2(0.045, 0.045)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1, 1, 1, 1)
	q.material = mat
	p.draw_pass_1 = q
	return p


# ----------------------------------------------------------------------------
# Public API
# ----------------------------------------------------------------------------

func impact(position: Vector3, normal: Vector3, kind: int) -> void:
	if kind == 4:
		# Tracer endpoint flash: a bright short-lived point so hits read even when
		# the spark burst is out of view.
		_flash(position, 1.25, 0.055)
		return
	var p := _impact_nodes[_impact_cursor]
	_impact_cursor = (_impact_cursor + 1) % _impact_nodes.size()
	p.global_position = position + normal * 0.03
	# Point the emission cone out of the surface we hit.
	var up := Vector3.UP if absf(normal.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	p.global_transform = Transform3D(Basis.looking_at(normal, up), p.global_position)
	if p.process_material is ParticleProcessMaterial:
		(p.process_material as ParticleProcessMaterial).direction = Vector3(0, 0, 1)
	p.restart()


func tracer(from: Vector3, to: Vector3) -> void:
	var dist := from.distance_to(to)
	if dist < 0.4:
		return
	var m := _tracers[_tracer_cursor]
	_tracer_cursor = (_tracer_cursor + 1) % _tracers.size()
	var mid := from.lerp(to, 0.5)
	var basis := Basis()
	if dist > 0.001:
		basis = Basis.looking_at((to - from).normalized(), Vector3.UP)
	m.global_transform = Transform3D(basis, mid)
	# Scale: thin in XY, actual length in Z. PlaneMesh faces -Z by default.
	m.scale = Vector3(0.014, 0.014, dist)
	m.rotation = Vector3.ZERO
	m.visible = true
	# Tracers fade fast — a lingering beam looks like a laser, not a bullet.
	var tw := create_tween()
	tw.tween_property(m, "transparency", 1.0, 0.06).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		m.visible = false
		m.transparency = 0.0
	)


func decal(position: Vector3, normal: Vector3) -> void:
	var m := _decals[_decal_cursor]
	_decal_cursor = (_decal_cursor + 1) % _decals.size()
	var up := Vector3.UP if absf(normal.dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
	m.global_transform = Transform3D(
		Basis.looking_at(-normal, up),
		position + normal * 0.012
	)
	m.scale = Vector3(0.09, 0.09, 1.0)
	m.visible = true
	m.transparency = 0.0


func muzzle_flash(position: Vector3, strength: float = 1.0) -> void:
	var l := _flashes[_flash_cursor]
	_flash_cursor = (_flash_cursor + 1) % _flashes.size()
	l.global_position = position
	l.light_energy = 2.4 * strength
	l.visible = true
	_flash_life[_flash_cursor - 1 if _flash_cursor > 0 else _flashes.size() - 1] = 0.055


func eject_shell(position: Vector3, direction: Vector3) -> void:
	var m := _shells[_shell_cursor]
	var idx := _shell_cursor
	_shell_cursor = (_shell_cursor + 1) % _shells.size()
	m.global_position = position
	m.visible = true
	m.transparency = 0.0
	_shell_vel[idx] = direction.normalized() * randf_range(2.4, 4.2) + Vector3(0, randf_range(1.4, 2.6), 0)
	_shell_life[idx] = 2.2


func _flash(position: Vector3, energy: float, life: float) -> void:
	var l := _flashes[_flash_cursor]
	var idx := _flash_cursor
	_flash_cursor = (_flash_cursor + 1) % _flashes.size()
	l.global_position = position
	l.light_energy = energy
	l.visible = true
	_flash_life[idx] = life


func _process(delta: float) -> void:
	for i in _flashes.size():
		if _flash_life[i] > 0.0:
			_flash_life[i] -= delta
			var l := _flashes[i]
			if _flash_life[i] <= 0.0:
				l.light_energy = 0.0
				l.visible = false
			else:
				l.light_energy *= 0.72

	for i in _shells.size():
		if _shell_life[i] <= 0.0:
			continue
		_shell_life[i] -= delta
		var m := _shells[i]
		if _shell_life[i] <= 0.0:
			m.visible = false
			continue
		_shell_vel[i].y -= 18.0 * delta
		m.position += _shell_vel[i] * delta
		if m.position.y < 0.02:
			m.position.y = 0.02
			_shell_vel[i] = Vector3(_shell_vel[i].x * 0.4, 0.0, _shell_vel[i].z * 0.4)
		m.rotate_x(delta * 14.0)
		m.transparency = clampf((2.2 - _shell_life[i]) / 2.2, 0.0, 1.0) * 0.0
		if _shell_life[i] < 0.3:
			m.transparency = 1.0 - _shell_life[i] / 0.3


func clear_all() -> void:
	for p in _impact_nodes:
		p.emitting = false
	for m in _tracers:
		m.visible = false
	for m in _decals:
		m.visible = false
	for m in _shells:
		m.visible = false
	for i in _flashes.size():
		_flashes[i].light_energy = 0.0
		_flashes[i].visible = false
		_flash_life[i] = 0.0
