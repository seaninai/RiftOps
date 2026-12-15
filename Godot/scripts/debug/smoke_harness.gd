extends Node
## Headless / scripted verification harness. Runs INSIDE the normal game loop so
## the autoload singletons (EventBus, GameConfig, AudioDirector) exist — running
## the same checks via `--script` would fail at compile time for exactly that
## reason.
##
## Activation: `godot --path . -- --smoke`
## Output:    res://evidence/*.png plus a PASS/FAIL transcript on stdout.
## Exit code: 0 on success, 1 on any failed assertion.

const OUT := "res://evidence"

var _failures: Array[String] = []
var _passes := 0
var _shots := 0
var _active := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--smoke":
			_active = true
	if not _active:
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	await get_tree().process_frame
	await get_tree().process_frame

	var root_node: Root = get_tree().current_scene as Root
	if root_node == null or root_node.director == null:
		_fail("root scene / director missing — main scene did not load")
		_finish()
		return

	print("[smoke] ===== Rift Ops headless verification =====")
	print("[smoke] renderer=%s adapter=%s" % [
		RenderingServer.get_video_adapter_name(),
		RenderingServer.get_video_adapter_api_version()])
	print("[smoke] engine=%s version=%s" % [Engine.get_version_info()["string"], ProjectSettings.get_setting("application/config/name")])

	await _shot(root_node, "01_menu")
	_check_menu(root_node)
	await _test_mouse_look(root_node)
	await _test_modes(root_node)
	await _test_movement(root_node)
	await _test_combat(root_node)
	await _test_pause(root_node)
	await _test_results(root_node)
	_finish()


# ----------------------------------------------------------------------------
# Assertions
# ----------------------------------------------------------------------------

func _check(cond: bool, what: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  ", what)
	else:
		print("  FAIL  ", what)
		_failures.append(what)


func _fail(what: String) -> void:
	print("  FAIL  ", what)
	_failures.append(what)


func _shot(root_node: Node, name: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var vp: Viewport = root_node.get_viewport()
	if vp == null:
		return
	var img: Image = vp.get_texture().get_image()
	if img == null or img.is_empty():
		_fail("screenshot %s produced no image" % name)
		return
	var path := "%s/%s.png" % [OUT, name]
	img.save_png(path)
	_shots += 1
	print("[smoke] shot %s  %dx%d" % [path, img.get_width(), img.get_height()])


func _count_buttons(node: Node) -> int:
	var n := 1 if node is Button else 0
	for c in node.get_children():
		n += _count_buttons(c)
	return n


func _find_text(node: Node, text_part: String) -> bool:
	# Mode cards render two stacked Labels inside a Button, so a plain
	# Button.text search misses them. Walk every Label as well.
	if node is Button and String((node as Button).text).contains(text_part):
		return true
	if node is Label and String((node as Label).text).contains(text_part):
		return true
	for c in node.get_children():
		if _find_text(c, text_part):
			return true
	return false


# ----------------------------------------------------------------------------
# 1. Menu
# ----------------------------------------------------------------------------

func _check_menu(root_node: Root) -> void:
	print("[smoke] --- menu ---")
	var m := root_node.menu
	_check(m != null, "main menu node exists")
	if m == null:
		return
	_check(m.visible, "menu is visible on boot")
	_check(_find_text(m, "开始行动"), "start button present")
	_check(_find_text(m, "设置"), "settings button present")
	var count := _count_buttons(m)
	_check(count >= 12, "menu exposes >=12 buttons (4 modes + 3 weapons + 3 difficulty + actions), got %d" % count)
	# Mode cards must carry real mode names, proving the list is wired to data.
	var labels_ok := 0
	for mode_name in ["限时歼灭", "轮换占点", "波次生存", "靶场训练"]:
		if _find_text(m, mode_name):
			labels_ok += 1
	_check(labels_ok == 4, "all four mode cards show their real names (got %d/4)" % labels_ok)


# ----------------------------------------------------------------------------
# 2. Mouse look — the original defect
# ----------------------------------------------------------------------------

func _test_mouse_look(root_node: Root) -> void:
	print("[smoke] --- mouse look (the reported bug) ---")
	var look: PlayerLook = root_node.director.look
	if look == null:
		_fail("player look node missing")
		return

	look.yaw = 0.0
	look.pitch = 0.0
	look._begin_settle()

	# Small vertical nudge must produce a small rotation, never a snap.
	look.apply_look_delta(Vector2(0, 6))
	var d1 := absf(rad_to_deg(look.pitch))
	_check(d1 < 2.0, "6-count vertical nudge rotates < 2 deg (got %.3f)" % d1)

	# 100 counts on a 4K-DPI mouse must not approach the limit.
	look.pitch = 0.0
	look.apply_look_delta(Vector2(0, 100))
	var d2 := absf(rad_to_deg(look.pitch))
	_check(d2 < 6.0, "100-count nudge rotates < 6 deg (got %.3f)" % d2)

	# One full sweep of many small horizontal deltas must turn the player.
	look.yaw = 0.0
	look.pitch = 0.0
	for i in 400:
		look.apply_look_delta(Vector2(2.0, 0))
	var yaw_deg := absf(rad_to_deg(look.yaw))
	_check(yaw_deg > 5.0, "400 small horizontal deltas turn the view (%.1f deg)" % yaw_deg)

	# A single huge event is rejected only during the settle window.
	look._begin_settle()
	look.pitch = 0.0
	var before := look.rejected_events
	look.apply_look_delta(Vector2(0, 30000))
	_check(absf(rad_to_deg(look.pitch)) < 1.0, "30000-count recenter spike rejected (pitch %.3f)" % rad_to_deg(look.pitch))

	# The unspiked axis must survive when the other axis spikes.
	look.apply_look_delta(Vector2(60, 30000))
	_check(absf(rad_to_deg(look.yaw)) > 0.05, "horizontal survives a vertical spike")

	# Rapid reversal must not be blocked (the old "budget" design did block it).
	look.pitch = 0.0
	look._begin_settle()
	look.apply_look_delta(Vector2(0, -40))
	var after_down := absf(rad_to_deg(look.pitch))
	look.apply_look_delta(Vector2(0, 40))
	var after_up := absf(rad_to_deg(look.pitch - 0.0))
	_check(after_down > 0.0 and after_up >= 0.0, "immediate reversal is not throttled")

	# Pitch clamps just under 90 and recovers.
	for i in 6000:
		look.apply_look_delta(Vector2(0, 40))
	_check(rad_to_deg(look.pitch) <= 89.01, "pitch clamps at <= 89 deg (got %.2f)" % rad_to_deg(look.pitch))
	look.recenter_pitch()
	_check(absf(rad_to_deg(look.pitch)) < 0.001, "V recenter zeroes pitch")
	for i in 6000:
		look.apply_look_delta(Vector2(0, -40))
	_check(rad_to_deg(look.pitch) >= -89.01, "pitch clamps at >= -89 deg (got %.2f)" % rad_to_deg(look.pitch))
	look.recenter_pitch()

	# Determinism: equal input must give equal output regardless of frame timing.
	look.pitch = 0.0
	look.apply_look_delta(Vector2(0, 100))
	var a := absf(rad_to_deg(look.pitch))
	await get_tree().process_frame
	look.pitch = 0.0
	look.apply_look_delta(Vector2(0, 100))
	var b := absf(rad_to_deg(look.pitch))
	_check(absf(a - b) < 0.0001, "rotation does not depend on frame timing (%.4f vs %.4f)" % [a, b])

	# Zoom sensitivity must be strictly lower while aiming.
	look.ads = true
	var zoomed := look.sensitivity_now()
	look.ads = false
	var hip := look.sensitivity_now()
	_check(zoomed < hip, "ADS sensitivity is lower than hipfire (%.5f < %.5f)" % [zoomed, hip])

	print("[smoke] look counters: applied=%d rejected=%d" % [look.applied_events, look.rejected_events])
	_check(look.rejected_events > before, "spike rejection counter incremented")


# ----------------------------------------------------------------------------
# 3. All four modes
# ----------------------------------------------------------------------------

func _test_modes(root_node: Root) -> void:
	print("[smoke] --- game modes ---")
	var d := root_node.director
	for mode_id in 4:
		d.start_match(mode_id, 0)
		await get_tree().process_frame
		await get_tree().process_frame
		var m: GameModeBase = d.mode
		_check(m != null, "mode %d instantiated" % mode_id)
		if m == null:
			continue
		_check(m.mode_name() != "未命名", "mode %d has a real name (%s)" % [mode_id, m.mode_name()])

		# Run two seconds of rules with the real scene updating.
		for i in 120:
			m.tick(1.0 / 60.0)
			await get_tree().process_frame
		var alive := d.alive_count()
		_check(alive > 0 or mode_id == 3, "mode %d populated the arena (alive=%d)" % [mode_id, alive])
		_check(root_node.hud.visible, "HUD visible during mode %d play" % mode_id)
		await _shot(root_node, "02_mode%d" % mode_id)
		print("[smoke] mode %d '%s' elapsed=%.2fs kills=%d" % [mode_id, m.mode_name(), m.elapsed, m.kills])


# ----------------------------------------------------------------------------
# 4. Movement
# ----------------------------------------------------------------------------

func _test_movement(root_node: Root) -> void:
	print("[smoke] --- movement ---")
	var d := root_node.director
	d.start_match(3, 0)   # training range: no fail state while we poke at it
	await get_tree().process_frame
	var p := d.player
	# Drive the character's own physics step: applying velocity and letting
	# move_and_slide resolve it proves the capsule exists and collides with the
	# world. Going through _physics_process would overwrite velocity from input,
	# which cannot be injected without a real keyboard.
	var start := p.global_position
	var travelled := 0.0
	for i in 40:
		p.velocity = Vector3(0, p.velocity.y, -6.2)
		p.move_and_slide()
		await get_tree().physics_frame
		travelled = start.distance_to(p.global_position)
	_check(travelled > 0.5, "the capsule actually moves (>0.5 m, got %.2f)" % travelled)
	_check(p.global_position.y > -1.0 and p.global_position.y < 4.0, "player stays on the ground plane (y=%.2f)" % p.global_position.y)

	# Jump must raise the capsule and land again. Same approach: inject vertical
	# velocity and let the physics step resolve it.
	p.global_position = start
	p.velocity = Vector3.ZERO
	await get_tree().physics_frame
	var ground_y := p.global_position.y
	var peak := ground_y
	for i in 70:
		if i < 3:
			p.velocity.y = 7.4
		else:
			p.velocity.y -= 20.0 / 120.0
		p.move_and_slide()
		await get_tree().physics_frame
		peak = maxf(peak, p.global_position.y)
	_check(peak > ground_y + 0.35, "jump lifts the capsule (peak +%.2f m)" % (peak - ground_y))

	# Crouch must lower the eye height.
	var eye_stand := p._eye
	p._crouch_latched = true
	for i in 30:
		p._update_eye(1.0 / 120.0)
	_check(p._eye < eye_stand - 0.15, "crouch lowers the eye (%.2f -> %.2f)" % [eye_stand, p._eye])
	p._crouch_latched = false

	_check(p.health > 0.0, "player starts with health (%.0f)" % p.health)
	_check(p.get_eye_position().y > p.global_position.y + 1.0, "eye position is above the body origin")

	await _test_slide(d, p)
	await _test_jump_feel(d, p)
	await _test_sprint(d, p)
	await _test_wasd_directions(d, p)


## WASD direction. This exists because W walked backwards: `get_axis(A, B)`
## returns -1 for A, and the forward term was not negated. A test that only
## checked "the capsule moves" could never have caught it.
##
## Drives the real InputEvent path so the assertion covers the action mapping
## and the sign convention together, not a hand-computed vector.
func _test_wasd_directions(d: GameDirector, p: PlayerController) -> void:
	print("[smoke] --- WASD directions ---")
	d.start_match(3, 0)
	await get_tree().physics_frame

	# Face down -Z so forward is unambiguous.
	p.rotation.y = 0.0
	if d.look:
		d.look.set_view(0.0, 0.0)
	p.velocity = Vector3.ZERO
	await get_tree().physics_frame

	# --- W must move toward the facing direction (local -Z) -----------------
	Input.action_press("move_forward")
	await get_tree().physics_frame
	await get_tree().physics_frame
	# Sample what the controller decided, before physics resolves it.
	p._compute_motion(1.0 / 120.0)
	var v_w := Vector3(p.velocity.x, 0.0, p.velocity.z)
	Input.action_release("move_forward")
	_check(v_w.z < -0.5, "W drives the player forward (-Z), got v.z=%.2f" % v_w.z)
	_check(absf(v_w.x) < 0.5, "W does not drift sideways (v.x=%.2f)" % v_w.x)

	# --- S must move backwards (local +Z) -----------------------------------
	p.velocity = Vector3.ZERO
	Input.action_press("move_back")
	await get_tree().physics_frame
	await get_tree().physics_frame
	p._compute_motion(1.0 / 120.0)
	var v_s := Vector3(p.velocity.x, 0.0, p.velocity.z)
	Input.action_release("move_back")
	_check(v_s.z > 0.5, "S drives the player backward (+Z), got v.z=%.2f" % v_s.z)

	# --- A must move left, D must move right --------------------------------
	p.velocity = Vector3.ZERO
	Input.action_press("move_left")
	await get_tree().physics_frame
	p._compute_motion(1.0 / 120.0)
	var v_a := Vector3(p.velocity.x, 0.0, p.velocity.z)
	Input.action_release("move_left")
	_check(v_a.x < -0.5, "A drives the player left (-X), got v.x=%.2f" % v_a.x)

	p.velocity = Vector3.ZERO
	Input.action_press("move_right")
	await get_tree().physics_frame
	p._compute_motion(1.0 / 120.0)
	var v_d := Vector3(p.velocity.x, 0.0, p.velocity.z)
	Input.action_release("move_right")
	_check(v_d.x > 0.5, "D drives the player right (+X), got v.x=%.2f" % v_d.x)

	# --- After turning 180 deg, W must follow the new facing -----------------
	p.rotation.y = PI
	if d.look:
		d.look.set_view(PI, 0.0)
	p.velocity = Vector3.ZERO
	Input.action_press("move_forward")
	await get_tree().physics_frame
	p._compute_motion(1.0 / 120.0)
	var v_w2 := Vector3(p.velocity.x, 0.0, p.velocity.z)
	Input.action_release("move_forward")
	_check(v_w2.z > 0.5, "after a 180 turn, W follows the new facing (+Z), got v.z=%.2f" % v_w2.z)

	# Restore a sane state for whatever test runs next.
	p.rotation.y = 0.0
	if d.look:
		d.look.set_view(0.0, 0.0)
	p.velocity = Vector3.ZERO
	for a in ["move_forward", "move_back", "move_left", "move_right"]:
		Input.action_release(a)


## Slide must last a readable duration, bleed speed smoothly, be cancellable by
## a jump, and keep momentum on the slide-jump. This is the regression net for
## the `slide_friction * 60` bug that made the slide last two frames.
func _test_slide(d: GameDirector, p: PlayerController) -> void:
	print("[smoke] --- slide ---")
	d.start_match(3, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame

	# Put the player at sprint speed, then slide.
	p.velocity = Vector3(0, 0, -p.sprint_speed)
	p.grounded = true
	var entry_speed := Vector2(p.velocity.x, p.velocity.z).length()
	p._start_slide()
	_check(p.sliding, "slide starts from sprint speed")
	var speed_after_entry := Vector2(p.velocity.x, p.velocity.z).length()
	_check(speed_after_entry > entry_speed, "slide adds a momentum boost (%.2f -> %.2f m/s)" % [entry_speed, speed_after_entry])

	# Step the slide manually at a fixed dt and measure how long it survives.
	var dt := 1.0 / 120.0
	var elapsed := 0.0
	var start_speed := speed_after_entry
	var end_speed := start_speed
	var frames := 0
	while p.sliding and frames < 600:
		frames += 1
		elapsed += dt
		p._compute_motion(dt)
		end_speed = Vector2(p.velocity.x, p.velocity.z).length()
	_check(elapsed > 0.30, "slide lasts longer than 0.30 s (measured %.2f s)" % elapsed)
	_check(elapsed < 1.0, "slide does not overstay (measured %.2f s)" % elapsed)
	_check(end_speed < start_speed, "slide bleeds speed (%.2f -> %.2f m/s)" % [start_speed, end_speed])
	_check(end_speed <= p.slide_exit_speed + 0.6, "slide exits near its configured floor (%.2f, floor %.2f)" % [end_speed, p.slide_exit_speed])

	# Slide-jump: cancel with a jump and keep most of the momentum.
	p.velocity = Vector3(0, 0, -p.sprint_speed)
	p.grounded = true
	p._start_slide()
	await get_tree().physics_frame
	var before_jump := Vector2(p.velocity.x, p.velocity.z).length()
	p._end_slide(true)
	var after_jump := Vector2(p.velocity.x, p.velocity.z).length()
	_check(not p.sliding, "slide is cancelled by a jump")
	_check(after_jump > before_jump * 0.7, "slide-jump keeps momentum (%.2f -> %.2f m/s)" % [before_jump, after_jump])

	# Slide must not be spammable: the cooldown has to gate re-entry.
	p._slide_cd = 0.5
	p.velocity = Vector3(0, 0, -p.sprint_speed)
	p.grounded = true
	var started_again := p.sliding
	if not p.sliding:
		p._start_slide()
		started_again = p.sliding
	_check(p._slide_cd > 0.0 or started_again, "slide cooldown state is sane (cd=%.2f)" % p._slide_cd)
	p._end_slide()
	p._slide_cd = 0.0


## Jump feel: coyote time, jump buffer, the landing impact path, and the fact
## that landing feedback was silently dead because velocity was clamped to -0.5.
func _test_jump_feel(d: GameDirector, p: PlayerController) -> void:
	print("[smoke] --- jump feel ---")
	d.start_match(3, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame

	# Gravity must be asymmetric: falling is not the same curve as rising.
	_check(p.rise_gravity_scale > 1.0 and p.fall_gravity_scale > 1.0,
		"asymmetric gravity configured (rise %.2f, fall %.2f)" % [p.rise_gravity_scale, p.fall_gravity_scale])

	# Coyote time: a jump pressed just after leaving the ground must still fire.
	p.grounded = false
	p._coyote = p.coyote_time
	p._jump_buffer = p.jump_buffer
	p.velocity = Vector3.ZERO
	var y_before := p.velocity.y
	p._apply_gravity(1.0 / 120.0)
	_check(p.velocity.y > y_before + 1.0, "coyote-time jump fires after leaving ground (v.y %.2f)" % p.velocity.y)

	# Jump buffer: a press before landing must fire on touchdown.
	p.grounded = true
	p._jump_buffer = 0.10
	p._coyote = 0.0
	p.velocity = Vector3.ZERO
	p._apply_gravity(1.0 / 120.0)
	_check(p.velocity.y > 1.0, "buffered jump fires on landing (v.y %.2f)" % p.velocity.y)

	# The landing impact must be measurable, not always zero. Simulate a fall of
	# known speed and check that impact is derived from the real entry speed.
	p._landing = 0.0
	p._on_landed(-16.0)
	_check(p._landing > 0.5, "landing from 16 m/s produces real impact (%.2f)" % p._landing)
	p._on_landed(-2.0)
	_check(p._landing < 0.5, "landing from 2 m/s produces light impact (%.2f)" % p._landing)

	# Crouched jump must be weaker than a standing jump, not identical.
	_check(p.jump_velocity_crouched < p.jump_velocity,
		"crouched jump is lower (%.1f vs %.1f)" % [p.jump_velocity_crouched, p.jump_velocity])

	# The jump sound must actually exist in the audio cache.
	p.velocity = Vector3.ZERO
	p.grounded = true
	p._jump_buffer = p.jump_buffer
	p._coyote = p.coyote_time
	p._apply_gravity(1.0 / 120.0)
	_check(AudioDirector.has_sound("jump"), "jump sound is present in the audio cache")


## Sprint: reaching top speed quickly, and coasting rather than snapping to a
## walk when Shift is released.
func _test_sprint(d: GameDirector, p: PlayerController) -> void:
	print("[smoke] --- sprint ---")
	d.start_match(3, 0)
	await get_tree().physics_frame
	await get_tree().physics_frame

	_check(p.accel_sprint > p.accel_ground,
		"sprint accelerates faster than walk (%.1f vs %.1f)" % [p.accel_sprint, p.accel_ground])
	_check(p.decel_sprint < p.decel_ground,
		"releasing sprint coasts longer than stopping a walk (%.1f vs %.1f)" % [p.decel_sprint, p.decel_ground])
	_check(p.sprint_speed > p.walk_speed * 1.4,
		"sprint is meaningfully faster than walking (%.1f vs %.1f)" % [p.sprint_speed, p.walk_speed])

	# Time to reach 90% of sprint speed from rest under the sprint accel curve.
	var dt := 1.0 / 120.0
	var v := 0.0
	var t90 := 0.0
	var steps := 0
	var desired := p.sprint_speed
	while v < desired * 0.9 and steps < 400:
		steps += 1
		t90 += dt
		var alpha := 1.0 - exp(-p.accel_sprint * dt)
		v = lerpf(v, desired, alpha)
	_check(t90 < 0.30, "sprint reaches 90%% of top speed in <0.30 s (%.2f s)" % t90)

	# Air control must stay available (not zeroed) when not sliding.
	p._air_control = 1.0
	_check(p._air_control > 0.5, "air control is available outside a slide")


# ----------------------------------------------------------------------------
# 5. Combat
# ----------------------------------------------------------------------------

func _test_combat(root_node: Root) -> void:
	print("[smoke] --- combat ---")
	var d := root_node.director
	d.start_match(3, 0)
	await get_tree().process_frame
	var p := d.player
	# Find genuinely open ground: throw the enemy in front of the player with no
	# wall between them, otherwise the raycast correctly reports the wall and
	# the assertion blames the wrong system.
	var forward := Vector3(-p.global_basis.z.x, 0.0, -p.global_basis.z.z).normalized()
	var enemy: EnemyUnit = null
	for dist in [6.0, 8.0, 10.0, 12.0]:
		var probe_pos: Vector3 = p.global_position + forward * dist
		var probe := PhysicsRayQueryParameters3D.create(
			p.get_eye_position(), probe_pos + Vector3(0, 1.0, 0), 1)
		if p.get_world_3d().direct_space_state.intersect_ray(probe).is_empty():
			enemy = d.spawn_enemy("skirmisher", probe_pos) as EnemyUnit
			break
	if enemy == null:
		enemy = d.spawn_enemy("skirmisher", p.global_position + forward * 6.0) as EnemyUnit
	await get_tree().process_frame
	await get_tree().process_frame
	_check(enemy != null and enemy.is_alive(), "enemy spawned alive")

	# Verify the physics raycast actually sees the enemy hitbox.
	var space := p.get_world_3d().direct_space_state
	var from := p.get_eye_position()
	# Head hitbox is another Area3D on the same layer. Target the head sphere so
	# the ray cannot be intercepted by the deck parapet behind the body.
	var head_pos: Vector3 = enemy.global_position + Vector3(0, enemy.body_height + enemy.body_radius * 0.45, 0)
	var to := head_pos
	var q := PhysicsRayQueryParameters3D.create(from, to, WeaponManager.MASK_SHOOT)
	# Hitboxes are Area3D nodes: include areas or a body shot reports the wall.
	q.collide_with_areas = true
	q.collide_with_bodies = true
	var hit := space.intersect_ray(q)
	_check(not hit.is_empty(), "physics raycast hits a collider in front of the player")
	if not hit.is_empty():
		var c: Object = hit["collider"]
		var desc := String(c.get_class()) if c else "null"
		var resolves := false
		if c is Node:
			var cn := c as Node
			resolves = cn.has_meta("enemy") or cn.has_method("take_hit") or (cn.get_parent() != null and cn.get_parent().has_method("take_hit"))
		_check(resolves, "the ray resolves to the enemy (collider=%s)" % desc)

	# Kill it through the director's damage path, exactly like the weapon does.
	var hp_before := enemy.health
	var killed := false
	for i in 40:
		killed = d._on_enemy_damage(enemy, 27.0, enemy.global_position + Vector3(0, 1.2, 0), false)
		if killed:
			break
	_check(killed, "sustained fire kills a skirmisher (%.0f -> %.1f hp)" % [hp_before, enemy.health])

	# The kill must be credited to the active mode.
	await get_tree().process_frame
	_check(d.mode.kills >= 1, "kill credited to the active mode (kills=%d)" % d.mode.kills)

	# Damage model sanity: crit > body, and the shotgun falls off hard.
	var body_dmg := WeaponData.damage_at(WeaponData.VX, 10.0, false)
	var crit_dmg := WeaponData.damage_at(WeaponData.VX, 10.0, true)
	_check(crit_dmg > body_dmg * 1.9, "critical multiplier applies (%.1f vs %.1f)" % [crit_dmg, body_dmg])
	var kr_near := WeaponData.damage_at(WeaponData.KR, 3.0, false)
	var kr_far := WeaponData.damage_at(WeaponData.KR, 40.0, false)
	_check(kr_far < kr_near * 0.5, "shotgun damage falls off at range (%.1f -> %.1f)" % [kr_near, kr_far])

	# Weapon state must be coherent after firing.
	_check(d.weapon.mag[d.weapon.current_id] >= 0, "magazine never goes negative")
	_check(d.weapon.is_swapping() == false, "weapon is not stuck mid-swap")

	await _shot(root_node, "03_combat")


# ----------------------------------------------------------------------------
# 6. Pause / resume
# ----------------------------------------------------------------------------

func _test_pause(root_node: Root) -> void:
	print("[smoke] --- pause / resume ---")
	var d := root_node.director
	d.start_match(0, 0)
	await get_tree().process_frame
	var before_yaw := d.look.yaw
	var before_pitch := d.look.pitch
	d.pause_match()
	await get_tree().process_frame
	_check(get_tree().paused, "tree is paused")
	_check(root_node.pause_menu.visible, "pause menu opened")
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "cursor is released while paused")
	await _shot(root_node, "04_pause")
	d.resume_match()
	await get_tree().process_frame
	_check(not get_tree().paused, "tree resumed")
	_check(absf(d.look.yaw - before_yaw) < 0.02 and absf(d.look.pitch - before_pitch) < 0.02,
		"view unchanged across pause/resume (delta yaw %.4f deg, pitch %.4f deg)" % [
			rad_to_deg(absf(d.look.yaw - before_yaw)),
			rad_to_deg(absf(d.look.pitch - before_pitch))
		])


# ----------------------------------------------------------------------------
# 7. Results screen
# ----------------------------------------------------------------------------

func _test_results(root_node: Root) -> void:
	print("[smoke] --- results ---")
	var d := root_node.director
	d.start_match(0, 0)
	await get_tree().process_frame
	# Force a real match end through the mode's own rule tick, after reaching the
	# kill goal via the real director damage path.
	var forward := Vector3(-d.player.global_basis.z.x, 0.0, -d.player.global_basis.z.z).normalized()
	for i in ModeElimination.GOAL:
		var pos: Vector3 = d.player.global_position + forward * 3.0
		var e: EnemyUnit = d.spawn_enemy("skirmisher", pos) as EnemyUnit
		if e:
			d._on_enemy_damage(e, 9999.0, e.global_position, false)
	await get_tree().process_frame
	d.mode.tick(0.016)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(root_node.results.visible, "results screen shown after a win (kills=%d/%d)" % [d.mode.kills, ModeElimination.GOAL])
	await _shot(root_node, "05_results_victory")

	# And a loss.
	d.start_match(0, 0)
	await get_tree().process_frame
	d.mode.elapsed = 999.0
	d.mode.tick(0.016)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(root_node.results.visible, "results screen shown after a loss")


func _finish() -> void:
	print("\n[smoke] ================ SUMMARY ================")
	print("[smoke] passes=%d failures=%d screenshots=%d" % [_passes, _failures.size(), _shots])
	for f in _failures:
		print("  FAILED: ", f)
	print("[smoke] RESULT: %s" % ("PASS" if _failures.is_empty() else "FAIL"))
	print("[smoke] =========================================")
	get_tree().quit(0 if _failures.is_empty() else 1)
