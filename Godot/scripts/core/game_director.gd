class_name GameDirector
extends Node3D
## Owns the match lifecycle: build level, spawn player, run the mode, handle
## pause/resume, and hand the final stats to the UI.
##
## This is the only node that knows about all the systems. Everything else talks
## through EventBus. That keeps "who owns what" answerable from ARCHITECTURE.md.

signal match_state_changed(state: int)

enum State { BOOT, MENU, PLAYING, PAUSED, RESULTS }

const STREAK_WINDOW := 2.6

var state: State = State.BOOT
var mode_id := 0
var difficulty_index := 1

var level: LevelBuilder
var player: PlayerController
var look: PlayerLook
var camera: Camera3D
## Dedicated backdrop camera for the menu. The gameplay camera must never be
## moved by menu animation: doing so left a stale look_at rotation on it, which
## opened each match at the wrong angle and hid the viewmodel.
var menu_camera: Camera3D
var weapon: WeaponManager
var fx: EffectPool
var viewmodel: ViewModel
var mode: GameModeBase

var zones: Array[Dictionary] = []
var streak := 0
var _last_kill_time := -99.0
var _pause_depth := 0


func _ready() -> void:
	_build_world()
	_build_player()
	_build_fx()
	_build_weapons()
	_build_mode()
	_hook_bus()
	GameConfig.apply_quality()
	state = State.MENU


# ----------------------------------------------------------------------------
# Construction
# ----------------------------------------------------------------------------

func _build_world() -> void:
	level = LevelBuilder.new()
	level.name = "Level"
	add_child(level)
	zones = level.zones


func _build_player() -> void:
	look = PlayerLook.new()
	look.name = "Look"
	add_child(look)

	player = PlayerController.new()
	player.name = "Player"
	# Transform must be set AFTER add_child: global_position on a node that is
	# not inside the tree returns Transform3D() and silently drops the spawn.
	add_child(player)
	player.global_position = level.spawn_point

	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = GameConfig.fov
	camera.near = 0.03
	camera.far = 900.0
	camera.current = true
	# The camera is a child of the player so its yaw follows rotation.y, with
	# pitch applied locally. This is the standard arrangement: it makes the
	# weapon's raycast basis identical to the player's view basis.
	player.add_child(camera)

	# Separate backdrop camera. Only one Camera3D can be `current`, so switching
	# between menu and gameplay is a single flag flip with no transform leakage.
	menu_camera = Camera3D.new()
	menu_camera.name = "MenuCamera"
	menu_camera.fov = 62.0
	menu_camera.near = 0.05
	menu_camera.far = 900.0
	menu_camera.current = false
	add_child(menu_camera)

	viewmodel = ViewModel.new()
	viewmodel.name = "ViewModel"
	camera.add_child(viewmodel)

	player.bind(look, camera, viewmodel)
	look.view_changed.connect(_on_look_changed)

	player.health_changed.connect(func(c: float, m: float) -> void:
		EventBus.player_health_changed.emit(c, m)
	)
	player.died.connect(_on_player_died)


func _on_look_changed(yaw: float, pitch: float) -> void:
	# Yaw is owned by the body so movement stays aligned with the view; pitch
	# lives on the camera so the capsule never tips over.
	camera.rotation.x = pitch
	player.rotation.y = yaw
	viewmodel.on_look(pitch)


func _build_fx() -> void:
	fx = EffectPool.new()
	fx.name = "Effects"
	add_child(fx)
	EventBus.impact_effect.connect(fx.impact)


func _build_weapons() -> void:
	weapon = WeaponManager.new()
	weapon.name = "Weapons"
	add_child(weapon)
	weapon.player = player
	weapon.camera = camera
	weapon.on_damage = _on_enemy_damage
	weapon.on_impact = _on_bullet_impact
	viewmodel.bind(weapon, player)
	EventBus.weapon_fired.connect(_on_weapon_fired)


func _build_mode() -> void:
	pass


func start_match(mode_index: int, initial_weapon: int) -> void:
	# The parameter is deliberately NOT named `mode`: `mode` is the live mode
	# instance, and shadowing it made the compiler treat the member as an int.
	mode_id = mode_index
	difficulty_index = clampi(GameConfig.difficulty, 0, 2)
	_clear_enemies()
	fx.clear_all()
	streak = 0
	best_streak = 0
	_last_kill_time = -99.0
	weapon.reset_ammo()
	weapon.set_weapon(initial_weapon, true)
	player.reset_state(level.get_spawn_transform())
	player.global_position = level.spawn_point

	# Restore the gameplay view completely. Leaving menu-camera state behind is
	# exactly what produced a match that opened at a wrong angle with no gun.
	player.visible = true
	player.rotation = Vector3.ZERO
	look.set_view(0.0, 0.0)
	camera.position = Vector3(0.0, player.stand_eye, 0.0)
	camera.rotation = Vector3.ZERO
	camera.fov = GameConfig.fov
	camera.current = true
	if menu_camera:
		menu_camera.current = false
	if viewmodel:
		viewmodel.reset_pose()

	# Free the previous mode first so two modes can never tick at once during a
	# restart or a mode switch.
	if mode != null:
		if mode.has_method("cleanup"):
			mode.call("cleanup")
		mode.queue_free()
		mode = null

	var active_mode: GameModeBase
	match mode_index:
		0:
			active_mode = ModeElimination.new()
		1:
			active_mode = ModeZoneControl.new()
		2:
			active_mode = ModeSurvival.new()
		_:
			active_mode = ModeRange.new()
	mode = active_mode
	add_child(mode)
	mode.setup(self)
	mode.finished.connect(_on_mode_finished)
	mode.start()

	state = State.PLAYING
	look.set_paused(false)
	AudioDirector.play("match_start", -2.0)
	match_state_changed.emit(state)
	GameConfig.last_mode = mode_id
	GameConfig.last_loadout = initial_weapon
	GameConfig.save_settings()


func _hook_bus() -> void:
	EventBus.enemy_damaged.connect(_on_enemy_damaged_fx)
	EventBus.screen_shake.connect(_on_screen_shake)


# ----------------------------------------------------------------------------
# Per-frame
# ----------------------------------------------------------------------------

func _process(delta: float) -> void:
	if state != State.PLAYING:
		if state == State.MENU:
			_idle_camera(delta)
		return

	# Aim state feeds both the weapon (spread) and the camera (FOV).
	var aiming := Input.is_action_pressed("aim") and not weapon.is_reloading() and not player.sliding
	player.aiming = aiming
	look.ads = aiming
	weapon.aiming = aiming
	weapon.move_speed = Vector2(player.velocity.x, player.velocity.z).length()

	_update_fov(delta, aiming, player.sprinting, player.sliding)
	_handle_weapon_input()
	weapon.tick_trigger(delta)
	viewmodel.tick(delta)
	_check_recenter()
	mode.tick(delta)

	# The player is the only thing enemies chase.
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyUnit and (e as EnemyUnit).target == null:
			(e as EnemyUnit).target = player


func _handle_weapon_input() -> void:
	if Input.is_action_just_pressed("weapon_1"):
		weapon.set_weapon(0)
	if Input.is_action_just_pressed("weapon_2"):
		weapon.set_weapon(1)
	if Input.is_action_just_pressed("weapon_3"):
		weapon.set_weapon(2)
	if Input.is_action_just_pressed("weapon_next"):
		weapon.set_weapon((weapon.current_id + 1) % WeaponData.COUNT)
	if Input.is_action_just_pressed("weapon_prev"):
		weapon.set_weapon((weapon.current_id - 1 + WeaponData.COUNT) % WeaponData.COUNT)
	if Input.is_action_just_pressed("reload"):
		weapon.start_reload()


func _check_recenter() -> void:
	if Input.is_action_just_pressed("recenter"):
		look.recenter_pitch()
		camera.rotation.x = 0.0


func _update_fov(delta: float, aiming: bool, sprinting: bool, sliding: bool) -> void:
	var base := GameConfig.fov
	var d := WeaponData.get_def(weapon.current_id)
	var target := base
	if aiming:
		target = base - float(d["ads_fov_reduction"])
	if sprinting:
		target += 5.5
	if sliding:
		target += 3.0
	# Frame-rate independent; the ADS zoom must feel immediate but not jarring.
	camera.fov = lerpf(camera.fov, target, 1.0 - exp(-13.0 * delta))


func _idle_camera(delta: float) -> void:
	# Menu backdrop: a slow orbit over the arena so the menu has a living scene
	# behind it. Driven on a SEPARATE camera so the gameplay camera's transform
	# is never touched by menu animation.
	if menu_camera == null or not menu_camera.current:
		return
	var t := Time.get_ticks_msec() * 0.001
	menu_camera.global_position = Vector3(sin(t * 0.08) * 30.0, 9.0, 18.0 + cos(t * 0.08) * 8.0)
	menu_camera.look_at(Vector3(0, 5.0, -8.0), Vector3.UP)


# ----------------------------------------------------------------------------
# Combat plumbing
# ----------------------------------------------------------------------------

func _on_weapon_fired(weapon_id: int, muzzle: Vector3, shots: int) -> void:
	if not viewmodel:
		return
	if bool(WeaponData.get_def(weapon_id)["tracer_chance"]) and randf() < float(WeaponData.get_def(weapon_id)["tracer_chance"]):
		var end := muzzle + -camera.global_transform.basis.z * 60.0
		fx.tracer(muzzle, end)
	fx.muzzle_flash(muzzle, 1.0 if weapon_id != WeaponData.SR else 1.5)
	viewmodel.on_fire(float(WeaponData.get_def(weapon_id)["kick_visual"]))
	EventBus.screen_shake.emit(float(WeaponData.get_def(weapon_id)["kick_visual"]) * 2.6 * GameConfig.shake_strength)
	if bool(WeaponData.get_def(weapon_id).get("shell_eject", false)) and shots >= 1:
		var right := camera.global_transform.basis.x
		var up := camera.global_transform.basis.y
		fx.eject_shell(muzzle + right * 0.10 + up * 0.02, right + up * 0.4)


func _on_bullet_impact(position: Vector3, normal: Vector3, kind: int) -> void:
	if kind == 0:
		fx.impact(position, normal, 0)
		fx.decal(position, normal)
	elif kind == 1:
		fx.impact(position, normal, 1)


## Returns true if the hit killed the unit. Called by the weapon raycast.
func _on_enemy_damage(enemy: Node, damage: float, hit_position: Vector3, critical: bool) -> bool:
	if enemy == null or not enemy.has_method("take_hit"):
		return false
	var killed: bool = enemy.take_hit(damage, hit_position, critical)
	EventBus.damage_number.emit(hit_position, damage, critical)
	if killed:
		AudioDirector.play("headshot_kill" if critical else "kill", -1.0)
	else:
		AudioDirector.play("hit_crit" if critical else "hit_body", -3.0)
	return killed


func _on_enemy_damaged_fx(_enemy: Node, _amount: float, hit_position: Vector3, critical: bool) -> void:
	fx.impact(hit_position, Vector3.UP, 2 if critical else 1)


func _on_screen_shake(strength: float) -> void:
	# Camera3D has no built-in shake, and moving the camera directly would fight
	# the mouse look. The viewmodel absorbs the weapon kick; the only extra
	# channel left is a brief FOV punch, which sells weight without touching aim.
	if camera == null or strength <= 0.0:
		return
	camera.fov = camera.fov - clampf(strength * 1.8, 0.0, 1.2)


func _on_player_died() -> void:
	if mode:
		mode.on_player_died()


# ----------------------------------------------------------------------------
# Enemy factory
# ----------------------------------------------------------------------------

func spawn_enemy(kind: String, position: Vector3, is_target: bool = false) -> Node:
	var enemy: EnemyUnit
	if is_target or kind == "target":
		enemy = TrainingDummy.new()
	elif kind == "bruiser":
		enemy = EnemyBruiser.new()
	elif kind == "sentinel":
		enemy = EnemySentinel.new()
	else:
		enemy = EnemySkirmisher.new()
	enemy.name = "Enemy"
	add_child(enemy)
	# Spawn from the arena floor, never from an arbitrary Y: the spawn tables are
	# 2D (x, z) and a stale Y put units underground where they slid out of play.
	enemy.global_position = Vector3(position.x, 0.05, position.z)
	enemy.target = player
	enemy.died.connect(_on_enemy_died)
	return enemy


func _on_enemy_died(unit: Node, position: Vector3, critical: bool) -> void:
	if state != State.PLAYING:
		return
	if unit is TrainingDummy:
		_mode_kill(unit, position, critical)
		return
	_mode_kill(unit, position, critical)


func _mode_kill(unit: Node, position: Vector3, critical: bool) -> void:
	if mode:
		mode.on_enemy_killed(unit, position, critical)
	EventBus.enemy_killed.emit(unit, position, critical, weapon.current_id)
	EventBus.impact_effect.emit(position, Vector3.UP, 3)


func add_streak() -> void:
	var now := mode.elapsed if mode else 0.0
	if now - _last_kill_time <= STREAK_WINDOW:
		streak += 1
	else:
		streak = 1
	_last_kill_time = now
	best_streak = maxi(best_streak, streak)
	EventBus.kill_streak.emit(streak)
	if streak > 0 and streak % 3 == 0:
		# Every third chained kill refunds ability charge and heals, which is
		# what makes pushing forward profitable instead of risky.
		player.heal(18.0)
		EventBus.toast.emit("连击 × %d · 生命恢复 +18" % streak)


func best_streak_holder(_x: int) -> void:
	pass


func alive_count() -> int:
	var n := 0
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is EnemyUnit and (e as EnemyUnit).is_alive():
			n += 1
	return n


## Serialised at the end of match for the results screen.
var best_streak := 0


func pick_spawn_point(min_distance: float) -> Vector3:
	return level.pick_spawn_position(player.global_position, min_distance)


func pick_spawn_point_from(avoid: Vector3, min_distance: float) -> Vector3:
	var best := Vector3.ZERO
	var best_d := -1.0
	for p: Vector3 in level.enemy_spawn_points:
		var d := p.distance_to(avoid)
		if d >= min_distance and d > best_d:
			best = p
			best_d = d
	return best if best_d >= 0.0 else level.pick_spawn_position(avoid, min_distance)


func full_resupply() -> void:
	weapon.reset_ammo()
	player.heal(player.max_health)


func respawn_player() -> void:
	player.reset_state(level.get_spawn_transform())
	player.global_position = level.spawn_point


func _clear_enemies() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.queue_free()


# ----------------------------------------------------------------------------
# Pause / resume / results
# ----------------------------------------------------------------------------

func pause_match() -> void:
	if state != State.PLAYING:
		return
	state = State.PAUSED
	get_tree().paused = true
	look.set_paused(true)
	match_state_changed.emit(state)


func resume_match() -> void:
	if state != State.PAUSED:
		return
	get_tree().paused = false
	state = State.PLAYING
	# Re-capture only after the menu has closed, so the click that dismissed it
	# cannot also be read as a mouse-motion spike.
	look.set_paused(false)
	match_state_changed.emit(state)


func _on_mode_finished(victory: bool) -> void:
	if state != State.PLAYING:
		return
	state = State.RESULTS
	look.set_paused(true)
	AudioDirector.play("victory" if victory else "defeat", -2.0)
	var stats: Dictionary = mode.build_stats() if mode else {}
	stats["victory"] = victory
	stats["difficulty"] = difficulty_index
	EventBus.match_ended.emit(victory, stats)
	match_state_changed.emit(state)


func return_to_menu() -> void:
	get_tree().paused = false
	state = State.MENU
	_clear_enemies()
	if mode and mode.has_method("cleanup"):
		mode.call("cleanup")
	look.set_paused(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if player:
		player.visible = true
		player.rotation = Vector3.ZERO
	if look:
		look.set_view(0.0, 0.0)
	if camera:
		camera.rotation = Vector3.ZERO
		camera.current = false
	if menu_camera:
		menu_camera.current = true
		var t := Time.get_ticks_msec() * 0.001
		menu_camera.global_position = Vector3(sin(t * 0.08) * 30.0, 9.0, 18.0 + cos(t * 0.08) * 8.0)
		menu_camera.look_at(Vector3(0, 5.0, -8.0), Vector3.UP)
	match_state_changed.emit(state)
