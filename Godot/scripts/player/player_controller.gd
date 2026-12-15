class_name PlayerController
extends CharacterBody3D
## Movement + input hub. Owns the capsule, the viewmodel anchor and health.
##
## Feel targets (see AGENTS.md): snappy start, deliberate stop, readable
## acceleration, and a slide that rewards momentum. All tuning lives in the
## exported block so designers can iterate without touching the logic.

signal health_changed(current: float, maximum: float)
signal died
signal stance_changed(stance: int)   # 0 stand, 1 crouch, 2 slide

# --- Movement ---------------------------------------------------------
@export_group("Movement")
@export var walk_speed := 6.2
@export var sprint_speed := 10.4
@export var aim_speed := 4.1
@export var crouch_speed := 3.0
@export var air_speed := 6.6
@export var accel_ground := 26.0
@export var accel_air := 9.0
@export var decel_ground := 20.0
@export var jump_velocity := 7.4
@export var gravity := -20.0
@export var max_fall_speed := -28.0
## Slide tuning. Slide preserves the entry speed and bleeds off linearly.
@export var slide_duration := 0.62
@export var slide_min_speed := 7.5
@export var slide_boost := 2.6
@export var slide_friction := 1.9
@export var slide_cooldown := 1.1

# --- Stance ---------------------------------------------------------
@export_group("Stance")
@export var stand_height := 1.78
@export var crouch_height := 1.24
@export var stand_eye := 1.66
@export var crouch_eye := 1.17
@export var stance_blend_speed := 12.0

# --- Health ---------------------------------------------------------
@export_group("Health")
@export var max_health := 100.0
@export var regen_delay := 3.0
@export var regen_rate := 24.0
@export var regen_cap := 100.0

# --- Node refs -------------------------------------------------------
var look: PlayerLook
var viewmodel: Node3D
## Aim assist surface: the camera the weapons actually raycast from.
var camera: Camera3D

var health := 0.0
var dead := false
var stance := 0
var sprinting := false
var sliding := false
var aiming := false
var grounded := false
var move_intensity := 0.0     # 0..1 horizontal speed ratio, drives bob + viewmodel

var _slide_time := 0.0
var _slide_cd := 0.0
var _slide_dir := Vector3.ZERO
var _since_damage := 999.0
var _capsule_height := 1.78
var _eye := 1.66
var _landing := 0.0            # >0 while the land-impact animation plays
var _prev_velocity_y := 0.0
var _step_accum := 0.0
var _jump_held := false

# --- Recoil ------------------------------------------------------------
# Recoil is stored as an offset applied to the camera node, not written into the
# look angles: that way it stacks correctly with mouse input and springs back
# to wherever the player was actually aiming.
var _recoil_pitch := 0.0
var _recoil_yaw := 0.0
var _recoil_pitch_vel := 0.0
var _recoil_yaw_vel := 0.0

# --- Ability (Q: 震荡波) ------------------------------------------------
const ABILITY_COOLDOWN := 16.0
const ABILITY_RADIUS := 11.0
const ABILITY_DAMAGE := 130.0
var ability_charge := 16.0
var _ability_ready_sent := false


func _ready() -> void:
	health = max_health
	collision_layer = 1 << 1          # layer 2 = player
	collision_mask = 1                # collide with world only
	floor_stop_on_slope = true
	floor_max_angle = deg_to_rad(48.0)
	_ensure_collider()
	_capsule_height = stand_height
	_apply_capsule()
	grounded = is_on_floor()


## The player capsule must exist or the character falls through the world and
## every raycast from the eye hits the floor instead of an enemy. Building it
## here (rather than relying on a scene file) guarantees it is always present.
func _ensure_collider() -> void:
	if get_node_or_null("Body") is CollisionShape3D:
		return
	var col := CollisionShape3D.new()
	col.name = "Body"
	var cap := CapsuleShape3D.new()
	cap.height = stand_height
	cap.radius = 0.36
	col.shape = cap
	col.position = Vector3(0.0, stand_height * 0.5, 0.0)
	add_child(col)


func bind(look_node: PlayerLook, camera_node: Camera3D, viewmodel_node: Node3D) -> void:
	look = look_node
	camera = camera_node
	viewmodel = viewmodel_node
	if look and not look.view_changed.is_connected(_on_view_changed):
		look.view_changed.connect(_on_view_changed)


func _on_view_changed(yaw: float, _pitch: float) -> void:
	rotation.y = yaw


## Camera-space eye position. Enemies aim here, so their shots land at chest
## height and cover protects the player at the height they actually see from.
func get_eye_position() -> Vector3:
	return global_position + Vector3(0.0, _eye, 0.0)


## Called by the weapon system on every shot. Pitch climbs, yaw jitters to one
## side, and both spring back — the same shape as real muzzle climb.
func add_recoil(pitch_kick: float, yaw_kick: float) -> void:
	_recoil_pitch += pitch_kick
	_recoil_yaw += randf_range(-yaw_kick, yaw_kick)
	_recoil_pitch_vel += pitch_kick * 6.0
	_recoil_yaw_vel += randf_range(-yaw_kick, yaw_kick) * 3.0


## Movement runs in physics so high-refresh monitors do not change the feel.
func _physics_process(delta: float) -> void:
	if dead:
		velocity.x = 0.0
		velocity.z = 0.0
		velocity.y += gravity * delta
		if not grounded:
			move_and_slide()
		return

	_tick_timers(delta)
	_tick_recoil(delta)
	_tick_ability(delta)
	_handle_recenter()
	_read_stance_input(delta)
	_compute_motion(delta)
	_apply_gravity(delta)
	_landing = maxf(0.0, _landing - delta * 4.0)

	var was_grounded := grounded
	move_and_slide()
	grounded = is_on_floor()

	if not was_grounded and grounded:
		_on_landed()
	if grounded:
		_slide_cd = maxf(0.0, _slide_cd - delta)

	_update_eye(delta)
	_update_footsteps(delta)

	move_intensity = clampf(Vector2(velocity.x, velocity.z).length() / sprint_speed, 0.0, 1.0)
	_prev_velocity_y = velocity.y


func _tick_timers(delta: float) -> void:
	_since_damage += delta
	if _slide_time > 0.0:
		_slide_time = maxf(0.0, _slide_time - delta)
		if _slide_time <= 0.0:
			_end_slide()
	if health < regen_cap and _since_damage > regen_delay and not dead:
		health = minf(regen_cap, health + regen_rate * delta)
		health_changed.emit(health, max_health)


## Critically damped spring: recoil snaps back without overshooting, which is
## what keeps full-auto climb controllable instead of floaty.
func _tick_recoil(delta: float) -> void:
	_recoil_pitch_vel -= _recoil_pitch * 170.0 * delta
	_recoil_yaw_vel -= _recoil_yaw * 170.0 * delta
	_recoil_pitch += _recoil_pitch_vel * delta
	_recoil_yaw += _recoil_yaw_vel * delta
	var damp := exp(-11.0 * delta)
	_recoil_pitch_vel *= damp
	_recoil_yaw_vel *= damp
	if camera:
		camera.rotation.x = (look.pitch if look else 0.0) + _recoil_pitch
		camera.rotation.z = clampf(_recoil_yaw * 0.30, -0.09, 0.09)


func _tick_ability(delta: float) -> void:
	# Charging happens in gameplay frames, never in wall-clock time, so the
	# cooldown is identical at 60 and 240 fps.
	if ability_charge > 0.0:
		ability_charge = maxf(0.0, ability_charge - delta)
		var ready_now := ability_charge <= 0.0
		if ready_now != _ability_ready_sent:
			_ability_ready_sent = ready_now
			EventBus.ability_state.emit(ready_now, 1.0 - ability_charge / ABILITY_COOLDOWN)
	if Input.is_action_just_pressed("ability") and ability_charge <= 0.0:
		_fire_ability()


## 震荡波 — a point-blank area burst with distance falloff. Short range by
## design: it is an escape tool, not a second primary weapon.
func _fire_ability() -> void:
	ability_charge = ABILITY_COOLDOWN
	_ability_ready_sent = false
	EventBus.ability_state.emit(false, 0.0)
	AudioDirector.play("ability", 0.0)
	EventBus.screen_shake.emit(0.9)
	EventBus.toast.emit("震荡波释放")
	EventBus.impact_effect.emit(global_position + Vector3(0, 0.6, 0) + -global_basis.z * 1.2, Vector3.UP, 3)
	var origin := global_position
	for e in get_tree().get_nodes_in_group("enemy"):
		if not e is EnemyUnit:
			continue
		var unit := e as EnemyUnit
		if not unit.is_alive():
			continue
		var d := Vector2(unit.global_position.x - origin.x, unit.global_position.z - origin.z).length()
		if d <= ABILITY_RADIUS:
			var falloff := 1.0 - clampf(d / ABILITY_RADIUS, 0.0, 1.0) * 0.55
			unit.take_hit(ABILITY_DAMAGE * falloff, unit.global_position + Vector3(0, 1.0, 0), false)


func _handle_recenter() -> void:
	# V restores a level horizon. Bound here rather than in the look node so the
	# player's own camera offset is cleared at the same time.
	if Input.is_action_just_pressed("recenter"):
		if look:
			look.recenter_pitch()


func _read_stance_input(delta: float) -> void:
	sprinting = Input.is_action_pressed("sprint") \
		and not aiming and not sliding \
		and Vector2(Input.get_axis("move_left", "move_right"), Input.get_axis("move_forward", "move_back")).length() > 0.45 \
		and Input.is_action_pressed("move_forward") \
		and grounded

	# Crouch and slide share the C key: C while moving fast slides, C while slow
	# crouches. This mirrors the weapon handling most players already know and
	# keeps the key count low.
	if Input.is_action_just_pressed("slide") and grounded and not sliding and _slide_cd <= 0.0:
		if Vector2(velocity.x, velocity.z).length() > walk_speed * 0.55 or sprinting:
			_start_slide()
		else:
			_toggle_crouch()
	elif Input.is_action_just_pressed("crouch") and not Input.is_action_just_pressed("slide"):
		_toggle_crouch()

	if sliding:
		stance = 2
	elif _is_crouching():
		stance = 1
	else:
		stance = 0

	if not sliding and _is_crouching() and grounded:
		_slide_cd = maxf(_slide_cd, 0.0)


## Held crouch (CTRL) is tracked directly; toggle crouch (C) is a latched flag.
var _crouch_latched := false

func _is_crouching() -> bool:
	return _crouch_latched or Input.is_action_pressed("crouch") and not sliding


func _toggle_crouch() -> void:
	_crouch_latched = not _crouch_latched


func _start_slide() -> void:
	if not grounded:
		return
	var dir := Vector3(velocity.x, 0.0, velocity.z)
	if dir.length() < 0.5:
		dir = -global_basis.z
	_slide_dir = dir.normalized()
	sliding = true
	_crouch_latched = false
	_slide_time = slide_duration
	_slide_cd = slide_cooldown
	var entering := Vector2(velocity.x, velocity.z).length()
	velocity.x = _slide_dir.x * maxf(entering, slide_min_speed)
	velocity.z = _slide_dir.z * maxf(entering, slide_min_speed)
	stance_changed.emit(2)
	AudioDirector.play("slide", -8.0)


func _end_slide() -> void:
	sliding = false


func _compute_motion(delta: float) -> void:
	var input := Vector2(Input.get_axis("move_left", "move_right"), Input.get_axis("move_forward", "move_back"))
	if input.length() > 1.0:
		input = input.normalized()

	# Basis from yaw only — aiming up must never send the player skyward.
	# get_axis("move_forward","move_back") already returns +1 for W, so the
	# forward component is applied without a sign flip.
	var forward := Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))
	var right := Vector3(cos(rotation.y), 0.0, -sin(rotation.y))
	var wish := (right * input.x + forward * input.y)
	if wish.length() > 1.0:
		wish = wish.normalized()

	if sliding:
		# Slide overrides steering: keep the entry direction, add a small
		# influence so the player can carve, and bleed speed off linearly.
		var carve := input.x * 0.9
		var perp := Vector3(_slide_dir.z, 0.0, -_slide_dir.x)
		var speed := Vector2(velocity.x, velocity.z).length()
		var new_dir := (_slide_dir + perp * carve * delta).normalized()
		_slide_dir = new_dir
		speed = maxf(0.0, speed - slide_friction * 60.0 * delta)
		if speed < walk_speed * 0.5:
			_end_slide()
		else:
			velocity.x = new_dir.x * speed
			velocity.z = new_dir.z * speed
		return

	var target_speed := walk_speed
	if _is_crouching():
		target_speed = crouch_speed
	elif sprinting:
		target_speed = sprint_speed
	if aiming:
		target_speed = minf(target_speed, aim_speed)
	if not grounded:
		target_speed = air_speed
	# While airborne, keep whatever horizontal momentum is already there. Full
	# air control is what lets a jump feel like a commitment rather than a twitch.
	var desired := wish * target_speed

	var accel := accel_ground if grounded else accel_air
	if wish.length() < 0.01 and grounded:
		accel = decel_ground
	elif wish.length() < 0.01:
		accel = accel_air * 0.45

	var current := Vector3(velocity.x, 0.0, velocity.z)
	# Explicit, frame-rate-independent lerp toward the desired velocity.
	var t := 1.0 - exp(-accel * delta)
	velocity.x = lerpf(velocity.x, desired.x, t)
	velocity.z = lerpf(velocity.z, desired.z, t)
	if current.dot(desired) < 0.0 and grounded:
		# Reversing direction should bite immediately — this is the "snap" that
		# separates a responsive shooter from a floaty one.
		velocity.x = lerpf(velocity.x, desired.x, minf(1.0, t * 2.2))
		velocity.z = lerpf(velocity.z, desired.z, minf(1.0, t * 2.2))


func _apply_gravity(delta: float) -> void:
	if Input.is_action_just_pressed("jump") and grounded and not _is_crouching() and not sliding:
		velocity.y = jump_velocity
		grounded = false
		_jump_held = true
		AudioDirector.play("step_a", -12.0, 0.25)
	else:
		_jump_held = false

	# Variable jump height: releasing early cuts the ascent. Costs nothing
	# mechanically and adds a large amount of control.
	if _jump_held and not Input.is_action_pressed("jump") and velocity.y > jump_velocity * 0.45:
		velocity.y = jump_velocity * 0.45

	if not grounded:
		velocity.y = maxf(max_fall_speed, velocity.y + gravity * delta)
	else:
		velocity.y = maxf(velocity.y, -0.5)


func _on_landed() -> void:
	var impact := clampf(-_prev_velocity_y / 20.0, 0.0, 1.0)
	_landing = impact
	AudioDirector.play("land", -6.0 + impact * 4.0, randf_range(-0.08, 0.08))
	if impact > 0.55:
		EventBus.screen_shake.emit(impact * 0.55)


## Capsule height blends between stances so the camera does not teleport when
## the player crouches, and crouch-sliding under cover still works.
func _update_eye(delta: float) -> void:
	var target_h := stand_height
	if sliding or _is_crouching():
		target_h = crouch_height
	var k := 1.0 - exp(-stance_blend_speed * delta)
	_capsule_height = lerpf(_capsule_height, target_h, k)
	# Do not shrink the capsule while it would clip geometry.
	_apply_capsule()
	var target_eye := stand_eye if not (_is_crouching() or sliding) else crouch_eye
	_eye = lerpf(_eye, target_eye, k)
	if camera:
		var bob := 0.0
		var sway := 0.0
		if grounded and not sliding:
			var speed_k := clampf(move_intensity, 0.0, 1.0)
			var phase := Time.get_ticks_msec() * 0.001 * (6.0 + speed_k * 7.0)
			bob = sin(phase) * 0.028 * speed_k * GameConfig.view_bob_strength
			sway = sin(phase * 0.5) * 0.016 * speed_k * GameConfig.view_bob_strength
		var land_dip := -sin(PI * minf(1.0, _landing)) * 0.09
		camera.position = Vector3(sway, _eye + bob + land_dip, 0.0)


func _apply_capsule() -> void:
	var shape_node := get_node_or_null("Body")
	if shape_node is CollisionShape3D:
		var cap: CapsuleShape3D = shape_node.shape
		if cap:
			cap.height = maxf(_capsule_height, 0.6)
			shape_node.position = Vector3(0.0, cap.height * 0.5, 0.0)
	# Same for the shadow catcher / hurt feedback box if present.
	var hurt := get_node_or_null("HurtBox")
	if hurt is CollisionShape3D and hurt.shape is CapsuleShape3D:
		var c2: CapsuleShape3D = hurt.shape
		c2.height = maxf(_capsule_height * 1.05, 0.6)
		hurt.position = Vector3(0.0, c2.height * 0.5, 0.0)


func _update_footsteps(delta: float) -> void:
	if not grounded or sliding or move_intensity < 0.28:
		return
	var stride := 0.62 if sprinting else 0.78
	_step_accum += Vector2(velocity.x, velocity.z).length() * delta
	if _step_accum >= stride:
		_step_accum = 0.0
		var kinds := ["step_a", "step_b", "step_c"]
		AudioDirector.play(kinds[randi() % 3], -14.0, randf_range(-0.12, 0.12))


# --- Damage ---------------------------------------------------------
func take_damage(amount: float, from_position: Vector3) -> void:
	if dead or amount <= 0.0:
		return
	health = maxf(0.0, health - amount)
	_since_damage = 0.0
	health_changed.emit(health, max_health)
	EventBus.player_damaged.emit(amount, from_position, health <= 0.0)
	if health <= 0.0:
		_die()


func heal(amount: float) -> void:
	if dead:
		return
	var before := health
	health = minf(max_health, health + amount)
	if health > before:
		EventBus.player_healed.emit(health - before)
		health_changed.emit(health, max_health)


## Full restore between waves / on respawn.
func reset_state(spawn_transform: Transform3D) -> void:
	global_transform = spawn_transform
	velocity = Vector3.ZERO
	health = max_health
	dead = false
	sliding = false
	_crouch_latched = false
	_slide_time = 0.0
	_slide_cd = 0.0
	_since_damage = 999.0
	grounded = false
	if look:
		look.set_view(rotation.y, 0.0)
	health_changed.emit(health, max_health)


func _die() -> void:
	if dead:
		return
	dead = true
	sliding = false
	velocity.x = 0.0
	velocity.z = 0.0
	AudioDirector.play("player_die", 0.0)
	died.emit()
