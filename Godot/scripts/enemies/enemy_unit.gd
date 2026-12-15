class_name EnemyUnit
extends CharacterBody3D
## Base enemy. Builds its own node tree in code so no .tscn has to be maintained
## by hand — the same archetype scene can spawn three different silhouettes.
##
## Subclasses set `archetype` and override `build_body()` / attack behaviour:
##   * Skirmisher (侦察机)  — fast, fragile, rushes and flanks
##   * Bruiser    (重装机)  — slow, tanky, charges and slams
##   * Sentinel   (哨戒机)  — keeps distance, telegraphs a charged shot
##
## Invariants enforced here (see AGENTS.md):
##   * Attacks re-check line of sight at the moment of firing, so cover works.
##   * Movement always goes through move_and_slide, so a stale navmesh can
##     never teleport a unit through a wall.
##   * The head hitbox is a real collider on layer 4, so headshots are physics
##     hits rather than height comparisons against the player camera.

signal died(unit: Node, position: Vector3, critical: bool)

enum State { IDLE, SEARCH, CHASE, FLANK, ATTACK, REPOSITION, STAGGER, DEAD }

const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_ENEMY := 3
const LAYER_HITBOX := 4

# --- Stats (overridden per archetype) ---------------------------------
var display_name := "侦察机"
var max_health := 100.0
var move_speed := 3.4
var flank_speed := 5.2
var attack_range := 16.0
var prefer_range := 9.0
var attack_damage := 8.0
var attack_cooldown := 1.35
var attack_windup := 0.42
var stagger_resistance := 0.0
var body_radius := 0.44
var body_height := 1.52
var score_value := 100
var accent := Color(0.86, 0.26, 0.18)

# --- Behaviour tuning -------------------------------------------------
var sight_range := 62.0
var lose_sight_time := 4.5
var flank_interval := 3.4
var reposition_chance := 0.30
var accuracy := 0.72
var aggression := 1.0

var health := 0.0
var state: State = State.IDLE
var alive_ := true
var target: Node3D

# Built in _ready().
var nav: NavigationAgent3D
var model: Node3D
var anim_root: Node3D
var muzzle: Marker3D
var hitbox_body: Area3D
var hitbox_head: Area3D
var _legs: Array[Node3D] = []
var _mats: Array[StandardMaterial3D] = []

var _state_time := 0.0
var _attack_timer := 0.0
var _windup_end := 0.0
var _lost_sight := 999.0
var _last_seen := Vector3.ZERO
var _stagger_time := 0.0
var _flank_side := 1
var _repath := 0.0
var _flash := 0.0
var _death_time := 0.0
var _velocity_y := 0.0
var _anim_phase := 0.0
var _charge_glow := 0.0


func _ready() -> void:
	health = max_health
	add_to_group("enemy")
	collision_layer = 1 << (LAYER_ENEMY - 1)
	collision_mask = (1 << (LAYER_WORLD - 1)) | (1 << (LAYER_PLAYER - 1)) | (1 << (LAYER_ENEMY - 1))
	floor_stop_on_slope = true
	_build_nodes()
	_last_seen = global_position


func _build_nodes() -> void:
	# Body collider.
	var body_col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.height = maxf(body_height, 0.8)
	capsule.radius = body_radius
	body_col.shape = capsule
	# The capsule origin is the Y the enemy is spawned at, so raise it by half its
	# height. Without this the unit spawns half-buried and falls through the level.
	body_col.position = Vector3(0.0, capsule.height * 0.5, 0.0)
	body_col.name = "Body"
	add_child(body_col)

	# Hull visual.
	model = Node3D.new()
	model.name = "Model"
	add_child(model)

	anim_root = Node3D.new()
	anim_root.name = "AnimRoot"
	model.add_child(anim_root)
	build_body()

	muzzle = Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0.0, body_height * 0.82, body_radius + 0.30)
	anim_root.add_child(muzzle)

	# Hitboxes: a body box and a head sphere on their own layer so the weapon
	# raycast can tell them apart without inspecting geometry.
	hitbox_body = _make_hitbox("HitBody", false)
	hitbox_head = _make_hitbox("HitHead", true)

	nav = NavigationAgent3D.new()
	nav.name = "NavigationAgent3D"
	nav.path_desired_distance = 0.55
	nav.target_desired_distance = 0.85
	nav.radius = body_radius
	nav.height = body_height
	nav.avoidance_enabled = true
	nav.neighbor_distance = 6.0
	nav.max_neighbors = 8
	nav.time_horizon_agents = 0.6
	add_child(nav)

	_cache_materials()


func _make_hitbox(node_name: String, is_head: bool) -> Area3D:
	var area := Area3D.new()
	area.name = node_name
	area.collision_layer = 1 << (LAYER_HITBOX - 1)
	area.collision_mask = 0
	area.monitorable = true
	area.monitoring = false
	# The weapon raycast reads these two bits of metadata to tell a body hit
	# from a head hit and to reach the owning enemy. Without them the ray
	# resolves to a bare Area3D and every shot would read as a miss.
	area.set_meta("enemy", self)
	area.set_meta("critical", is_head)
	var col := CollisionShape3D.new()
	if is_head:
		var sphere := SphereShape3D.new()
		sphere.radius = body_radius * 0.95
		col.shape = sphere
		col.position = Vector3(0.0, body_height + body_radius * 0.45, 0.0)
	else:
		var box := BoxShape3D.new()
		box.size = Vector3(body_radius * 1.9, body_height, body_radius * 1.9)
		col.shape = box
		col.position = Vector3(0.0, body_height * 0.5, 0.0)
	area.add_child(col)
	anim_root.add_child(area)
	return area


## Override per archetype. Build the hull out of the shared primitives below so
## all three silhouettes look like they belong to the same faction.
func build_body() -> void:
	_plate(Vector3(0, body_height * 0.55, 0), Vector3(0.62, 0.78, 0.46), Color(0.16, 0.21, 0.29))
	_plate(Vector3(0, body_height * 0.95, 0.03), Vector3(0.44, 0.36, 0.40), Color(0.23, 0.28, 0.36))
	_visor(Vector3(0, body_height * 0.95, 0.21), Vector3(0.30, 0.10, 0.05))
	_make_legs(0.18)


## --- Shared construction helpers -------------------------------------

func _materials(hi: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.30, 0.34, 0.40)
	m.metallic = 0.55 if hi else 0.35
	m.roughness = 0.42 if hi else 0.62
	return m


func _plate(pos: Vector3, size: Vector3, color: Color, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = 0.62
	mat.roughness = 0.38
	mi.set_surface_override_material(0, mat)
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	anim_root.add_child(mi)
	return mi


func _visor(pos: Vector3, size: Vector3, glow: Color = Color(-1, 0, 0)) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = accent
	mat.metallic = 0.1
	mat.roughness = 0.25
	mat.emission_enabled = true
	mat.emission = accent
	mat.emission_energy_multiplier = 2.4
	mi.set_surface_override_material(0, mat)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	anim_root.add_child(mi)
	return mi


func _make_legs(spread: float) -> void:
	for i in 2:
		var leg := Node3D.new()
		leg.name = "Leg%d" % i
		leg.position = Vector3(spread * (1 if i == 0 else -1), body_height * 0.34, 0.0)
		var thigh := _plate(Vector3(0, -body_height * 0.18, 0), Vector3(0.16, body_height * 0.36, 0.18), Color(0.14, 0.18, 0.25))
		thigh.reparent(leg, false)
		var foot := _plate(Vector3(0, -body_height * 0.34, 0.04), Vector3(0.20, 0.10, 0.30), Color(0.10, 0.13, 0.19))
		foot.reparent(leg, false)
		anim_root.add_child(leg)
		_legs.append(leg)


func _cache_materials() -> void:
	_mats.clear()
	_collect_materials(model)


func _collect_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var mat := mi.get_active_material(0)
		if mat is StandardMaterial3D:
			var dup := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			dup.emission_enabled = true
			dup.emission = Color(1.0, 0.36, 0.28)
			dup.emission_energy_multiplier = 0.0
			mi.set_surface_override_material(0, dup)
			_mats.append(dup)
	for c in node.get_children():
		_collect_materials(c)


# ----------------------------------------------------------------------------
# Damage entry point (weapon raycast)
# ----------------------------------------------------------------------------

func take_hit(amount: float, hit_position: Vector3, critical: bool) -> bool:
	if not alive_:
		return false
	health -= amount
	_flash = 1.0
	EventBus.enemy_damaged.emit(self, amount, hit_position, critical)
	if health <= 0.0:
		_die(critical)
		return true
	if critical or randf() < 0.35 * (1.0 - stagger_resistance):
		_enter_stagger(0.20 if critical else 0.13)
	return false


func _enter_stagger(duration: float) -> void:
	if state == State.DEAD:
		return
	_stagger_time = maxf(_stagger_time, duration)
	if state == State.ATTACK:
		_windup_end = 0.0
		_attack_timer = attack_cooldown * 0.85


func _die(critical: bool) -> void:
	if not alive_:
		return
	alive_ = false
	state = State.DEAD
	_death_time = 0.0
	if has_node("Body"):
		(get_node("Body") as CollisionShape3D).set_deferred("disabled", true)
	hitbox_body.set_deferred("monitorable", false)
	hitbox_head.set_deferred("monitorable", false)
	nav.avoidance_enabled = false
	nav.set_deferred("target_position", global_position)
	AudioDirector.play_at("enemy_die", global_position, 0.0, randf_range(-0.1, 0.1))
	died.emit(self, global_position + Vector3(0, body_height * 0.6, 0), critical)


func get_eye_position() -> Vector3:
	return global_position + Vector3(0.0, body_height * 0.92, 0.0)


func is_alive() -> bool:
	return alive_


# ----------------------------------------------------------------------------
# Per-tick
# ----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		_tick_death(delta)
		return
	if not alive_:
		return

	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 5.0)
		var e := _flash * 3.2
		for m in _mats:
			m.emission_energy_multiplier = e

	_tick_charge_glow(delta)

	if _stagger_time > 0.0:
		_stagger_time -= delta
		velocity.x = 0.0
		velocity.z = 0.0
		_apply_gravity(delta)
		move_and_slide()
		_animate(delta, 0.0)
		return

	_state_time += delta
	_attack_timer = maxf(0.0, _attack_timer - delta)

	var sight := false
	var dist := 9999.0
	var to_target := Vector3.ZERO
	var valid := is_instance_valid(target)
	if valid:
		to_target = target.global_position - global_position
		dist = Vector2(to_target.x, to_target.z).length()
		sight = dist <= sight_range and _has_line_of_sight()

	if sight:
		_lost_sight = 0.0
		_last_seen = target.global_position
	else:
		_lost_sight += delta

	_face_target(delta, to_target)

	if not valid or _lost_sight > lose_sight_time:
		if state != State.IDLE and state != State.SEARCH:
			_set_state(State.SEARCH)
	elif state != State.ATTACK:
		_decide(sight, dist)

	_act(delta, sight, dist, valid)


func _tick_charge_glow(delta: float) -> void:
	if _charge_glow <= 0.0:
		return
	_charge_glow = maxf(0.0, _charge_glow - delta * 2.2)
	if muzzle:
		muzzle.scale = Vector3.ONE * (1.0 + _charge_glow * 1.8)


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		_velocity_y = maxf(-30.0, _velocity_y - 21.0 * delta)
	else:
		_velocity_y = -2.0
	velocity.y = _velocity_y


func _decide(sight: bool, dist: float) -> void:
	if _stagger_time > 0.0:
		return
	if sight and dist <= attack_range and _attack_timer <= 0.0:
		_set_state(State.ATTACK)
		return
	if sight and dist < prefer_range * 0.50:
		if state != State.REPOSITION:
			_set_state(State.REPOSITION)
		return
	if sight and dist > attack_range * 1.05:
		if state != State.CHASE:
			_set_state(State.CHASE)
		return
	if not sight:
		if state != State.CHASE:
			_set_state(State.CHASE)
		return
	# In the comfortable band: occasionally flank so squads spread out.
	if _state_time > flank_interval / maxf(aggression, 0.2):
		if state != State.FLANK and randf() < 0.55:
			_flank_side = 1 if randf() < 0.5 else -1
			_set_state(State.FLANK)


func _set_state(s: State) -> void:
	if state == s:
		return
	state = s
	_state_time = 0.0
	_repath = 0.0
	if s == State.ATTACK:
		_begin_attack()
	elif s == State.SEARCH:
		nav.target_position = _last_seen


func _begin_attack() -> void:
	_windup_end = Time.get_ticks_msec() + int(attack_windup * 1000.0)
	AudioDirector.play_at("enemy_charge", global_position, -7.0)
	_charge_glow = 1.0


func _act(delta: float, sight: bool, dist: float, valid: bool) -> void:
	match state:
		State.IDLE:
			_apply_gravity(delta)
			velocity.x = 0.0
			velocity.z = 0.0
			move_and_slide()
			_animate(delta, 0.0)
		State.SEARCH:
			_move_towards(_last_seen, move_speed * 0.75, delta)
			if _state_time > 6.0:
				_set_state(State.IDLE)
		State.CHASE:
			_move_towards(_last_seen if not sight else target.global_position, move_speed, delta)
		State.FLANK:
			_move_towards(_flank_point(), flank_speed, delta)
			if _state_time > 2.4:
				_set_state(State.CHASE)
		State.REPOSITION:
			_move_towards(_retreat_point(), move_speed, delta)
			if _state_time > 1.7:
				_set_state(State.CHASE)
		State.ATTACK:
			velocity.x = 0.0
			velocity.z = 0.0
			_apply_gravity(delta)
			move_and_slide()
			_animate(delta, 0.0)
			if _windup_end > 0.0 and Time.get_ticks_msec() >= _windup_end:
				_windup_end = 0.0
				# Sight is re-checked here, at the moment of firing, so stepping
				# behind cover genuinely protects the player.
				if valid and _has_line_of_sight():
					_fire()
					_attack_timer = attack_cooldown
					_set_state(State.REPOSITION if randf() < reposition_chance else State.CHASE)
				else:
					_attack_timer = 0.40
					_set_state(State.CHASE)


func _move_towards(goal: Vector3, speed: float, delta: float) -> void:
	_repath -= delta
	if _repath <= 0.0:
		nav.target_position = goal
		_repath = 0.30

	var dir := Vector3.ZERO
	if not nav.is_navigation_finished():
		var next := nav.get_next_path_position()
		dir = next - global_position
		dir.y = 0.0
		if dir.length() > 0.05:
			dir = dir.normalized()
		else:
			dir = Vector3.ZERO
	else:
		var flat := goal - global_position
		flat.y = 0.0
		if flat.length() > 0.25:
			dir = flat.normalized()

	dir += _separation() * 0.55
	if dir.length() > 1.0:
		dir = dir.normalized()

	var k := 1.0 - exp(-13.0 * delta)
	velocity.x = lerpf(velocity.x, dir.x * speed, k)
	velocity.z = lerpf(velocity.z, dir.z * speed, k)
	_apply_gravity(delta)
	move_and_slide()
	_animate(delta, Vector2(velocity.x, velocity.z).length())


func _separation() -> Vector3:
	var push := Vector3.ZERO
	for e in get_tree().get_nodes_in_group("enemy"):
		if e == self or not e is EnemyUnit:
			continue
		var other := e as EnemyUnit
		if not other.alive_:
			continue
		var d := global_position - other.global_position
		d.y = 0.0
		var ln := d.length()
		var limit := (body_radius + other.body_radius) * 1.35
		if ln < limit and ln > 0.01:
			push += d.normalized() * (1.0 - ln / limit)
	return push


func _flank_point() -> Vector3:
	if not is_instance_valid(target):
		return global_position
	var to_t := target.global_position - global_position
	to_t.y = 0.0
	if to_t.length() < 0.01:
		return global_position
	var perp := Vector3(-to_t.z, 0.0, to_t.x).normalized() * float(_flank_side)
	var base := target.global_position - to_t.normalized() * prefer_range
	return base + perp * prefer_range * 0.8


func _retreat_point() -> Vector3:
	if not is_instance_valid(target):
		return global_position
	var away := global_position - target.global_position
	away.y = 0.0
	if away.length() < 0.01:
		away = Vector3.FORWARD
	return global_position + away.normalized() * 5.0


func _face_target(delta: float, to_target: Vector3) -> void:
	var flat := Vector3(to_target.x, 0.0, to_target.z)
	if flat.length_squared() < 0.0001:
		return
	rotation.y = lerp_angle(rotation.y, atan2(flat.x, flat.z), 1.0 - exp(-10.0 * delta))


func _has_line_of_sight() -> bool:
	if not is_instance_valid(target):
		return false
	var from := get_eye_position()
	var to: Vector3 = target.global_position
	if target.has_method("get_eye_position"):
		to = target.get_eye_position()
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, (1 << (LAYER_WORLD - 1)) | (1 << (LAYER_PLAYER - 1)))
	q.exclude = [get_rid()]
	q.collide_with_areas = false
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return true
	return hit["collider"] == target


func _fire() -> void:
	if muzzle == null or not is_instance_valid(target):
		return
	var from := muzzle.global_position
	var to: Vector3 = target.global_position
	if target.has_method("get_eye_position"):
		to = target.get_eye_position()
	# Accuracy becomes a visible lateral offset so misses read as near misses
	# instead of as an invisible dice roll.
	if randf() > accuracy:
		to += Vector3(randf_range(-1.5, 1.5), randf_range(-0.8, 1.0), randf_range(-1.5, 1.5))
	EventBus.impact_effect.emit(from, (to - from).normalized(), 5)
	AudioDirector.play_at("enemy_fire", from, -3.0, randf_range(-0.12, 0.12))
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, (1 << (LAYER_WORLD - 1)) | (1 << (LAYER_PLAYER - 1)))
	q.exclude = [get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return
	var collider: Object = hit["collider"]
	if collider == target and target.has_method("take_damage"):
		var scaled: float = attack_damage * [0.85, 1.0, 1.28][clampi(GameConfig.difficulty, 0, 2)]
		target.take_damage(scaled, global_position)
		EventBus.impact_effect.emit(hit["position"], hit["normal"], 4)
	else:
		EventBus.impact_effect.emit(hit["position"], hit["normal"], 0)


func _animate(delta: float, speed: float) -> void:
	if anim_root == null:
		return
	_anim_phase += speed * delta * 2.4
	var speed_k := clampf(speed / maxf(move_speed, 0.1), 0.0, 1.4)
	var swing := sin(_anim_phase) * speed_k * 0.46
	anim_root.position.y = absf(sin(_anim_phase)) * 0.032 * speed_k
	var lean := clampf(speed_k, 0.0, 1.0) * 0.10
	anim_root.rotation.x = lerpf(anim_root.rotation.x, lean, 1.0 - exp(-8.0 * delta))
	for i in _legs.size():
		_legs[i].rotation.x = swing * (1.0 if i % 2 == 0 else -1.0)


func _tick_death(delta: float) -> void:
	_death_time += delta
	var t := clampf(_death_time / 0.55, 0.0, 1.0)
	if anim_root:
		anim_root.rotation.x = -PI * 0.45 * t * t
		anim_root.position.y = -0.30 * t * t
	for m in _mats:
		m.emission = Color(1.0, 0.32, 0.22)
		m.emission_energy_multiplier = maxf(0.0, 1.4 - _death_time * 2.4)
	if _death_time > 1.7:
		queue_free()
