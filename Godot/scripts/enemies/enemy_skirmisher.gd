class_name EnemySkirmisher
extends EnemyUnit
## 侦察机 — fast rusher. Closes distance, flanks constantly, low burst damage.
## Dies to a short rifle burst; punishes a player who ignores a flank.

func _init() -> void:
	display_name = "侦察机"
	max_health = 74.0
	move_speed = 4.35
	flank_speed = 6.9
	attack_range = 12.5
	prefer_range = 5.0
	attack_damage = 6.4
	attack_cooldown = 0.95
	attack_windup = 0.30
	stagger_resistance = 0.0
	body_radius = 0.34
	body_height = 1.34
	score_value = 100
	sight_range = 66.0
	flank_interval = 1.9
	reposition_chance = 0.12
	accuracy = 0.66
	aggression = 1.35
	accent = Color(0.98, 0.42, 0.16)


func build_body() -> void:
	var h := body_height
	# Slim angular chassis: a wedge reads as "fast" even in silhouette.
	_plate(Vector3(0, h * 0.56, 0), Vector3(0.46, h * 0.60, 0.34), Color(0.20, 0.24, 0.31))
	_plate(Vector3(0, h * 0.60, -0.04), Vector3(0.34, h * 0.34, 0.30), Color(0.28, 0.33, 0.41), Vector3(deg_to_rad(-8), 0, 0))
	_plate(Vector3(0, h * 0.90, 0.02), Vector3(0.30, 0.26, 0.32), Color(0.24, 0.29, 0.37), Vector3(deg_to_rad(14), 0, 0))
	_plate(Vector3(0, h * 1.02, 0.0), Vector3(0.20, 0.10, 0.24), Color(0.15, 0.19, 0.26))
	_visor(Vector3(0, h * 0.92, 0.19), Vector3(0.26, 0.07, 0.05))
	# Shoulder vents.
	_plate(Vector3(0.24, h * 0.68, -0.02), Vector3(0.10, 0.22, 0.26), Color(0.16, 0.20, 0.27), Vector3(0, 0, deg_to_rad(12)))
	_plate(Vector3(-0.24, h * 0.68, -0.02), Vector3(0.10, 0.22, 0.26), Color(0.16, 0.20, 0.27), Vector3(0, 0, deg_to_rad(-12)))
	_make_legs(0.13)
