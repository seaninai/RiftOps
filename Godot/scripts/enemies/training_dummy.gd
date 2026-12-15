class_name TrainingDummy
extends EnemyUnit
## Static target used by 靶场训练. Never moves, never shoots, dies in one hit.
## Subclassing EnemyUnit keeps the hit pipeline, death animation and damage
## numbers identical to a real enemy — that is the point of a training dummy.

func _init() -> void:
	display_name = "训练靶"
	max_health = 1.0
	move_speed = 0.0
	attack_range = 0.0
	attack_damage = 0.0
	accuracy = 0.0
	body_radius = 0.42
	body_height = 1.72
	score_value = 10
	accent = Color(0.96, 0.76, 0.20)


func build_body() -> void:
	var h := body_height
	_plate(Vector3(0, h * 0.55, 0), Vector3(0.72, h * 0.72, 0.32), Color(0.30, 0.29, 0.26))
	_plate(Vector3(0, h * 0.86, 0.0), Vector3(0.42, 0.40, 0.34), Color(0.34, 0.32, 0.28))
	# Concentric scoring rings on the chest: an aim reference, not decoration.
	for i in 3:
		var r := 0.30 - i * 0.09
		_plate(Vector3(0, h * 0.55, 0.18 + i * 0.01), Vector3(r * 2.0, r * 2.0, 0.02),
			Color(0.96, 0.30, 0.18) if i == 0 else Color(0.95, 0.93, 0.90))
	_visor(Vector3(0, h * 0.86, 0.19), Vector3(0.22, 0.08, 0.05), Color(0.0, 0, 0))
	_make_legs(0.22)


func _physics_process(_delta: float) -> void:
	# Deliberately no movement logic: a training target that drifts is useless.
	if state == State.DEAD:
		_tick_death(_delta)
		return


func take_hit(amount: float, hit_position: Vector3, critical: bool) -> bool:
	# One hit always downs a dummy so the player can rapid-cycle practice.
	return super.take_hit(maxf(amount, 5.0), hit_position, critical)
