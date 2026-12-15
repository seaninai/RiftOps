extends Node
## Targeted physics probe. Answers "why does the capsule not move" with numbers
## instead of guesses. Runs only when `--probe` is passed.

func _ready() -> void:
	var active := false
	for a in OS.get_cmdline_user_args():
		if a == "--probe":
			active = true
	if not active:
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")


func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var root_scene := get_tree().current_scene
	var d: GameDirector = root_scene.get_node_or_null("Director")
	if d == null:
		print("[probe] no director")
		get_tree().quit(1)
		return
	d.start_match(3, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var p := d.player
	print("[probe] player pos=", p.global_position, " in_tree=", p.is_inside_tree())
	print("[probe] collision_layer=", p.collision_layer, " mask=", p.collision_mask)
	var body := p.get_node_or_null("Body")
	print("[probe] Body=", body, " shape=", (body as CollisionShape3D).shape if body else "none")
	if body is CollisionShape3D:
		var cap := (body as CollisionShape3D).shape as CapsuleShape3D
		print("[probe] capsule height=", cap.height, " radius=", cap.radius, " disabled=", (body as CollisionShape3D).disabled)
	print("[probe] is_on_floor=", p.is_on_floor(), " on_wall=", p.is_on_wall(), " colliders=", p.get_slide_collision_count())

	print("[probe] --- try straight move_and_slide ---")
	for i in 5:
		p.velocity = Vector3(0, -2.0, -6.2)
		p.move_and_slide()
		await get_tree().physics_frame
		print("[probe] step ", i, " pos=", p.global_position, " vel=", p.velocity,
			" slides=", p.get_slide_collision_count(), " on_floor=", p.is_on_floor())
		if p.get_slide_collision_count() > 0:
			var c := p.get_slide_collision(0)
			print("[probe]   collision with ", c.get_collider(), " normal=", c.get_normal())

	print("[probe] --- world colliders near spawn ---")
	var space := p.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p.global_position + Vector3(0, 0.5, 0), p.global_position + Vector3(0, -3, 0), 1)
	var hit := space.intersect_ray(q)
	print("[probe] ray down -> ", hit.get("collider"), " at ", hit.get("position"))

	print("[probe] --- enemy ray test ---")
	var e: EnemyUnit = d.spawn_enemy("skirmisher", p.global_position + Vector3(0, 0, -6.0)) as EnemyUnit
	await get_tree().physics_frame
	await get_tree().physics_frame
	print("[probe] enemy pos=", e.global_position, " layer=", e.collision_layer)
	print("[probe] enemy hitbox_body layer=", e.hitbox_body.collision_layer, " monitorable=", e.hitbox_body.monitorable,
		" meta=", e.hitbox_body.get_meta("enemy", null) != null)
	var from := p.get_eye_position()
	var to := e.global_position + Vector3(0, e.body_height * 0.5, 0)
	var q2 := PhysicsRayQueryParameters3D.create(from, to, WeaponManager.MASK_SHOOT)
	q2.collide_with_areas = true
	q2.collide_with_bodies = true
	var h2 := space.intersect_ray(q2)
	print("[probe] mask=", WeaponManager.MASK_SHOOT, " from=", from, " to=", to)
	print("[probe] hit=", h2.get("collider"), " at ", h2.get("position"))
	print("[probe] PROBE DONE")
	get_tree().quit(0)
