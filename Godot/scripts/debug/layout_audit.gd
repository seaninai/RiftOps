extends Node
## Spatial layout auditor. Scans the generated level for colliders overlapping
## the spawn point and prints every collider footprint near it, so layout bugs
## are found by measurement instead of by guessing at coordinates.

func _ready() -> void:
	var active := false
	for a in OS.get_cmdline_user_args():
		if a == "--audit":
			active = true
	if not active:
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")


func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var rs := get_tree().current_scene
	var d: GameDirector = rs.get_node_or_null("Director")
	var level: LevelBuilder = rs.get_node_or_null("Director/Level")
	if d == null or level == null:
		print("[audit] missing nodes")
		get_tree().quit(1)
		return

	var spawn := level.spawn_point
	print("[audit] spawn_point=", spawn)
	print("[audit] total static colliders=", _count_shapes(level.get_node("World/Collision")))

	# Report overlaps with the player capsule against the real physics world.
	d.start_match(3, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var p := d.player
	print("[audit] player pos=", p.global_position, " on_floor=", p.is_on_floor(),
		" on_wall=", p.is_on_wall(), " colliders=", p.get_slide_collision_count())

	# Sweep a disc around the spawn at capsule height.
	print("[audit] --- probing spawn area (0.5m grid, radius 6m) ---")
	var blocked := 0
	var total := 0
	var space := p.get_world_3d().direct_space_state
	for gx in range(-12, 13):
		for gz in range(-12, 13):
			var x := spawn.x + gx * 0.5
			var z := spawn.z + gz * 0.5
			total += 1
			var q := PhysicsRayQueryParameters3D.create(
				Vector3(x, 2.0, z), Vector3(x, 0.2, z), 1)
			if not space.intersect_ray(q).is_empty():
				var hit := space.intersect_ray(q)
				# Only count hits whose surface is above the floor plane.
				if (hit["position"] as Vector3).y > 0.3:
					blocked += 1
					if blocked <= 12:
						print("[audit]   blocked at (%.1f, %.1f) surface_y=%.2f" % [x, z, (hit["position"] as Vector3).y])
	print("[audit] blocked cells=%d / %d" % [blocked, total])

	# Which static collider owns the cell the player is standing in?
	var q2 := PhysicsRayQueryParameters3D.create(
		Vector3(spawn.x, 4.0, spawn.z), Vector3(spawn.x, -1.0, spawn.z), 1)
	q2.collide_with_areas = false
	var down := space.intersect_ray(q2)
	print("[audit] column at spawn hits ", down.get("collider"), " at ", down.get("position"))

	# Dump the nearest collider footprints by reading the collision shapes.
	print("[audit] --- colliders within 8m of spawn ---")
	for col in level.get_node("World/Collision").get_children():
		if not col is CollisionShape3D:
			continue
		var cs := col as CollisionShape3D
		if not cs.shape is BoxShape3D:
			continue
		var box := cs.shape as BoxShape3D
		var c := cs.position
		var half := box.size * 0.5
		# Distance from the spawn to the box on XZ.
		var dx := maxf(0.0, absf(spawn.x - c.x) - half.x)
		var dz := maxf(0.0, absf(spawn.z - c.z) - half.z)
		var dist := Vector2(dx, dz).length()
		if dist < 8.0:
			print("[audit]   box centre=(%.1f,%.1f,%.1f) size=(%.1f,%.1f,%.1f) dist=%.2f" % [
				c.x, c.y, c.z, box.size.x, box.size.y, box.size.z, dist])

	print("[audit] AUDIT DONE")
	get_tree().quit(0)


func _count_shapes(node: Node) -> int:
	var n := 0
	if node is CollisionShape3D:
		n += 1
	for c in node.get_children():
		n += _count_shapes(c)
	return n
