class_name ModeSurvival
extends GameModeBase
## 波次生存 — five escalating waves, full resupply between waves.
##
## Wave composition ramps difficulty by *mixing* archetypes rather than by
## inflating health. A wave of 5 skirmishers and a wave of 2 bruisers + 3
## sentinels demand completely different movement, which keeps wave 5 from
## feeling like wave 1 with bigger numbers.

const WAVES := 5
const WAVE_COUNTS := [5, 7, 9, 11, 13]
## Intermission gives the player time to reposition and reload; 7 s is enough
## to heal to full at the 24 hp/s regen rate without feeling like a cutscene.
const INTERMISSION := 7.0

var wave := 0
var remaining_in_wave := 0
var _spawn_timer := 0.0
var _intermission := 0.0
var _in_intermission := false


func mode_name() -> String:
	return "波次生存"


func start() -> void:
	elapsed = 0.0
	wave = 0
	remaining_in_wave = 0
	_in_intermission = false
	_intermission = 0.0
	_begin_wave()


func _begin_wave() -> void:
	wave += 1
	remaining_in_wave = WAVE_COUNTS[mini(wave - 1, WAVE_COUNTS.size() - 1)]
	_spawn_timer = 0.0
	_in_intermission = false
	EventBus.wave_changed.emit(wave, WAVES)
	EventBus.objective_changed.emit("第 %d / %d 波 · 消灭 %d 台机甲" % [wave, WAVES, remaining_in_wave], 0.0)
	AudioDirector.play("match_start", -6.0)
	_explode_spawns("")


func _explode_spawns(kind: String) -> void:
	# Spawn the first third immediately so the wave starts with immediate
	# contact, and the rest trickle in so the player is never ambushed by a
	# wall of enemies at once.
	var burst := int(remaining_in_wave / 3.0) + 1
	for i in burst:
		if remaining_in_wave <= 0:
			return
		var k := kind
		if k == "":
			k = _pick_kind()
		director.spawn_enemy(k, director.pick_spawn_point(18.0))
		remaining_in_wave -= 1


func _pick_kind() -> String:
	var roll := randf()
	# Later waves skew toward heavier units.
	var heavy_bias := clampf(float(wave - 1) / float(maxi(WAVES - 1, 1)), 0.0, 1.0)
	if roll < 0.62 - heavy_bias * 0.28:
		return "skirmisher"
	if roll < 0.86 - heavy_bias * 0.10:
		return "bruiser"
	return "sentinel"


func WAVE_MAX(v: int) -> int:
	return maxi(v, 1)


func tick(delta: float) -> void:
	elapsed += delta

	if _in_intermission:
		_intermission -= delta
		EventBus.mode_progress.emit(clampf(1.0 - _intermission / INTERMISSION, 0.0, 1.0), 1.0)
		if _intermission <= 0.0:
			_build_wave()
		return

	EventBus.mode_progress.emit(float(kills), float(_total_goal()))

	if remaining_in_wave > 0:
		_spawn_timer -= delta
		var alive_count: int = director.alive_count()
		var cap := 5 + wave
		if _spawn_timer <= 0.0 and alive_count < cap:
			director.spawn_enemy(_pick_kind(), director.pick_spawn_point(17.0))
			remaining_in_wave -= 1
			_spawn_timer = 1.15 if alive_count < 3 else 1.9

	# A wave is cleared when every spawned unit is dead and none are left to
	# spawn. Checking both conditions is what stops an early wave-complete.
	if remaining_in_wave <= 0 and director.alive_count() == 0:
		if wave >= WAVES:
			_finish(true)
			return
		_begin_intermission()


func _begin_intermission() -> void:
	_in_intermission = true
	_intermission = INTERMISSION
	EventBus.toast.emit("第 %d 波已清除 · 补给中" % wave)
	director.full_resupply()
	AudioDirector.play("victory", -12.0)


func _build_wave() -> void:
	wave += 1
	remaining_in_wave = WAVE_COUNTS[mini(wave - 1, WAVE_COUNTS.size() - 1)]
	_in_intermission = false
	EventBus.wave_changed.emit(wave, WAVES)
	EventBus.objective_changed.emit("第 %d / %d 波 · 消灭 %d 台机甲" % [wave, WAVES, remaining_in_wave], 0.0)
	AudioDirector.play("match_start", -6.0)
	_explode_spawns("")


func _total_goal() -> int:
	var total := 0
	for i in mini(wave, WAVE_COUNTS.size()):
		total += WAVE_COUNTS[i]
	return total


func on_enemy_killed(unit: Node, position: Vector3, critical: bool) -> void:
	record_kill(unit, critical)
	director.add_streak()


func build_stats() -> Dictionary:
	var s := super.build_stats()
	s["wave"] = wave
	return s
