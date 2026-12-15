class_name ModeElimination
extends GameModeBase
## 限时歼灭 — kill N hostiles before the clock runs out.
##
## Tuning note: 120 s / 22 kills means a kill every ~5.5 s. That is a pace
## where the player is always either shooting or moving between targets, which
## is the "modern fast shooter" rhythm we are aiming for.

const TIME := 120.0
const GOAL := 22

var _spawn_timer := 0.0
var _max_alive := 6


func mode_name() -> String:
	return "限时歼灭"


func start() -> void:
	time_limit = TIME
	elapsed = 0.0
	_spawn_timer = 0.0
	_max_alive = 5 + int(director.difficulty_index)
	EventBus.objective_changed.emit("在 %d 秒内击毁 %d 台机甲" % [int(TIME), GOAL], 0.0)
	dir_spawn()
	dir_spawn()
	dir_spawn()


func tick(delta: float) -> void:
	elapsed += delta
	EventBus.mode_progress.emit(float(kills), float(GOAL))
	if kills >= GOAL:
		_finish(true)
		return
	if elapsed >= time_limit:
		_finish(false)
		return

	_spawn_timer -= delta
	var alive_count: int = director.alive_count()
	if _spawn_timer <= 0.0 and alive_count < _max_alive:
		# Keep the arena stocked: the tension in a kill-clock mode is that
		# there is always something to shoot, never a lynchpin target.
		dir_spawn("skirmisher" if randf() < 0.55 else ("bruiser" if randf() < 0.35 else "sentinel"))
		_spawn_timer = 0.85 if alive_count < 3 else 1.35


func on_enemy_killed(unit: Node, position: Vector3, critical: bool) -> void:
	record_kill(unit, critical)
	director.add_streak()


func dir_spawn(kind: String = "") -> void:
	director.spawn_enemy(kind, director.pick_spawn_point(14.0))
