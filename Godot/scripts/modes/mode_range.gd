class_name ModeRange
extends GameModeBase
## 靶场训练 — no clock, no fail state. Static targets on the arena floor plus
## an optional dummy that shoots back. Exists so a player can tune sensitivity
## and learn recoil control in a place where nothing punishes a mistake.

const SHOOTERS := 3

var _dummies: Array[Node] = []
var _targets: Array[Node] = []
var _dummy_kills := 0


func mode_name() -> String:
	return "靶场训练"


func start() -> void:
	elapsed = 0.0
	time_limit = 0.0
	EventBus.objective_changed.emit("靶场 · 自由练习，无时间限制", 0.0)
	EventBus.mode_progress.emit(0.0, 1.0)
	_spawn_dummies()
	AudioDirector.play("match_start", -90.0)


## Three training dummies spaced 12 / 24 / 40 m from the spawn point so the
## player can measure spread at the ranges that actually matter.
func _spawn_dummies() -> void:
	var p: Node3D = director.player
	var forward := -p.global_transform.basis.z
	# Snap to the arena floor so the dummies are always level with the player.
	var pos: Vector3 = p.global_position
	for i in SHOOTERS:
		var dist := 14.0 + i * 13.0
		var offset := Vector3(forward.x, 0.0, forward.z).normalized() * dist
		var spawn := Vector3(pos.x + offset.x, 1.0, pos.z + offset.z)
		var u: Node = director.spawn_enemy("target", spawn, true)
		if u:
			_targets.append(u)
			_dummies.append(u)


func tick(delta: float) -> void:
	elapsed += delta
	EventBus.mode_progress.emit(float(kills), float(maxi(kills, 1)))
	# Respawn a dummy once one goes down, so the range is never empty.
	if _targets.size() > 0 and director.alive_count() == 0:
		_targets.clear()
		_spawn_dummies()


func on_enemy_killed(_unit: Node, _position: Vector3, _critical: bool) -> void:
	_dummy_kills += 1
	kills = _dummy_kills
	AudioDirector.play("hit_crit", -6.0)


func on_player_died() -> void:
	# Training mode never ends on death: it respawns and keeps going.
	director.respawn_player()
