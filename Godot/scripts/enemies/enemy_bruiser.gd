class_name EnemyBruiser
extends EnemyUnit
## 重装机 — slow tank. Soaks a full magazine, hits hard, and barely flinches.
## Its job is to force the player to move instead of standing still and trading.

var charge_speed := 9.5
var _charging := false

func _init() -> void:
	display_name = "重装机"
	max_health = 210.0
	move_speed = 2.45
	flank_speed = 3.1
	attack_range = 22.0
	prefer_range = 6.5
	attack_damage = 15.5
	attack_cooldown = 1.75
	attack_windup = 0.62
	stagger_resistance = 0.72
	body_radius = 0.62
	body_height = 1.86
	score_value = 250
	sight_range = 58.0
	flank_interval = 5.5
	reposition_chance = 0.18
	accuracy = 0.78
	aggression = 0.75
	accent = Color(1.0, 0.72, 0.10)


func build_body() -> void:
	var h := body_height
	# Heavy blocky hull with visible armour plating — the silhouette must read
	# as "expensive to kill" at a glance.
	_plate(Vector3(0, h * 0.52, 0), Vector3(1.02, h * 0.66, 0.72), Color(0.17, 0.20, 0.26))
	_plate(Vector3(0, h * 0.52, 0.30), Vector3(0.86, h * 0.44, 0.16), Color(0.26, 0.31, 0.38))
	_plate(Vector3(0, h * 0.86, 0.0), Vector3(0.66, h * 0.30, 0.60), Color(0.21, 0.25, 0.32))
	_plate(Vector3(0, h * 0.99, 0.0), Vector3(0.46, 0.18, 0.46), Color(0.14, 0.17, 0.23))
	_visor(Vector3(0, h * 0.88, 0.29), Vector3(0.40, 0.10, 0.06))
	# Armour shoulders.
	for s in [-1.0, 1.0]:
		_plate(Vector3(s * 0.52, h * 0.70, 0.0), Vector3(0.26, h * 0.42, 0.52), Color(0.22, 0.27, 0.34), Vector3(0, 0, deg_to_rad(-s * 10)))
		_plate(Vector3(s * 0.52, h * 0.86, 0.0), Vector3(0.30, 0.14, 0.56), accent * 0.6)
	# Heavy back pack.
	_plate(Vector3(0, h * 0.60, -0.42), Vector3(0.72, h * 0.52, 0.26), Color(0.12, 0.15, 0.21))
	_make_legs(0.26)


func _begin_attack() -> void:
	super._begin_attack()
	_charging = true


func _act(delta: float, sight: bool, dist: float, valid: bool) -> void:
	# The bruiser telegraphs a lunge: it accelerates at the player during the
	# windup so the attack is dodgeable by sidestepping rather than by backing up.
	if state == State.ATTACK and _charging and valid:
		_charging = false
		if dist < attack_range:
			var dir := (target.global_position - global_position)
			dir.y = 0.0
			if dir.length() > 0.01:
				dir = dir.normalized()
				velocity.x = dir.x * charge_speed
				velocity.z = dir.z * charge_speed
				_apply_gravity(delta)
				move_and_slide()
				_animate(delta, charge_speed)
				EventBus.screen_shake.emit(0.35)
				AudioDirector.play_at("land", global_position, -3.0, -0.3)
				return
	super._act(delta, sight, dist, valid)


func _fire() -> void:
	super._fire()
	EventBus.screen_shake.emit(0.22)
