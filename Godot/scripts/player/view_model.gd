class_name ViewModel
extends Node3D
## First-person weapon + arms, built procedurally and animated in code.
##
## Why procedural: a hand-modelled weapon and hands would need artist time we
## do not have, and a rigged glTF with mismatched proportions reads worse than a
## deliberate hard-surface silhouette. This builds a clean sci-fi carbine from
## beveled boxes with correct PBR values, then drives it with layered animation
## (idle, bob, sway, recoil, reload, swap) the same way AAA FPSes layer them.
##
## Layer order matters — grouped so a lower layer cannot cancel a higher one:
##   1. base pose (position per weapon)
##   2. locomotion bob (sin on the walk phase)
##   3. sway (lagged against look input)
##   4. recoil (spring back after each shot)
##   5. reload / swap (an animation curve that overrides everything)

const BASE_POS := Vector3(0.105, -0.088, -0.40)
## Rig geometry scale. The position offset above lives on the PARENT node, so it
## is not affected by this. 0.62 with a 40 cm standoff puts the receiver at
## roughly a fifth of the screen height — the proportion most shooters use.
const RIG_SCALE := 0.62

var weapon: WeaponManager
var player: PlayerController

var _root: Node3D
var _geom: Node3D
var _arms: Node3D
var _models: Array[Node3D] = []
var _muzzle_anchors: Array[Node3D] = []
var _current_id := -1

# Animation state.
var _bob_phase := 0.0
var _recoil := 0.0
var _recoil_vel := 0.0
var _sway := Vector2.ZERO
var _sway_target := Vector2.ZERO
var _last_pitch := 0.0
var _ads := 0.0
var _swap_t := 1.0
var _reload_t := 0.0
var _kick_extra := 0.0


func _ready() -> void:
	_root = Node3D.new()
	_root.name = "Rig"
	# The scale lives on an INNER node. Scaling the outer rig also scales the
	# position offsets, which pulled the weapon to z=-0.16 m — inside the near
	# plane, filling a third of the screen. Split the two.
	_geom = Node3D.new()
	_geom.name = "Geom"
	_geom.scale = Vector3(RIG_SCALE, RIG_SCALE, RIG_SCALE)
	_root.add_child(_geom)
	add_child(_root)
	_arms = Node3D.new()
	_arms.name = "Arms"
	_geom.add_child(_arms)
	_build_models()
	_build_hands()


func bind(w: WeaponManager, p: PlayerController) -> void:
	weapon = w
	player = p
	if w:
		EventBus.weapon_switched.connect(_on_weapon_switched)
		set_weapon_now(w.current_id)


func _on_weapon_switched(id: int, _display_name: String) -> void:
	_swap_t = 0.0
	set_weapon_now_delayed(id)


func set_weapon_now_delayed(id: int) -> void:
	# The swap animation plays the old gun away and the new one in; we simply
	# hide everything during the dip and swap at the midpoint.
	var tw := create_tween()
	tw.tween_callback(func() -> void: set_weapon_now(id)).set_delay(0.18)


func set_weapon_now(id: int) -> void:
	_current_id = id
	for i in _models.size():
		_models[i].visible = (i == id)
	# Reset the animation accumulators so a fresh match never inherits a
	# half-played recoil or reload arc.
	reset_pose()


## Clears all animation offsets. Called on match start.
func reset_pose() -> void:
	_recoil = 0.0
	_recoil_vel = 0.0
	_sway = Vector2.ZERO
	_sway_target = Vector2.ZERO
	_bob_phase = 0.0
	_swap_t = 1.0
	_reload_t = 0.0
	_kick_extra = 0.0
	_ads = 0.0


# ----------------------------------------------------------------------------
# Construction
# ----------------------------------------------------------------------------

func _build_models() -> void:
	_models.clear()
	_muzzle_anchors.clear()
	for id in WeaponData.COUNT:
		var m := Node3D.new()
		m.name = "Weapon%d" % id
		_geom.add_child(m)
		_models.append(m)
		var muzzle := Node3D.new()
		muzzle.name = "Muzzle"
		m.add_child(muzzle)
		_muzzle_anchors.append(muzzle)
		match id:
			WeaponData.VX:
				_build_rifle(m, muzzle)
			WeaponData.KR:
				_build_shotgun(m, muzzle)
			WeaponData.SR:
				_build_sniper(m, muzzle)
		m.visible = false


func _mat(albedo: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metallic
	m.roughness = roughness
	return m


func _part(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	# First-person weapon must not cast shadows into the world: it would
	# produce a giant shadow across the player's view.
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _glow(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 4.0
	m.roughness = 0.2
	return _part(parent, pos, size, m)


func _build_rifle(root: Node3D, muzzle: Node3D) -> void:
	var body := _mat(Color(0.33, 0.36, 0.42), 0.55, 0.48)
	var dark := _mat(Color(0.20, 0.22, 0.26), 0.45, 0.62)
	var accent := _mat(Color(0.10, 0.42, 0.55), 0.4, 0.35)
	# Receiver.
	_part(root, Vector3(0, 0, 0), Vector3(0.10, 0.13, 0.46), body)
	_part(root, Vector3(0, 0.075, 0.02), Vector3(0.075, 0.035, 0.40), dark)
	# Handguard.
	_part(root, Vector3(0, 0.005, -0.34), Vector3(0.082, 0.098, 0.34), dark)
	for i in 3:
		_glow(root, Vector3(0.043, -0.005, -0.24 - i * 0.075), Vector3(0.006, 0.055, 0.05), Color(0.22, 0.78, 1.0))
	# Barrel + muzzle brake.
	_part(root, Vector3(0, 0.01, -0.60), Vector3(0.030, 0.030, 0.22), dark)
	_part(root, Vector3(0, 0.01, -0.72), Vector3(0.046, 0.046, 0.055), body)
	muzzle.position = Vector3(0, 0.01, -0.76)
	# Magazine + grip.
	_part(root, Vector3(0, -0.115, -0.02), Vector3(0.055, 0.16, 0.11), dark, Vector3(deg_to_rad(-8), 0, 0))
	_part(root, Vector3(0, -0.115, 0.12), Vector3(0.048, 0.135, 0.062), dark, Vector3(deg_to_rad(18), 0, 0))
	# Optic: a small red-dot tube with an emissive reticle.
	_part(root, Vector3(0, 0.135, 0.04), Vector3(0.070, 0.075, 0.13), body)
	_glow(root, Vector3(0, 0.135, -0.033), Vector3(0.030, 0.030, 0.004), Color(1.0, 0.28, 0.18))
	# Stock.
	_part(root, Vector3(0, -0.01, 0.30), Vector3(0.072, 0.10, 0.18), body)
	_part(root, Vector3(0, -0.06, 0.36), Vector3(0.06, 0.055, 0.10), dark)
	# Accent stripe.
	_glow(root, Vector3(0, 0.062, 0.10), Vector3(0.076, 0.008, 0.09), Color(0.20, 0.72, 0.92))


func _build_shotgun(root: Node3D, muzzle: Node3D) -> void:
	var body := _mat(Color(0.20, 0.14, 0.10), 0.65, 0.45)
	var dark := _mat(Color(0.09, 0.08, 0.075), 0.55, 0.6)
	var steel := _mat(Color(0.25, 0.26, 0.28), 0.9, 0.3)
	_part(root, Vector3(0, 0, 0), Vector3(0.115, 0.145, 0.40), body)
	# Twin tubes: reads instantly as a shotgun.
	_part(root, Vector3(-0.032, 0.01, -0.36), Vector3(0.052, 0.052, 0.30), steel)
	_part(root, Vector3(0.032, 0.01, -0.36), Vector3(0.052, 0.052, 0.30), steel)
	muzzle.position = Vector3(0, 0.01, -0.54)
	# Shell tube under the barrel.
	_part(root, Vector3(0, -0.075, -0.28), Vector3(0.046, 0.046, 0.30), dark)
	_part(root, Vector3(0, -0.075, -0.06), Vector3(0.058, 0.12, 0.10), body, Vector3(deg_to_rad(-20), 0, 0))
	# Pump grip.
	_part(root, Vector3(0, -0.05, -0.22), Vector3(0.085, 0.06, 0.12), body)
	for i in 4:
		_part(root, Vector3(0, -0.078, -0.26 + i * 0.025), Vector3(0.088, 0.008, 0.014), dark)
	# Stock.
	_part(root, Vector3(0, -0.015, 0.28), Vector3(0.08, 0.115, 0.20), body)
	_glow(root, Vector3(0, 0.075, 0.02), Vector3(0.09, 0.006, 0.16), Color(1.0, 0.55, 0.14))


func _build_sniper(root: Node3D, muzzle: Node3D) -> void:
	var body := _mat(Color(0.13, 0.14, 0.18), 0.8, 0.32)
	var dark := _mat(Color(0.07, 0.07, 0.09), 0.65, 0.5)
	var glass := _mat(Color(0.05, 0.14, 0.20), 0.1, 0.05)
	# Long receiver.
	_part(root, Vector3(0, 0, 0.02), Vector3(0.088, 0.115, 0.62), body)
	# Long barrel with a rail-shroud.
	_part(root, Vector3(0, 0.008, -0.62), Vector3(0.034, 0.034, 0.46), dark)
	_part(root, Vector3(0, 0.008, -0.86), Vector3(0.028, 0.028, 0.09), body)
	muzzle.position = Vector3(0, 0.008, -0.94)
	# Scope: a big tube, deliberately oversized so the class reads instantly.
	var scope := Node3D.new()
	scope.position = Vector3(0, 0.155, 0.04)
	root.add_child(scope)
	_part(scope, Vector3.ZERO, Vector3(0.078, 0.078, 0.34), dark)
	_glow(scope, Vector3(0, 0, -0.17), Vector3(0.052, 0.052, 0.006), Color(0.32, 0.62, 1.0))
	_part(scope, Vector3(0, 0, 0.175), Vector3(0.058, 0.058, 0.02), glass)
	# Scope mounts.
	_part(scope, Vector3(0, -0.075, -0.09), Vector3(0.045, 0.055, 0.05), body)
	_part(scope, Vector3(0, -0.075, 0.09), Vector3(0.045, 0.055, 0.05), body)
	# Bipod.
	_part(root, Vector3(0.055, -0.08, -0.44), Vector3(0.014, 0.14, 0.014), dark, Vector3(0, 0, deg_to_rad(22)))
	_part(root, Vector3(-0.055, -0.08, -0.44), Vector3(0.014, 0.14, 0.014), dark, Vector3(0, 0, deg_to_rad(-22)))
	# Magazine + grip + stock.
	_part(root, Vector3(0, -0.115, 0.06), Vector3(0.05, 0.13, 0.10), dark, Vector3(deg_to_rad(-6), 0, 0))
	_part(root, Vector3(0, -0.12, 0.22), Vector3(0.045, 0.125, 0.058), dark, Vector3(deg_to_rad(16), 0, 0))
	_part(root, Vector3(0, -0.005, 0.42), Vector3(0.075, 0.115, 0.20), body)
	_glow(root, Vector3(0, 0.055, -0.18), Vector3(0.082, 0.006, 0.10), Color(0.62, 0.48, 1.0))


func _build_hands() -> void:
	# Gloved hands: a sleeve block plus a hand block wrapping the grip. Two
	# simple volumes read better than a badly-weighted rigged hand.
	var glove := _mat(Color(0.14, 0.15, 0.17), 0.2, 0.72)
	var sleeve := _mat(Color(0.22, 0.25, 0.28), 0.1, 0.85)
	var cuff := _glow_plain(Color(0.18, 0.62, 0.78))

	for s in [-1.0, 1.0]:
		# Right hand on the grip, left on the handguard.
		var hand := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.075, 0.085, 0.11)
		hand.mesh = bm
		hand.material_override = glove
		hand.position = Vector3(s * 0.035, -0.13, 0.02) if s > 0 else Vector3(s * 0.02, -0.055, -0.30)
		hand.rotation = Vector3(deg_to_rad(-16), 0, deg_to_rad(s * 8))
		hand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arms.add_child(hand)

		var forearm := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(0.085, 0.085, 0.30)
		forearm.mesh = fm
		forearm.material_override = sleeve
		forearm.position = hand.position + Vector3(s * 0.03, -0.05, 0.20)
		forearm.rotation = Vector3(deg_to_rad(-24), 0, deg_to_rad(s * 10))
		forearm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arms.add_child(forearm)

		var band := MeshInstance3D.new()
		var bbm := BoxMesh.new()
		bbm.size = Vector3(0.09, 0.09, 0.035)
		band.mesh = bbm
		band.material_override = cuff
		band.position = forearm.position + Vector3(0, 0.0, -0.10)
		band.rotation = forearm.rotation
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arms.add_child(band)

	_arms.position = Vector3.ZERO
	_arms.rotation = Vector3.ZERO


func _glow_plain(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 1.8
	m.roughness = 0.4
	return m


# ----------------------------------------------------------------------------
# Animation
# ----------------------------------------------------------------------------

func on_look(pitch: float) -> void:
	# Sway is driven by the *change* in view angle, not the absolute angle,
	# otherwise the gun would sit tilted while aiming up.
	var d := pitch - _last_pitch
	_last_pitch = pitch
	_sway_target.y -= clampf(d * 2.4, -0.05, 0.05)


func on_fire(kick: float) -> void:
	_recoil_vel += kick * 14.0
	_kick_extra = maxf(_kick_extra, kick)


func tick(delta: float) -> void:
	if _current_id < 0 or weapon == null:
		return
	var model := _models[_current_id]

	# ---- ADS blend -------------------------------------------------------
	var want_ads := 1.0 if weapon.aiming else 0.0
	_ads = lerpf(_ads, want_ads, 1.0 - exp(-16.0 * delta))

	# ---- Bob -------------------------------------------------------------
	var speed: float = player.move_intensity if player else 0.0
	var grounded := player.grounded if player else true
	var sliding := player.sliding if player else false
	if grounded and not sliding:
		_bob_phase += delta * (6.5 + speed * 7.5)
	var bob_amp := 0.014 * speed * GameConfig.view_bob_strength * (1.0 - _ads * 0.75)
	var bob := Vector3(
		sin(_bob_phase) * bob_amp,
		absf(cos(_bob_phase * 0.5)) * bob_amp * 0.8 - bob_amp * 0.4,
		0.0
	)

	# ---- Sway ------------------------------------------------------------
	_sway = _sway.lerp(_sway_target, 1.0 - exp(-11.0 * delta))
	_sway_target = _sway_target.lerp(Vector2.ZERO, 1.0 - exp(-7.0 * delta))
	if absf(_sway.length()) < 0.0004:
		_sway = Vector2.ZERO

	# ---- Recoil spring ---------------------------------------------------
	_recoil = _recoil + _recoil_vel * delta
	_recoil_vel -= _recoil * 240.0 * delta
	_recoil_vel *= exp(-9.0 * delta)
	_recoil = clampf(_recoil, 0.0, 0.16)
	_kick_extra = maxf(0.0, _kick_extra - delta * 2.2)

	# ---- Swap / reload overlays -----------------------------------------
	_swap_t = minf(1.0, _swap_t + delta / 0.45)
	var swap_lift := sin(PI * _swap_t) * 0.30
	_reload_t = weapon.reload_progress()
	var reload_lift := 0.0
	var reload_tilt := 0.0
	if weapon.is_reloading():
		var rp := _reload_t
		# A down-up-down arc: the gun dips, tilts, comes back.
		reload_lift = sin(PI * clampf(rp * 1.15, 0.0, 1.0)) * 0.19
		reload_tilt = sin(PI * clampf(rp * 1.15, 0.0, 1.0)) * 0.55

	# ---- Compose base pose ----------------------------------------------
	var d := WeaponData.get_def(_current_id)
	var ads_pos := Vector3(0.0, 0.035, 0.10)
	if _current_id == WeaponData.SR:
		# Scoped weapons go fully to the optic centre when aiming.
		ads_pos = Vector3(0.0, 0.052, 0.085)
	var base := BASE_POS.lerp(ads_pos, _ads)

	# The root carries position and rotation in raw camera space; the Geom child
	# only carries scale. Keeping them apart is what makes the standoff distance
	# independent of the model scale — the bug that twice put the gun against
	# the near plane.
	var pos := base + bob
	pos.y -= swap_lift
	pos.y -= reload_lift
	pos.z += _recoil * 0.85
	pos.x += _sway.x
	pos.y += _sway.y
	# Sprinting pulls the gun down and in — a readable "not ready" state.
	if player and player.sprinting:
		pos += Vector3(-0.045, -0.045, 0.05)
		pos.z += 0.02
	# Sliding drops the weapon low and angles it, so the silhouette matches what
	# the body is actually doing. Without this the gun stayed at eye level while
	# the camera sank, which read as the weapon floating.
	var slide_k := 0.0
	if player and player.sliding:
		slide_k = clampf(player.move_intensity * 1.5, 0.0, 1.0)
		pos += Vector3(0.012, -0.055, 0.03) * slide_k

	_root.position = pos
	_root.rotation = Vector3(
		_recoil * 3.3 + _sway.y * 1.6 - reload_tilt,
		_sway.x * 2.2 + (0.055 if player and player.sprinting else 0.0),
		(0.035 if player and player.sprinting else 0.0) + _sway.x * 1.2 - 0.16 * slide_k,
	)
	# Idle breathing so the gun is never perfectly static.
	_root.position.y += sin(Time.get_ticks_msec() * 0.0016) * 0.0022

	# Model-local offsets stay tiny: only a hair of extra recoil travel so the
	# receiver and the hands do not visually separate.
	for m in _models:
		if m.visible:
			m.position = Vector3(0.0, 0.0, _recoil * 0.10)


func muzzle_world_position() -> Vector3:
	if _current_id < 0:
		return global_position
	return _muzzle_anchors[_current_id].global_position
