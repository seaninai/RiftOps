class_name ModeZoneControl
extends GameModeBase
## 轮换占点 — hold the active capture zone; the zone rotates on a timer.
##
## The rotation interval (22 s) is calibrated so a player can reach the new
## zone from the old one in about 6 s, leaving ~16 s of contest time. That
## means arriving with the prior zone almost always costs you progress.

const TIME := 170.0
const HOLD_GOAL := 42.0
const ROTATE := 22.0

var held := 0.0
var zone_index := 0
var inside := false
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _beacon: OmniLight3D
var _light_energy := 1.0


func mode_name() -> String:
	return "轮换占点"


func start() -> void:
	time_limit = TIME
	elapsed = 0.0
	held = 0.0
	zone_index = 0
	_build_marker()
	_sync_zone()
	EventBus.objective_changed.emit("进入青色信标，累计坚守 %.0f 秒" % HOLD_GOAL, 0.0)
	dir_spawn()
	dir_spawn()


func _build_marker() -> void:
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color = Color(0.24, 0.88, 1.0, 0.72)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = Color(0.24, 0.88, 1.0)
	_ring_mat.emission_energy_multiplier = 2.0
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 4.0
	torus.outer_radius = 4.2
	torus.rings = 36
	torus.ring_segments = 6
	_ring.mesh = torus
	_ring.material_override = _ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	director.add_child(_ring)

	_beacon = OmniLight3D.new()
	_beacon.light_color = Color(0.26, 0.88, 1.0)
	_beacon.light_energy = 3.2
	_beacon.omni_range = 12.0
	_beacon.shadow_enabled = false
	director.add_child(_beacon)

	# A vertical pillar so the zone is visible above cover.
	var pillar := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.28
	cyl.bottom_radius = 0.70
	cyl.height = 22.0
	cyl.radial_segments = 12
	pillar.mesh = cyl
	var pmat := _ring_mat.duplicate() as StandardMaterial3D
	pmat.albedo_color = Color(0.24, 0.88, 1.0, 0.10)
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pillar.material_override = pmat
	pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pillar.name = "ZonePillar"
	director.add_child(pillar)


func _sync_zone() -> void:
	var z: Dictionary = director.zones[zone_index]
	var pos: Vector3 = z["position"]
	var radius: float = z["radius"]
	if _ring:
		_ring.position = pos + Vector3(0, 0.15, 0)
		var torus := _ring.mesh as TorusMesh
		torus.inner_radius = radius - 0.16
		torus.outer_radius = radius
	if _beacon:
		_beacon.position = pos + Vector3(0, 2.2, 0)
	var pillar := director.get_node_or_null("ZonePillar")
	if pillar is Node3D:
		(pillar as Node3D).position = pos + Vector3(0, 11.0, 0)


func tick(delta: float) -> void:
	elapsed += delta

	# Rotation.
	var cycle: int = int(elapsed / ROTATE) % director.zones.size()
	if cycle != zone_index:
		zone_index = cycle
		_sync_zone()
		AudioDirector.play("ui_click", -4.0)
		EventBus.toast.emit("据点已轮换 · %s" % String(director.zones[zone_index]["name"]))

	var z: Dictionary = director.zones[zone_index]
	var player_pos: Vector3 = director.player.global_position
	var d := Vector2(player_pos.x - (z["position"] as Vector3).x, player_pos.z - (z["position"] as Vector3).z).length()
	var was_inside := inside
	inside = d <= float(z["radius"])
	if inside != was_inside:
		AudioDirector.play("pickup" if inside else "ui_deny", -3.0)

	if inside:
		held += delta
		_light_energy = minf(2.0, _light_energy + delta)
		EventBus.mode_progress.emit(held, HOLD_GOAL)
	else:
		_light_energy = maxf(0.55, _light_energy - delta * 0.8)

	if _beacon:
		_beacon.light_energy = 3.2 * _light_energy
	if _ring_mat:
		_ring_mat.albedo_color = Color(0.24, 0.88, 1.0, 0.55 + _light_energy * 0.22)

	# The zone pulses while contested, so the player can read it peripherally.
	if _ring:
		var s := 1.0 + sin(elapsed * 4.0) * (0.03 if inside else 0.012)
		_ring.scale = Vector3(s, 1.0, s)

	if held >= HOLD_GOAL:
		_finish(true)
		return
	if elapsed >= time_limit:
		_finish(false)
		return

	# Keep enemies flowing but never more than what the zone can hold.
	if director.alive_count() < 4 + int(director.difficulty_index):
		dir_spawn()


func dir_spawn() -> void:
	# Spawn away from the active zone so capturing is not a shooting gallery.
	var z: Dictionary = director.zones[zone_index]
	director.spawn_enemy("", director.pick_spawn_point_from(z["position"], 20.0))


func on_enemy_killed(unit: Node, position: Vector3, critical: bool) -> void:
	record_kill(unit, critical)
	director.add_streak()


func cleanup() -> void:
	if _ring and is_instance_valid(_ring):
		_ring.queue_free()
	if _beacon and is_instance_valid(_beacon):
		_beacon.queue_free()
	var pillar := director.get_node_or_null("ZonePillar")
	if pillar:
		pillar.queue_free()
