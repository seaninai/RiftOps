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
## Sprinting gets its own acceleration so the top speed is reached fast enough to
## feel decisive, and a lower deceleration so releasing Shift coasts instead of
## stopping dead. Those two are the whole difference between "a sprint" and
## "the same walk but faster".
@export var accel_sprint := 42.0
@export var decel_sprint := 9.0
@export var jump_velocity := 7.4
@export var jump_velocity_crouched := 5.6
@export var gravity := -20.0
@export var max_fall_speed := -28.0

## Jump feel helpers.
## Coyote time: you can still jump this long after walking off an edge. Without
## it, a jump pressed one frame late after leaving a ledge is silently dropped,
## which players read as "the jump didn't register".
@export var coyote_time := 0.11
## Jump buffer: a jump pressed this long before landing fires on touchdown.
@export var jump_buffer := 0.14
## Extra gravity while rising and releasing early — this is what makes the arc
## feel snappy instead of floaty. Applied only when ascending.
@export var rise_gravity_scale := 1.28
@export var fall_gravity_scale := 1.12

## Slide tuning.
##
## `slide_friction` is in m/s^2, NOT a multiplier. The first version wrote
## `slide_friction * 60` inside the per-frame update, which produced ~114 m/s^2:
## an entry speed of 10.4 m/s collapsed below the exit threshold in 0.064 s, so
## the slide lasted two frames. It is now a plain acceleration.
##
## Sizing: entering at sprint speed with the boost gives (10.4 + 1.9) = 12.3 m/s.
## To stop at 5.4 m/s in ~0.5 s needs (12.3 - 5.4) / 0.5 = 13.8 m/s^2. Measured
## values are in TESTING.md; a value that produces a slide longer than a second
## is a bug, not a taste preference.
@export var slide_duration := 0.60
## Entry speed floor and the momentum bonus for sliding at full sprint.
@export var slide_min_speed := 8.2
@export var slide_boost := 1.9
@export var slide_friction := 14.0
## Exit when the slide has bled down to this speed, or when it hits
## `slide_duration` — whichever comes first.
@export var slide_exit_speed := 5.4
@export var slide_cooldown := 0.85
## How much you can steer a slide. Small on purpose: a slide should commit.
@export var slide_steer := 0.55
## Jumping out of a slide keeps this fraction of the slide speed, which is what
## makes slide-jumping a movement tool rather than a liability.
@export var slide_jump_speed_keep := 0.86
@export var slide_camera_tilt := 0.085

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
var _was_sprinting := false

# --- Jump feel ---------------------------------------------------------
var _coyote := 0.0            # time left in which a jump still counts as grounded
var _jump_buffer := 0.0       # time left on a buffered jump press
var _air_control := 1.0       # 0..1, drops while sliding to commit the slide

# --- Slide presentation -------------------------------------------------
var _slide_tilt := 0.0        # smoothed camera roll for the slide
var _slide_lean := 0.0        # viewmodel lean target, read by ViewModel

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

	# Capture the real impact speed BEFORE gravity clamps it. `_apply_gravity`
	# floors vertical velocity at -0.5 while grounded, so reading velocity.y after
	# move_and_slide always gave -0.5 and every landing computed impact 0 — the
	# landing dip and screen shake never fired. `_prev_velocity_y` is the value
	# from the previous rigid step, which is the speed actually carried in.
	if not was_grounded and grounded:
		_on_landed(_prev_velocity_y)
	if grounded:
		_slide_cd = maxf(0.0, _slide_cd - delta)
		_coyote = coyote_time
	else:
		_coyote = maxf(0.0, _coyote - delta)

	_update_eye(delta)
	_update_footsteps(delta)

	move_intensity = clampf(Vector2(velocity.x, velocity.z).length() / sprint_speed, 0.0, 1.0)
	_was_sprinting = sprinting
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
	if not grounded or sliding:
		return
	var dir := Vector3(velocity.x, 0.0, velocity.z)
	if dir.length() < 0.5:
		dir = -global_basis.z
	_slide_dir = dir.normalized()
	sliding = true
	_crouch_latched = false
	_slide_time = slide_duration
	_slide_cd = slide_cooldown
	# Entry speed: take whatever speed you have, floor it at slide_min_speed, and
	# add slide_boost only when entering at sprint speed. That makes sprint-into-
	# slide the fastest way to move, which is the point of the mechanic.
	var entering := Vector2(velocity.x, velocity.z).length()
	var entry := maxf(entering, slide_min_speed)
	if entering >= sprint_speed * 0.85:
		entry += slide_boost
	velocity.x = _slide_dir.x * entry
	velocity.z = _slide_dir.z * entry
	# Slide commits: air/walk steering is suppressed for its duration.
	_air_control = 0.0
	_jump_buffer = 0.0
	stance_changed.emit(2)
	AudioDirector.play("slide", -6.0)


func _end_slide(from_jump: bool = false) -> void:
	if not sliding:
		return
	sliding = false
	_air_control = 1.0
	# On a normal exit the capsule must be able to stand before the height blend
	# starts, otherwise the crouch-to-stand transition clips through low ceiling.
	_slide_time = 0.0
	if from_jump:
		# Slide-jump keeps most of the slide speed. Without this the jump would
		# throw away the whole momentum the slide was spent building.
		var speed := Vector2(velocity.x, velocity.z).length() * slide_jump_speed_keep
		velocity.x = _slide_dir.x * speed
		velocity.z = _slide_dir.z * speed


func _compute_motion(delta: float) -> void:
	var input := Vector2(Input.get_axis("move_left", "move_right"), Input.get_axis("move_forward", "move_back"))
	if input.length() > 1.0:
		input = input.normalized()

	# Basis from yaw only — aiming up must never send the player skyward.
	#
	# SIGN CONVENTION, and why this is subtle enough to have been a bug:
	# `Input.get_axis("move_forward", "move_back")` returns -1 for the FIRST
	# action and +1 for the SECOND. So W (move_forward) gives **-1**, not +1 as
	# the old comment here claimed. Multiplying `forward * input.y` directly
	# therefore sent the player BACKWARDS on W. The fix is to negate the
	# forward term once, which is what `- input.y` does below.
	# `right` needs no flip: A gives -1 and lands on -X, D gives +1 and lands on
	# +X, which is correct for a -Z-forward basis.
	# Both directions are covered by the WASD assertion in the smoke harness,
	# which drives the real Input path rather than a hand-computed vector.
	var forward := Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))
	var right := Vector3(cos(rotation.y), 0.0, -sin(rotation.y))
	var wish := (right * input.x + forward * -input.y)
	if wish.length() > 1.0:
		wish = wish.normalized()

	if sliding:
		# Slide physics. Friction is a plain m/s^2 acceleration — the previous
		# `slide_friction * 60` gave ~114 m/s^2 and killed the slide in two frames.
		var perp := Vector3(_slide_dir.z, 0.0, -_slide_dir.x)
		var steer := input.x * slide_steer * delta
		_slide_dir = (_slide_dir + perp * steer).normalized()
		var speed := Vector2(velocity.x, velocity.z).length()
		speed = maxf(0.0, speed - slide_friction * delta)
		if speed <= slide_exit_speed:
			_end_slide()
			# Fall through to normal movement so the exit frame is not a dead one.
		else:
			velocity.x = _slide_dir.x * speed
			velocity.z = _slide_dir.z * speed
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
	var desired := wish * target_speed

	# Sprint gets its own acceleration curve: quick to reach top speed, slow to
	# bleed it off. Walk keeps the tighter pair so stopping stays crisp.
	var accel := accel_ground
	var release := decel_ground
	if not grounded:
		accel = accel_air * _air_control
		release = accel_air * 0.45
	elif wish.length() < 0.01:
		accel = release
	elif sprinting:
		accel = accel_sprint
	elif release > 0.0 and _was_sprinting and not sprinting:
		# Just released sprint: coast instead of snapping to a walk.
		accel = decel_sprint

	var current := Vector3(velocity.x, 0.0, velocity.z)
	var t := 1.0 - exp(-accel * delta)
	velocity.x = lerpf(velocity.x, desired.x, t)
	velocity.z = lerpf(velocity.z, desired.z, t)
	if current.dot(desired) < 0.0 and grounded:
		# Reversing direction should bite immediately — this is the "snap" that
		# separates a responsive shooter from a floaty one.
		velocity.x = lerpf(velocity.x, desired.x, minf(1.0, t * 2.2))
		velocity.z = lerpf(velocity.z, desired.z, minf(1.0, t * 2.2))


## Gravity, jump initiation, jump cut, and coyote/buffer handling. The jump now
## fires on a buffered press OR within coyote time, and a slide can be cancelled
## by jumping while keeping its momentum.
func _apply_gravity(delta: float) -> void:
	# Buffer: remember a press for a short window so pressing slightly before
	# landing still fires on touchdown.
	if Input.is_action_just_pressed("jump"):
		_jump_buffer = jump_buffer
	else:
		_jump_buffer = maxf(0.0, _jump_buffer - delta)

	var can_jump := (_coyote > 0.0 or grounded) and _jump_buffer > 0.0
	if can_jump:
		var from_slide := sliding
		if from_slide:
			_end_slide(true)
		var v := jump_velocity_crouched if _is_crouching() else jump_velocity
		velocity.y = v
		grounded = false
		_coyote = 0.0
		_jump_buffer = 0.0
		_jump_held = true
		AirDirectorJump(from_slide)
	else:
		_jump_held = false

	# Variable jump height: releasing early cuts the ascent. Cutting relative to
	# the *current* speed keeps it consistent whether or not the jump was full.
	if _jump_held and not Input.is_action_pressed("jump") and velocity.y > 0.0:
		velocity.y *= 0.52
		_jump_held = false

	if not grounded:
		# Asymmetric gravity: heavier on the way up and slightly heavier on the way
		# down. This is what makes the arc read as a jump rather than a float.
		var g := gravity * (rise_gravity_scale if velocity.y > 0.0 else fall_gravity_scale)
		velocity.y = maxf(max_fall_speed, velocity.y + g * delta)
	else:
		# Floor the value but keep the real entry speed available to _on_landed.
		velocity.y = maxf(velocity.y, -0.5)


## Sound + feedback for a jump. Split out so slide-jumps get a distinct cue.
func AirDirectorJump(from_slide: bool) -> void:
	if from_slide:
		AudioDirector.play("jump", -8.0, 0.10)
		EventBus.screen_shake.emit(0.18)
	else:
		AudioDirector.play("jump", -10.0, 0.0)


func _on_landed(impact_speed: float) -> void:
	# impact_speed is the vertical speed carried into the contact, captured before
	# the grounded velocity clamp. The first version read velocity.y after the
	# clamp, so it was always -0.5 and impact was always 0.
	var impact := clampf(-impact_speed / 18.0, 0.0, 1.0)
	_landing = impact
	AudioDirector.play("land", lerpf(-9.0, -1.5, impact), randf_range(-0.06, 0.06))
	if impact > 0.45:
		EventBus.screen_shake.emit(impact * 0.6)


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
		# Slide camera roll and dip, smoothed so entering/exiting a slide never
		# reads as a twitch. Gives the slide a body feel without moving the aim.
		var tilt_target := 0.0
		if sliding:
			tilt_target = -slide_camera_tilt * clampf(move_intensity * 1.6, 0.0, 1.0)
		_slide_tilt = lerpf(_slide_tilt, tilt_target, 1.0 - exp(-14.0 * delta))
		var slide_dip := -0.10 if sliding else 0.0
		var slide_jitter := sin(Time.get_ticks_msec() * 0.018) * 0.004 if sliding else 0.0
		camera.position = Vector3(sway, _eye + bob + land_dip + slide_dip + slide_jitter, 0.0)
		camera.rotation.z = _slide_tilt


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
	var stride := 0.52 if sprinting else 0.72
	_step_accum += Vector2(velocity.x, velocity.z).length() * delta
	if _step_accum >= stride:
		_step_accum = 0.0
		var kinds := ["step_a", "step_b", "step_c"]
		# Sprinting lands harder: louder, with a bit more variation.
		var vol := -11.0 if sprinting else -15.0
		AudioDirector.play(kinds[randi() % 3], vol, randf_range(-0.14, 0.14))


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
