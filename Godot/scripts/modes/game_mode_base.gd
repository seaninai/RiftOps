class_name GameModeBase
extends Node
## Mode contract. The director owns lifecycle; each mode owns rules.
##
## A mode must implement:
##   setup(director)        — grab references, seed state
##   start()                — begin the clock / first wave
##   tick(delta)            — advance rules
##   on_enemy_killed(unit, position, critical)
##   on_player_died()
##   build_stats() -> Dictionary
##
## Modes never touch the HUD directly; they emit through EventBus.

enum Kind { ELIMINATION, ZONE_CONTROL, SURVIVAL, RANGE }

signal finished(victory: bool)

const DIFFICULTY_SCALE := [0.85, 1.0, 1.3]

var director: Node
var time_limit := 0.0
var elapsed := 0.0
var kills := 0
var crits := 0
var score := 0
var best_streak := 0
var finished_ := false


func setup(d: Node) -> void:
	director = d


func start() -> void:
	pass


func tick(_delta: float) -> void:
	pass


func on_enemy_killed(_unit: Node, _position: Vector3, _critical: bool) -> void:
	pass


func on_player_died() -> void:
	_finish(false)


func build_stats() -> Dictionary:
	return {
		"mode_name": mode_name(),
		"kills": kills,
		"crits": crits,
		"score": score,
		"time": elapsed,
		"best_streak": best_streak,
		"accuracy": accuracy(),
	}


func mode_name() -> String:
	return "未命名"


func accuracy() -> float:
	var shots: int = director.weapon.shots_fired if director and director.weapon else 0
	var hits: int = director.weapon.hits if director and director.weapon else 0
	if shots <= 0:
		return 0.0
	return clampf(float(hits) / float(shots), 0.0, 1.0)


func _finish(victory: bool) -> void:
	if finished_:
		return
	finished_ = true
	finished.emit(victory)


func time_left() -> float:
	return maxf(0.0, time_limit - elapsed)


func record_kill(unit: Node, critical: bool) -> void:
	kills += 1
	if critical:
		crits += 1
	var value: int = 150 if critical else 100
	if unit:
		value = int(unit.score_value) * (1.5 if critical else 1.0)
	score += int(value)
