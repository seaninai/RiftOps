class_name WeaponManager
extends Node
## Firing, ammo, reload and weapon swapping. Owns nothing visual; every state
## change goes out through EventBus so the HUD, viewmodel and audio each react
## independently.
##
## The hit pipeline is a single physics raycast per pellet against
## world | enemy | hitbox. Layer 4 (hitbox) is reserved for head spheres, so a
## headshot is a collider check rather than a fragile height comparison.

const LAYER_WORLD := 1       # layer 1 -> bit 0
const LAYER_ENEMY := 3       # layer 3 -> bit 2
const LAYER_HITBOX := 4      # layer 4 -> bit 3
const MASK_SHOOT := (1 << (LAYER_WORLD - 1)) | (1 << (LAYER_ENEMY - 1)) | (1 << (LAYER_HITBOX - 1))

var current_id := WeaponData.VX
var mag: Array[int] = []
var reserve: Array[int] = []

## Runtime aim state, mirrored from the controller each frame.
var aiming := false
var move_speed := 0.0

## Accumulators.
var bloom := {}            # id -> extra spread in radians
var _next_fire := 0.0      # absolute time (ms) of the next allowed shot
var _reload_end := 0.0
var _swapping := false
var _swap_end := 0.0
var _pending_after_swap := -1
var _trigger_was_held := false

var player: Node3D
var camera: Camera3D
## Called as func(enemy_node, damage, hit_pos, critical) -> bool (true = killed)
var on_damage: Callable
## Called as func(position, normal, kind) for impact effects.
var on_impact: Callable

var shots_fired := 0
var hits := 0
var crits := 0


func _ready() -> void:
	reset_ammo()


func reset_ammo() -> void:
	mag.clear()
	reserve.clear()
	bloom.clear()
	for id in WeaponData.COUNT:
		var d := WeaponData.get_def(id)
		mag.append(int(d["mag"]))
		reserve.append(int(d["reserve"]))
		bloom[id] = 0.0
	_next_fire = 0.0
	_reload_end = 0.0
	_swapping = false
	_swap_end = 0.0
	_pending_after_swap = -1
	_emit_ammo()


func set_weapon(id: int, instant: bool = false) -> void:
	id = clampi(id, 0, WeaponData.COUNT - 1)
	if id == current_id and not _swapping:
		return
	if _swapping:
		_pending_after_swap = id
		return
	if instant:
		current_id = id
		_reload_end = 0.0
		_swap_end = 0.0
		_swapping = false
		bloom[current_id] = 0.0
		EventBus.weapon_switched.emit(current_id, WeaponData.display_name(current_id))
		_emit_ammo()
		return
	_swapping = true
	_swap_end = _now() + float(WeaponData.get_def(id)["swap_time"]) * 1000.0
	_pending_after_swap = id
	_reload_end = 0.0
	AudioDirector.play("weapon_swap", -6.0, randf_range(-0.05, 0.05))


func is_swapping() -> bool:
	return _swapping


func is_reloading() -> bool:
	return _reload_end > 0.0 and _now() < _reload_end


## 0..1 progress of the reload, for the viewmodel animation.
func reload_progress() -> float:
	if _reload_end <= 0.0:
		return 0.0
	var total := float(WeaponData.get_def(current_id)["reload_time"]) * 1000.0
	var elapsed := total - (_reload_end - _now())
	return clampf(elapsed / maxf(total, 1.0), 0.0, 1.0)


func start_reload() -> void:
	if is_reloading() or _swapping:
		return
	if mag[current_id] >= int(WeaponData.get_def(current_id)["mag"]):
		return
	if reserve[current_id] <= 0:
		AudioDirector.play("dry_fire", -4.0)
		EventBus.weapon_equipped_empty.emit()
		return
	var t := float(WeaponData.get_def(current_id)["reload_time"])
	_reload_end = _now() + t * 1000.0
	AudioDirector.play("reload_out", -5.0)
	EventBus.reload_started.emit(t)


func _finish_reload() -> void:
	var cap := int(WeaponData.get_def(current_id)["mag"])
	var need := cap - mag[current_id]
	var take := mini(need, reserve[current_id])
	mag[current_id] += take
	reserve[current_id] -= take
	_reload_end = 0.0
	AudioDirector.play("reload_in", -4.0)
	EventBus.reload_finished.emit()
	_emit_ammo()


func _emit_ammo() -> void:
	EventBus.ammo_changed.emit(mag[current_id], reserve[current_id], int(WeaponData.get_def(current_id)["mag"]))


func _now() -> float:
	return Time.get_ticks_msec()


func _process(_delta: float) -> void:
	var now := _now()

	if _swapping and now >= _swap_end:
		_swapping = false
		if _pending_after_swap >= 0:
			current_id = _pending_after_swap
			_pending_after_swap = -1
		bloom[current_id] = 0.0
		EventBus.weapon_switched.emit(current_id, WeaponData.display_name(current_id))
		_emit_ammo()

	if _reload_end > 0.0 and now >= _reload_end:
		_finish_reload()

	# Bloom recovery: the crosshair closes as soon as you stop shooting. This is
	# what makes tap-firing feel rewarding instead of random.
	var dt := get_process_delta_time()
	for id in WeaponData.COUNT:
		var b: float = bloom.get(id, 0.0)
		if b > 0.0:
			bloom[id] = maxf(0.0, b - float(WeaponData.get_def(id)["bloom_recovery"]) * dt)


## Called every frame from the controller. Returns true if a shot was taken.
func tick_trigger(_delta: float) -> bool:
	var held := Input.is_action_pressed("fire") and not is_reloading() and not _swapping
	if not held:
		_trigger_was_held = false
		return false

	var d := WeaponData.get_def(current_id)
	var now := _now()
	if now < _next_fire:
		return false

	# Semi-auto weapons require a fresh press so holding the button does not
	# autofire them.
	var semi: bool = int(d["rpm"]) < 200
	if semi and _trigger_was_held:
		return false

	if mag[current_id] <= 0:
		_trigger_was_held = true
		AudioDirector.play("dry_fire", -2.0)
		start_reload()
		return false

	_trigger_was_held = true
	var interval := WeaponData.shot_interval(current_id) * 1000.0
	# Consume the slot rather than resetting to now, so a frame that lands
	# slightly late does not permanently lower the fire rate.
	_next_fire = maxf(_next_fire + interval, now - interval)
	if _next_fire < now:
		_next_fire = now + interval

	_fire(d)
	return true


func _fire(d: Dictionary) -> void:
	shots_fired += 1
	mag[current_id] -= 1
	var muzzle := _muzzle_position(d)
	EventBus.weapon_fired.emit(current_id, muzzle, int(d["pellets"]))
	AudioDirector.play(String(d["sound"]), -2.0, randf_range(-0.045, 0.045))

	# Bloom grows faster than it recovers — that asymmetry is the skill curve.
	bloom[current_id] = minf(float(d["spread_max"]), float(bloom.get(current_id, 0.0)) + float(d["spread_per_shot"]))
	# A little visual kick on the viewmodel, plus real camera recoil.
	EventBus.recoil_applied.emit(float(d["kick_visual"]))
	if player and player.has_method("add_recoil"):
		player.add_recoil(float(d["recoil_pitch"]), float(d["recoil_yaw"]))

	var spread := current_spread(d)
	var pellets: int = int(d["pellets"])
	var origin := camera.global_position
	var basis := camera.global_transform.basis
	var results := _cast_pellets(origin, basis, spread, pellets, d)

	var any_hit := false
	var any_crit := false
	var any_kill := false
	for r: Dictionary in results:
		# `has("enemy")` is NOT a hit test: miss results carry the key with a
		# null value, so has() is true for them too and reading r["critical"]
		# crashed with "Invalid access to property or key 'critical'". Test the
		# value, and read every field defensively.
		var target = r.get("enemy", null)
		if target != null:
			any_hit = true
			if bool(r.get("critical", false)):
				any_crit = true
			if bool(r.get("killed", false)):
				any_kill = true
		else:
			on_impact.call(r["position"], r["normal"], 0)

	if any_kill:
		hits += 1
		EventBus.weapon_hit_confirmed.emit(2)
	elif any_hit:
		hits += 1
		if any_crit:
			crits += 1
		EventBus.weapon_hit_confirmed.emit(1 if any_crit else 0)
	else:
		# A miss. The HUD uses this to pulse the crosshair outward.
		EventBus.weapon_hit_confirmed.emit(-1)

	_emit_ammo()
	if mag[current_id] <= 0:
		start_reload()


func current_spread(d: Dictionary) -> float:
	var base: float = d["spread_ads"] if aiming else d["spread_base"]
	var move_k := clampf(move_speed / 10.0, 0.0, 1.0)
	# Moving and hip-firing should punish you; standing still while aiming is
	# the reward state.
	var move_penalty: float = float(d["spread_move"]) * move_k * (0.45 if aiming else 1.0)
	return base + move_penalty + float(bloom.get(current_id, 0.0))


func _cast_pellets(origin: Vector3, basis: Basis, spread: float, pellets: int, d: Dictionary) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var space := player.get_world_3d().direct_space_state
	var range_m: float = d["range"]
	var penetration: int = int(d.get("penetration", 0))
	var excluded: Array[RID] = []
	for i in pellets:
		var dir := _spread_dir(basis, spread)
		var from := origin
		var pens_left := penetration
		var consumed := 0
		while consumed < 64:
			consumed += 1
			var ray := PhysicsRayQueryParameters3D.create(from, from + dir * range_m, MASK_SHOOT, excluded)
			ray.collide_with_areas = true
			ray.collide_with_bodies = true
			var hit := space.intersect_ray(ray)
			if hit.is_empty():
				if i == 0:
					results.append({
						"position": from + dir * range_m,
						"normal": -dir,
						"enemy": null,
						"critical": false,
						"killed": false,
					})
				break
			var collider: Object = hit["collider"]
			var point: Vector3 = hit["position"]
			var normal: Vector3 = hit["normal"]
			var is_enemy := false
			var critical := false
			var enemy_node: Node = null

			# Hit resolution order matters: enemy hitboxes are Area3D nodes that
			# carry the owning enemy in metadata. Checking metadata first means a
			# head hit is reported as a head hit instead of as a vague body hit,
			# and means we never have to guess at the parent chain depth.
			if collider is Node:
				var n := collider as Node
				if n.has_meta("enemy"):
					var owner_enemy = n.get_meta("enemy")
					if owner_enemy is Node and (owner_enemy as Node).has_method("take_hit"):
						is_enemy = true
						enemy_node = owner_enemy as Node
						critical = bool(n.get_meta("critical", false))
			if not is_enemy and collider and collider.has_method("take_hit"):
				is_enemy = true
				enemy_node = collider as Node
			if not is_enemy and collider:
				# Fallback for a collider parented directly under the enemy.
				var p := (collider as Node).get_parent()
				if p and p.has_method("take_hit"):
					is_enemy = true
					enemy_node = p
					critical = true

			if is_enemy and enemy_node:
				var dist := from.distance_to(point)
				var dmg := WeaponData.damage_at(current_id, dist, critical)
				var killed := bool(on_damage.call(enemy_node, dmg, point, critical))
				results.append({
					"position": point,
					"normal": normal,
					"enemy": enemy_node,
					"critical": critical,
					"killed": killed,
				})
				# Tracer for the first pellet only keeps the shotgun readable.
				if i == 0:
					EventBus.impact_effect.emit(point, normal, 4)
				if pens_left > 0:
					pens_left -= 1
					excluded.append((hit["rid"] as RID))
					from = point + dir * 0.02
					continue
				break
			else:
				results.append({"position": point, "normal": normal, "enemy": null, "critical": false, "killed": false})
				# Spark/bullet-hole decals are emitted per pellet; the FX layer
				# pools them so a shotgun blast cannot allocate.
				on_impact.call(point, normal, 0 if i > 2 else 1)
				break
	return results


func _spread_dir(basis: Basis, spread: float) -> Vector3:
	# Uniform disc sampling, not a square — a square cone makes shotgun pellets
	# visibly cluster on the diagonals.
	if spread <= 0.0:
		return -basis.z.normalized()
	var r := sqrt(randf()) * spread
	var theta := randf() * TAU
	var local := Vector3(cos(theta) * r, sin(theta) * r, -1.0)
	return (basis * local).normalized()


func _muzzle_position(d: Dictionary) -> Vector3:
	if camera == null:
		return Vector3.ZERO
	var local := Vector3(0.28, -0.16, -0.72) if int(d["id"]) != WeaponData.SR else Vector3(0.26, -0.14, -1.05)
	return camera.global_transform * local


## Distance from camera to the muzzle is used by FX to align the tracer.
func tracer_origin() -> Vector3:
	return _muzzle_position(WeaponData.get_def(current_id))


func reload_time_left() -> float:
	return maxf(0.0, _reload_end - _now()) / 1000.0
