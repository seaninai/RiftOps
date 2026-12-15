class_name LevelBuilder
extends Node3D
## 极地研究站 "Kestrel-9" — the first playable map.
##
## Layout intent (why the geometry is arranged this way):
##   * Three lanes at different heights so fights are readable and flankable.
##   * A raised central deck that dominates the middle without being a free
##     sniper tower: its legs block sight lines from the lower lanes.
##   * Two side buildings with interiors — the only places you can break
##     contact, which makes retreating a real decision.
##   * Deliberate cover spacing of 6-11 m so sprinting between cover pieces is a
##     commitment rather than a reflex.
##
## Everything is built at load time from shared meshes and shared materials.
## Merged static geometry keeps draw calls low; only props that must be culled
## individually get their own node.

const RIVAL := 1.0

# Spawn and control points, in world space. Modes read these.
## Spawn faces the middle of the arena, so the player opens looking into the
## playable space. Spawn height is the capsule origin, not the eye.
var spawn_point := Vector3(0, 0.05, 20)
## Yaw 0 points down -Z, which is the direction of the arena centre from this
## spawn. Reversing it opens the match staring at the boundary berm.
var spawn_yaw := 0.0
var zones: Array[Dictionary] = []
var enemy_spawn_points: Array[Vector3] = []

var _static_body: StaticBody3D
var _nav_region: NavigationRegion3D
var _world_root: Node3D
var _prop_root: Node3D
var _merge_stem: Node3D
var _mesh_cache: Dictionary = {}


func _ready() -> void:
	_world_root = Node3D.new()
	_world_root.name = "World"
	add_child(_world_root)

	_static_body = StaticBody3D.new()
	_static_body.name = "Collision"
	_static_body.collision_layer = 1
	_static_body.collision_mask = 0
	# The navigation bake parses THIS group. Parsing from the NavigationRegion3D
	# root finds nothing, because the region owns no geometry — that bug produced
	# an empty navmesh and enemies that walked straight into walls.
	_static_body.add_to_group("nav_source")
	_world_root.add_child(_static_body)

	_prop_root = Node3D.new()
	_prop_root.name = "Props"
	_world_root.add_child(_prop_root)

	_merge_stem = Node3D.new()
	_merge_stem.name = "MergeStem"
	_world_root.add_child(_merge_stem)

	_build_terrain()
	_build_boundary()
	_build_main_structures()
	_build_central_deck()
	_build_side_buildings()
	_build_corridors()
	_build_cover_field()
	_build_details()
	_build_lighting_props()
	_build_zones()
	_build_enemy_spawns()
	_bake_navigation()


# ----------------------------------------------------------------------------
# Primitive helpers
# ----------------------------------------------------------------------------

func _mesh(kind: String, size: Vector3) -> PrimitiveMesh:
	var key := "%s_%.2f_%.2f_%.2f" % [kind, size.x, size.y, size.z]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var m: PrimitiveMesh
	if kind == "box":
		var b := BoxMesh.new()
		b.size = size
		m = b
	elif kind == "cylinder":
		var c := CylinderMesh.new()
		c.top_radius = size.x
		c.bottom_radius = size.x
		c.height = size.y
		c.radial_segments = int(size.z) if size.z >= 6.0 else 12
		c.rings = 1
		m = c
	else:
		var s := SphereMesh.new()
		s.radius = size.x
		s.height = size.y
		s.radial_segments = int(size.z) if size.z >= 8.0 else 16
		s.rings = maxi(4, int(size.z) / 3)
		m = s
	_mesh_cache[key] = m
	return m


## A visible box with a matching collider. This is the workhorse: every wall,
## pillar, cover block and crate in the level goes through here so nothing can
## exist without collision.
func solid(
	pos: Vector3,
	size: Vector3,
	material_key: String,
	collide: bool = true,
	rot_y: float = 0.0,
	node_name: String = ""
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh("box", size)
	mi.material_override = MaterialLibrary.get_material(material_key)
	mi.position = pos
	mi.rotation.y = rot_y
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if node_name != "":
		mi.name = node_name
	_merge_stem.add_child(mi)

	if collide:
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		col.shape = box
		col.position = pos
		col.rotation.y = rot_y
		_static_body.add_child(col)
	return mi


## Decorative only: no collision, no shadow. Used for antennae, cables, paint.
func deco(pos: Vector3, size: Vector3, material_key: String, rot_y: float = 0.0, shadow: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh("box", size)
	mi.material_override = MaterialLibrary.get_material(material_key)
	mi.position = pos
	mi.rotation.y = rot_y
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_prop_root.add_child(mi)
	return mi


func cylinder(pos: Vector3, radius: float, height: float, material_key: String, segs: int = 14, collide: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh("cylinder", Vector3(radius, height, float(segs)))
	mi.material_override = MaterialLibrary.get_material(material_key)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_prop_root.add_child(mi)
	if collide:
		var col := CollisionShape3D.new()
		var c := CylinderShape3D.new()
		c.radius = radius
		c.height = height
		col.shape = c
		col.position = pos
		_static_body.add_child(col)
	return mi


# ----------------------------------------------------------------------------
# Terrain
# ----------------------------------------------------------------------------

func _build_terrain() -> void:
	# The playable floor is a flat snow plateau: readable footing matters more
	# than terrain interest in a fast shooter, and a flat floor keeps the
	# navigation mesh exact so enemies never cut corners into a collider.
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(160.0, 160.0)
	pm.subdivide_width = 24
	pm.subdivide_depth = 24
	ground.mesh = pm
	ground.material_override = MaterialLibrary.get_material("snow")
	ground.position = Vector3(0, 0, 0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world_root.add_child(ground)

	var ground_col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(160, 2.0, 160)
	ground_col.shape = box
	ground_col.position = Vector3(0, -1.0, 0)
	_static_body.add_child(ground_col)

	# Painted lane markings read as traffic-worn ground and guide rotation.
	_ground_marks()


func _ground_marks() -> void:
	# Painted lane stripes guide rotation: a player who spawns facing forward
	# should immediately see which way the fight is.
	for z in [22.0, 14.0, 6.0, -2.0]:
		deco(Vector3(0, 0.012, z), Vector3(3.6, 0.02, 0.24), "emissive_orange")
	for x in [-26.0, -13.0, 13.0, 26.0]:
		deco(Vector3(x, 0.012, -6.0), Vector3(3.0, 0.02, 0.2), "emissive_cyan")
	# Heavy tread tracks in the snow.
	for i in 3:
		deco(Vector3(-8.0 + i * 2.4, 0.008, 2.0), Vector3(0.5, 0.01, 16.0), "concrete_dark")
		deco(Vector3(8.0 - i * 2.4, 0.008, 2.0), Vector3(0.5, 0.01, 16.0), "concrete_dark")


## Outer wall ring: playable area is 96 x 96 m inside a taller snow berm.
func _build_boundary() -> void:
	# Playable area is 96 x 96 m inside a snow berm. Both wall lines run along X; the
	# east/west pair runs along Z.
	var half := 48.0
	for s in [-1.0, 1.0]:
		# South and north berms: constant Z, spreading along X.
		_berm_line(Vector3(0, 0, s * half), 96.0, false)
		# East and west berms: constant X, spreading along Z.
		_berm_line(Vector3(s * half, 0, 0), 96.0, true)

	# Invisible kill boundary so a slide can never carry the player off the map.
	for s in [-1.0, 1.0]:
		var col := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(2, 12, 100)
		col.shape = b
		col.position = Vector3(s * (half - 0.5), 6.0, 0)
		_static_body.add_child(col)
		var col2 := CollisionShape3D.new()
		var b2 := BoxShape3D.new()
		b2.size = Vector3(100, 12, 2)
		col2.shape = b2
		col2.position = Vector3(0, 6.0, s * (half - 0.5))
		_static_body.add_child(col2)


func _berm_line(origin: Vector3, length_m: float, along_z: bool) -> void:
	# Stacked rock slabs plus a snow cap: low draw-call, and it reads as a
	# natural boundary rather than as an invisible wall.
	var count := 24
	var step := length_m / float(count)
	var start := -length_m * 0.5
	for i in count:
		var t := start + step * (i + 0.5)
		var jitter := sin(i * 2.3) * 0.6
		var h := 6.0 + sin(i * 1.7) * 2.2 + cos(i * 0.9) * 1.4
		var pos := origin + (Vector3(0, 0, t) if along_z else Vector3(t, 0, 0))
		# Extent on the travel axis, thickness across it: a read/review of this
		# pairing is what the layout audit caught when it reported berm slabs lying
		# across the spawn (pos and size were swapped).
		var size := Vector3(3.4, h, step + 0.4) if along_z else Vector3(step + 0.4, h, 3.4)
		var mi := solid(pos + Vector3(0, h * 0.5, 0), size, "rock")
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		# Snow cap.
		deco(pos + Vector3(0, h + 0.25 + jitter, 0), Vector3(size.x * 1.02, 0.7, size.z * 1.02), "snow", 0.0, true)


# ----------------------------------------------------------------------------
# Structures
# ----------------------------------------------------------------------------

func _build_main_structures() -> void:
	# Four lab blocks framing the arena. Their inner faces are the primary cover:
	# the gaps between them form the lanes.
	# Lab blocks pulled back from the south edge so the spawn apron is genuinely
	# clear. The probe caught a block whose collider reached z=24.2, which pinned
	# the player against a wall on the first frame of every match.
	_lab_block(Vector3(-22, 0, -24), Vector3(18, 8.6, 14), "01", "accent_orange")
	_lab_block(Vector3(20, 0, -22), Vector3(16, 7.2, 16), "02", "accent_cyan")
	_lab_block(Vector3(-24, 0, 16), Vector3(16, 7.0, 14), "03", "accent_cyan")
	_lab_block(Vector3(26, 0, 16), Vector3(14, 9.2, 12), "04", "accent_orange")

	# The processing plant on the north edge: biggest landmark, visible from
	# spawn, gives the map a direction.
	_plant(Vector3(4, 0, -38), Vector3(26, 11.5, 14))


func _lab_block(base: Vector3, dim: Vector3, tag: String, accent: String) -> void:
	var h := dim.y
	var w := dim.x
	var d := dim.z
	# Main volume.
	solid(base + Vector3(0, h * 0.5, 0), Vector3(w, h, d), "metal_panel")
	# Skirt: a slightly wider base hides the box-on-plane intersection.
	solid(base + Vector3(0, 0.35, 0), Vector3(w + 0.5, 0.7, d + 0.5), "concrete_dark")
	# Horizontal accent band.
	solid(base + Vector3(0, h - 0.55, 0), Vector3(w + 0.30, 0.42, d + 0.30), accent)
	# Roof parapet and a snow cap.
	solid(base + Vector3(0, h + 0.22, 0), Vector3(w + 0.6, 0.44, d + 0.6), "metal_dark")
	deco(base + Vector3(0, h + 0.52, 0), Vector3(w + 0.7, 0.2, d + 0.7), "snow", 0.0, true)

	# Window bands on the two long faces so the block does not read as solid.
	for s: float in [-1.0, 1.0]:
		var face_z: float = base.z + s * (d * 0.5 + 0.08)
		var cols := int(w / 2.2)
		for i in cols:
			var x := base.x - w * 0.5 + 1.3 + i * 2.2
			if x > base.x + w * 0.5 - 1.0:
				break
			deco(Vector3(x, h * 0.72, face_z), Vector3(1.5, 1.1, 0.06), "emissive_white")
			deco(Vector3(x, h * 0.72, face_z + s * 0.04), Vector3(1.6, 0.08, 0.04), "metal_dark")

	# Entrance portico on the inward face.
	var in_z := base.z + (d * 0.5 + 0.9) * signf(-base.z)
	solid(Vector3(base.x, 1.4, in_z), Vector3(4.2, 2.8, 1.8), "metal_dark")
	solid(Vector3(base.x, 2.95, in_z), Vector3(5.4, 0.4, 2.4), accent)
	deco(Vector3(base.x, 2.6, in_z + 0.95 * signf(-base.z)), Vector3(3.2, 0.10, 0.06), "emissive_cyan")

	# Rooftop units + antenna mast (silhouette interest).
	var blocks := int(w / 4.0) + 1
	for i in blocks:
		var x := base.x - w * 0.35 + i * 3.4
		if x > base.x + w * 0.4:
			break
		var mh := 0.7 + (i % 3) * 0.3
		deco(Vector3(x, h + 0.55 + mh * 0.5, base.z + (d * 0.18)), Vector3(2.0, mh, 1.6), "grate", 0.0, true)
	solid(base + Vector3(w * 0.34, h + 3.4, 0), Vector3(0.14, 6.6, 0.14), "metal_dark", false)
	deco(base + Vector3(w * 0.34, h + 6.9, 0), Vector3(0.34, 0.34, 0.34), "emissive_orange")

	# Signage: a flat billboard-ish panel carrying the block number.
	_sign(base + Vector3(0, h - 1.7, -(d * 0.5 + 0.12) * signf(base.z)), tag, 1.6)


func _plant(base: Vector3, dim: Vector3) -> void:
	var h := dim.y
	solid(base + Vector3(0, h * 0.5, 0), dim, "metal_dark")
	solid(base + Vector3(0, 0.4, 0), Vector3(dim.x + 0.7, 0.8, dim.z + 0.7), "concrete")
	deco(base + Vector3(0, h + 0.35, 0), Vector3(dim.x + 0.9, 0.3, dim.z + 0.9), "snow", 0.0, true)
	# Smokestacks — the tallest landmark, visible across the whole map.
	for s: float in [-1.0, 1.0]:
		var sx: float = base.x + s * dim.x * 0.28
		cylinder(Vector3(sx, 0, base.z), 1.9, 24.0, "metal_rust", 16)
		cylinder(Vector3(sx, 23.0, base.z), 2.15, 2.6, "metal_dark", 16)
		deco(Vector3(sx, 26.0, base.z), Vector3(2.4, 0.36, 2.4), "emissive_orange")
		# Warning strobe band.
		deco(Vector3(sx, 17.5, base.z), Vector3(4.1, 0.22, 4.1), "emissive_cyan")
	# Cooling fans on the roof.
	for i in 2:
		var fx := base.x - dim.x * 0.22 + i * dim.x * 0.44
		cylinder(Vector3(fx, h + 0.9, base.z), 2.5, 1.4, "grate", 20, false)
	# Pipe runs along the front.
	for i in 3:
		var px := base.x - dim.x * 0.34 + i * dim.x * 0.34
		deco(Vector3(px, h * 0.55, base.z + dim.z * 0.5 + 0.5), Vector3(0.34, h * 0.95, 0.34), "metal_rust")
		deco(Vector3(px, h * 0.9, base.z + dim.z * 0.5 + 0.5), Vector3(0.34, 0.3, 0.34), "metal_panel")


## Raised central deck. The legs are what make it fair: they cut the sight line
## from the lower lanes so it is not a free sniper perch.
func _build_central_deck() -> void:
	# The central deck must not span the spawn corridor: its legs and slab are
	# what the probe found blocking the first frame of play.
	var c := Vector3(0, 0, -4)
	var deck_y := 3.2
	var size := Vector3(20.0, 0.5, 16.0)

	# Four heavy legs, positioned so each lane keeps a clear channel.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			solid(c + Vector3(sx * 7.2, deck_y * 0.5, sz * 5.4), Vector3(1.5, deck_y, 1.5), "concrete")
	# Cross bracing.
	for sx in [-1.0, 1.0]:
		solid(c + Vector3(sx * 7.2, deck_y * 0.55, 0), Vector3(1.1, 0.5, 11.0), "metal_rust")
	for sz in [-1.0, 1.0]:
		solid(c + Vector3(0, deck_y * 0.55, sz * 5.4), Vector3(14.6, 0.5, 1.1), "metal_rust")

	# Deck slab.
	solid(c + Vector3(0, deck_y + 0.25, 0), size, "grate")
	deco(c + Vector3(0, deck_y + 0.52, 0), Vector3(size.x - 0.4, 0.04, size.z - 0.4), "snow")

	# Parapet with two stair gaps on the south edge.
	for sx in [-1.0, 1.0]:
		solid(c + Vector3(sx * (size.x * 0.5 - 0.15), deck_y + 0.95, 0), Vector3(0.3, 0.9, size.z), "metal_panel")
	solid(c + Vector3(0, deck_y + 0.95, -(size.z * 0.5 - 0.15)), Vector3(size.x, 0.9, 0.3), "metal_panel")
	# South edge split into two stubs so the stairs can land.
	for sx in [-1.0, 1.0]:
		solid(c + Vector3(sx * (size.x * 0.30 + 2.0), deck_y + 0.95, size.z * 0.5 - 0.15), Vector3(3.4, 0.9, 0.3), "metal_panel")

	# Ramps: walkable ramps, not stairs, because CharacterBody3D handles ramps
	# far more predictably at sprint speed than stepped geometry. The south ramp
	# is pushed off the spawn axis (x offset) so it does not slice across the
	# player's opening view.
	_ramp(c + Vector3(6.5, 0, size.z * 0.5 + 3.2), Vector3(4.4, 0.4, 7.6), deck_y + 0.5)
	# Side ramp on the west for a second route up.
	_ramp(c + Vector3(-size.x * 0.5 - 4.2, 0, 0), Vector3(8.4, 0.4, 5.0), deck_y + 0.5, true)

	# Under-deck: the legs and the roof make this a real shortcut with a real
	# cost (you cannot see the deck above you).
	deco(c + Vector3(0, deck_y - 0.05, 0), Vector3(size.x - 1.0, 0.06, size.z - 1.0), "metal_dark")
	for i in 4:
		deco(c + Vector3(0, deck_y - 0.2, -6.0 + i * 4.0), Vector3(size.x - 1.5, 0.1, 0.18), "metal_rust")

	# Railing lights along the parapet.
	for i in 9:
		var x := -8.0 + i * 2.0
		deco(c + Vector3(x, deck_y + 1.4, -size.z * 0.5 + 0.16), Vector3(0.16, 0.16, 0.16), "emissive_cyan")


func _ramp(pos: Vector3, size: Vector3, rise: float, side: bool = false) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh("box", size)
	mi.material_override = MaterialLibrary.get_material("grate")
	mi.position = pos + Vector3(0, rise * 0.5, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# Rotation: a ramp is a box tilted about its short axis. CharacterBody3D
	# walk on this reliably up to 45 degrees.
	var angle := -atan2(rise, size.z) if not side else 0.0
	if side:
		mi.rotation.z = atan2(rise, size.x)
	else:
		mi.rotation.x = angle
	_prop_root.add_child(mi)

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	col.position = mi.position
	if side:
		col.rotation.z = mi.rotation.z
	else:
		col.rotation.x = mi.rotation.x
	_static_body.add_child(col)

	# No decorative side rails on ramps. The previous rail offset placed a 7.6 m
	# slab 1.2 m in front of the camera at spawn, which rendered as a giant
	# diagonal band across the screen — a real bug caught by screenshot review.


## Two enterable buildings. Interiors are the only places to break contact, so
## a player can retreat, reload, and re-engage instead of dying in the open.
func _build_side_buildings() -> void:
	_bunker(Vector3(-16, 0, 4), Vector3(11.0, 4.4, 12.0), "WEST")
	_bunker(Vector3(17, 0, -2), Vector3(10.0, 4.6, 13.0), "EAST")

func _bunker(base: Vector3, dim: Vector3, tag: String) -> void:
	var w := dim.x
	var h := dim.y
	var d := dim.z
	# Floor and roof.
	solid(base + Vector3(0, 0.2, 0), Vector3(w, 0.4, d), "grate")
	solid(base + Vector3(0, h, 0), Vector3(w + 0.6, 0.5, d + 0.6), "concrete")
	deco(base + Vector3(0, h + 0.32, 0), Vector3(w + 0.7, 0.16, d + 0.7), "snow")

	# Walls with doorway gaps: build each wall as two stubs plus a lintel so the
	# opening is real geometry, not a hole punched in a box.
	var t := 0.5
	_wall_with_door(base, Vector3(0, 0, -d * 0.5), w, h, t, 1.6, tag, "accent_cyan")
	_wall_with_door(base, Vector3(0, 0, d * 0.5), w, h, t, 1.6, tag, "accent_cyan")
	_wall_solid(base + Vector3(-w * 0.5, 0, 0), Vector3(t, h, d))
	_wall_solid(base + Vector3(w * 0.5, 0, 0), Vector3(t, h, d))

	# Interior: a U of half-height cover so the room is not an empty box.
	solid(base + Vector3(-w * 0.22, 0.95, 0), Vector3(1.2, 1.5, d * 0.45), "concrete_dark")
	solid(base + Vector3(w * 0.22, 0.95, -d * 0.2), Vector3(1.2, 1.5, d * 0.45), "concrete_dark")
	solid(base + Vector3(0, 0.75, d * 0.28), Vector3(w * 0.42, 1.1, 1.0), "metal_panel")
	# Ammo crate inside — a reason to enter.
	_crate(base + Vector3(-w * 0.3, 0, -d * 0.28), "accent_orange")

	# Roof lights inside (unshadowed so the room is readable).
	for i in 2:
		var lz := base.z - d * 0.22 + i * d * 0.44
		var light := OmniLight3D.new()
		light.position = Vector3(base.x, h - 0.4, lz)
		light.light_color = Color(1.0, 0.94, 0.84)
		light.light_energy = 1.6
		light.omni_range = 8.0
		light.shadow_enabled = false
		_prop_root.add_child(light)
		deco(Vector3(base.x, h - 0.16, lz), Vector3(1.4, 0.1, 0.5), "emissive_white")

	_sign(base + Vector3(w * 0.5 + 0.3, h - 1.2, 0), tag, 1.3)


func _wall_solid(centre: Vector3, dim: Vector3) -> void:
	solid(centre, dim, "metal_panel")


func _wall_with_door(base: Vector3, offset: Vector3, width: float, height: float, thick: float, door_w: float, tag: String, accent: String) -> void:
	var half_gap := door_w * 0.5
	var seg := (width - door_w) * 0.5
	for s in [-1.0, 1.0]:
		var seg_c := base + offset + Vector3(s * (half_gap + seg * 0.5), height * 0.5, 0)
		solid(seg_c, Vector3(seg, height, thick), "metal_panel")
	# Lintel over the door keeps the wall readable as a single piece.
	var lintel_h := maxf(0.5, height - 2.4)
	solid(base + offset + Vector3(0, 2.4 + lintel_h * 0.5, 0), Vector3(door_w + 0.6, lintel_h, thick), "metal_dark")
	deco(base + offset + Vector3(0, 2.42, 0), Vector3(door_w, 0.1, 0.08), accent)


func _build_corridors() -> void:
	# Elevated catwalk linking the two bunkers across the west lane. It gives
	# the map verticality in a second place without duplicating the central deck.
	var y := 3.4
	var from := Vector3(-16, y, -2.0)
	var to := Vector3(-16, y, 22.0)
	var len := from.distance_to(to)
	var mid := from.lerp(to, 0.5)
	solid(mid, Vector3(2.6, 0.35, len), "grate")
	for i in int(len / 6.0) + 1:
		var z := from.z + i * 6.0
		if z > to.z:
			break
		cylinder(Vector3(from.x, 0, z), 0.28, y, "metal_rust", 10)
	# Railings.
	for s in [-1.0, 1.0]:
		deco(Vector3(from.x + s * 1.25, y + 0.65, mid.z), Vector3(0.08, 0.08, len), "metal_dark")
		deco(Vector3(from.x + s * 1.25, y + 0.75, mid.z), Vector3(0.06, 0.03, len), "emissive_cyan")
	# The walkway from the deck's north edge, kept on the far side of the map so
	# it never crosses the spawn-to-centre sight line.
	_ramp(Vector3(from.x + 4.6, 0, from.z + 1.0), Vector3(6.0, 0.3, 7.2), y, true)


## Cover field: deliberate spacing. Sprint covers ~10.4 m/s, so a 6-9 m gap is
## one deliberate commitment, and a 12 m gap is two.
func _build_cover_field() -> void:
	var covers := [
		# lane blockers
		[Vector3(-6.5, 0, 7.0), Vector3(2.4, 1.3, 2.4), "concrete"],
		[Vector3(6.0, 0, 8.0), Vector3(2.6, 1.4, 2.2), "concrete"],
		[Vector3(-8.0, 0, 13.0), Vector3(3.2, 1.1, 1.8), "metal_panel"],
		[Vector3(9.0, 0, 3.0), Vector3(2.0, 1.5, 2.0), "concrete"],
		[Vector3(-9.5, 0, -1.0), Vector3(2.2, 1.2, 2.6), "grate"],
		[Vector3(11.5, 0, -12.0), Vector3(2.8, 1.3, 2.4), "concrete"],
		[Vector3(-13.0, 0, -10.0), Vector3(2.4, 1.45, 2.2), "metal_panel"],
		[Vector3(3.0, 0, -15.0), Vector3(3.6, 1.15, 1.6), "grate"],
		[Vector3(-3.0, 0, -20.0), Vector3(2.2, 1.35, 2.4), "concrete"],
		[Vector3(15.0, 0, 12.0), Vector3(2.6, 1.2, 2.8), "concrete"],
		[Vector3(-19.0, 0, 11.0), Vector3(2.2, 1.3, 2.2), "metal_panel"],
		[Vector3(20.0, 0, -9.0), Vector3(3.0, 1.1, 2.0), "grate"],
		[Vector3(-25.0, 0, -6.0), Vector3(2.4, 1.5, 2.4), "concrete"],
		[Vector3(26.0, 0, 6.0), Vector3(2.2, 1.25, 2.6), "metal_panel"],
		[Vector3(-7.0, 0, 24.0), Vector3(3.4, 1.15, 2.0), "grate"],
		[Vector3(8.0, 0, 24.0), Vector3(3.0, 1.3, 2.2), "concrete"],
	]
	for c: Array in covers:
		var pos: Vector3 = c[0]
		# Never build inside the spawn apron: the audit proved a wall two metres
		# in front of the spawn point is what made the opening frame unreadable.
		if in_spawn_corridor(pos):
			continue
		var size: Vector3 = c[1]
		var mat: String = c[2]
		solid(pos + Vector3(0, size.y * 0.5, 0), size, mat)
		deco(pos + Vector3(0, size.y + 0.07, 0), Vector3(size.x + 0.12, 0.14, size.z + 0.12), "snow")

	# Crates: low cover you can shoot over, and a visual rhythm along the lanes.
	var crates := [
		Vector3(-4.0, 0, 4.0), Vector3(6.5, 0, -3.0), Vector3(-12.0, 0, 3.0),
		Vector3(12.0, 0, 7.0), Vector3(-1.0, 0, -9.0), Vector3(18.0, 0, 3.0),
		Vector3(-18.0, 0, -2.0), Vector3(2.0, 0, 18.0), Vector3(-6.0, 0, -16.0),
		Vector3(13.0, 0, -18.0), Vector3(-22.0, 0, 15.0), Vector3(24.0, 0, -14.0),
	]
	for i in crates.size():
		var c: Vector3 = crates[i]
		if in_spawn_corridor(c):
			continue
		_crate(c, "accent_orange" if i % 3 == 0 else "metal_rust")


func _crate(pos: Vector3, accent: String) -> void:
	var h := 1.15
	solid(pos + Vector3(0, h * 0.5, 0), Vector3(1.5, h, 1.5), "metal_panel")
	deco(pos + Vector3(0, h + 0.04, 0), Vector3(1.6, 0.08, 1.6), "snow")
	deco(pos + Vector3(0, h * 0.55, 0), Vector3(1.54, 0.16, 1.54), accent)
	deco(pos + Vector3(0, h * 0.25, 0), Vector3(1.54, 0.07, 1.54), "metal_dark")


func _build_details() -> void:
	# Light poles marking the lanes. They double as silhouette clutter that
	# breaks up a player's read of the arena floor.
	var poles := [
		Vector3(-11, 0, 14), Vector3(11, 0, 14), Vector3(-11, 0, -14), Vector3(11, 0, -14),
		Vector3(-28, 0, 0), Vector3(28, 0, 0), Vector3(0, 0, 30), Vector3(0, 0, -30),
	]
	for p: Vector3 in poles:
		cylinder(p + Vector3(0, 2.7, 0), 0.14, 5.4, "metal_dark", 8, true)
		deco(p + Vector3(0, 5.5, 0), Vector3(0.7, 0.14, 0.7), "emissive_white")
		var l := OmniLight3D.new()
		l.position = p + Vector3(0, 5.4, 0)
		l.light_color = Color(1.0, 0.9, 0.72)
		l.light_energy = 2.2
		l.omni_range = 13.0
		l.shadow_enabled = false
		_prop_root.add_child(l)

	# Snow drift ridges along the outer berm (visual depth, not obstacles).
	for i in 26:
		var a := TAU * float(i) / 26.0
		var r := 43.0 + sin(i * 1.7) * 2.0
		var p := Vector3(sin(a) * r, 0, cos(a) * r)
		var s := 3.4 + sin(i * 2.1) * 1.6
		deco(p + Vector3(0, 0.5, 0), Vector3(s, 1.0, s * 0.8), "snow")

	# Ground cables between the blocks — cheap, adds scale cues.
	for i in 3:
		var z := -12.0 + i * 11.0
		deco(Vector3(0, 0.19, z), Vector3(40.0, 0.06, 0.14), "metal_dark")


func _build_lighting_props() -> void:
	# Interior accent emitters on the plant, so the far end of the map has a
	# readable focal point instead of falling into fog.
	deco(Vector3(4, 8.2, -31.2), Vector3(18.0, 0.24, 0.2), "emissive_orange")
	deco(Vector3(4, 5.4, -31.2), Vector3(18.0, 0.14, 0.16), "emissive_cyan")


func _sign(pos: Vector3, text: String, width: float) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = 96
	lbl.pixel_size = 0.006
	lbl.modulate = Color(1, 1, 1)
	lbl.outline_size = 24
	lbl.outline_modulate = Color(0.05, 0.08, 0.11, 0.85)
	lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	lbl.position = pos
	lbl.no_depth_test = false
	lbl.rotation.y = PI
	_prop_root.add_child(lbl)


# ----------------------------------------------------------------------------
# Gameplay data
# ----------------------------------------------------------------------------

## The spawn apron is a no-build zone: cover inside it made the first frame of
## every match read as "a wall two metres ahead". The layout audit measured this.
func in_spawn_corridor(pos: Vector3) -> bool:
	var dx := absf(pos.x)
	var forward := spawn_point.z - pos.z
	return dx < 6.0 and forward > -4.0 and forward < 20.0


func _build_zones() -> void:
	# Three rotating capture points: one in the open near spawn, one under the
	# distances make the rotation readable.
	zones = [
		{"position": Vector3(0, 0.0, 14.0), "radius": 4.6, "name": "A · 补给场"},
		{"position": Vector3(-14.0, 0.0, -12.0), "radius": 4.4, "name": "B · 检修坑"},
		{"position": Vector3(19.0, 0.0, -13.0), "radius": 4.2, "name": "C · 冷却塔"},
	]
	zones[1]["position"] = Vector3(-8.0, 0.0, -14.0)


func _build_enemy_spawns() -> void:
	enemy_spawn_points = [
		Vector3(-30, 0, -30), Vector3(30, 0, -30), Vector3(-32, 0, 28),
		Vector3(30, 0, 30), Vector3(4, 0, -30), Vector3(-16, 0, -18),
		Vector3(20, 0, -16), Vector3(-20, 0, 16), Vector3(18, 0, 18),
		Vector3(0, 0, -28), Vector3(-34, 0, 0), Vector3(34, 0, 2),
	]


## Bake the navmesh once at load. Enemies re-path constantly but never rebuild.
func _bake_navigation() -> void:
	_nav_region = NavigationRegion3D.new()
	_nav_region.name = "Navigation"
	add_child(_nav_region)

	var nm := NavigationMesh.new()
	# agent_radius / agent_height are rounded to whole voxels internally, so
	# pick values that are exact multiples of the cell size to avoid a
	# precision warning on every bake.
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_radius = 0.5
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.5
	nm.agent_max_slope = 46.0
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	# SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN + the "nav_source" group is the only
	# mode that reliably reaches colliders owned by a separate StaticBody3D.
	# ROOT_NODE_CHILDREN would parse the region node itself, which is empty.
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nm.geometry_source_group_name = "nav_source"
	nm.filter_baking_aabb = AABB(Vector3(-50, -1, -50), Vector3(100, 30, 100))
	_nav_region.navigation_mesh = nm

	# Parsing must run after the colliders exist. The level builds synchronously
	# so a single bake here is correct.
	# Colliders must exist in the tree before the bake can see them, and the
	# region's map is synchronised on the following frame.
	await get_tree().process_frame
	await get_tree().process_frame
	_nav_region.bake_navigation_mesh(false)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var count := 0
	if _nav_region.navigation_mesh:
		count = _nav_region.navigation_mesh.get_polygon_count()
	if count == 0:
		push_warning("Navigation bake produced no polygons — enemies will fall back to direct movement.")
	else:
		print("[level] navmesh baked: %d polygons" % count)


func get_spawn_transform() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, spawn_yaw), spawn_point)


## Safe spawn candidates for modes. Kept away from the player spawn point so a
## wave cannot land in the player's lap.
func pick_spawn_position(avoid: Vector3, min_distance: float = 18.0) -> Vector3:
	var candidates := enemy_spawn_points.duplicate()
	candidates.shuffle()
	for c: Vector3 in candidates:
		if c.distance_to(avoid) >= min_distance:
			return c
	return candidates[0] if candidates.size() > 0 else Vector3(0, 1, -20)
