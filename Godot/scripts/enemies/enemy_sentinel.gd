class_name EnemySentinel
extends EnemyUnit
## 哨戒机 — ranged sniper. Holds distance, telegraphs a slow charged shot, and
## repositions after each one. Forces the player to close the gap under fire.

var charge_shot := true

func _init() -> void:
	display_name = "哨戒机"
	max_health = 96.0
	move_speed = 2.9
	flank_speed = 4.2
	attack_range = 44.0
	prefer_range = 26.0
	attack_damage = 19.0
	attack_cooldown = 2.25
	attack_windup = 0.86
	stagger_resistance = 0.35
	body_radius = 0.40
	body_height = 1.62
	score_value = 180
	sight_range = 78.0
	flank_interval = 2.8
	reposition_chance = 0.62
	accuracy = 0.84
	aggression = 0.9
	accent = Color(0.34, 0.86, 1.0)


func build_body() -> void:
	var h := body_height
	_plate(Vector3(0, h * 0.58, 0), Vector3(0.52, h * 0.56, 0.40), Color(0.17, 0.20, 0.27))
	_plate(Vector3(0, h * 0.58, 0.22), Vector3(0.40, h * 0.40, 0.14), Color(0.24, 0.29, 0.37))
	_plate(Vector3(0, h * 0.92, 0), Vector3(0.34, 0.30, 0.36), Color(0.13, 0.16, 0.22))
	_visor(Vector3(0, h * 0.93, 0.20), Vector3(0.28, 0.10, 0.05))
	# Long barrel = the class is identifiable from across the map.
	var barrel := _plate(Vector3(0, h * 0.66, 0.62), Vector3(0.09, 0.09, 0.82), Color(0.10, 0.12, 0.16))
	barrel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_plate(Vector3(0, h * 0.66, 0.30), Vector3(0.20, 0.16, 0.28), Color(0.22, 0.27, 0.34))
	# Sensor vanes.
	for s in [-1.0, 1.0]:
		_plate(Vector3(s * 0.30, h * 0.86, -0.02), Vector3(0.14, 0.10, 0.30), accent * 0.5, Vector3(0, 0, deg_to_rad(s * 18)))
	_make_legs(0.16)


func _fire() -> void:
	super._fire()
	EventBus.screen_shake.emit(0.15)
