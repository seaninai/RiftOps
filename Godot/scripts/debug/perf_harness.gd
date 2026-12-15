extends Node
## Real performance measurement. Runs an actual firefight for a fixed duration
## and records frame times, not theoretical numbers.
##
## Activation: `godot --path . -- --perf [--perf-seconds N]`
##
## Method: spawn the elimination mode, keep it stocked with enemies, force the
## player to fire on cooldown, and sample every frame's delta. Frame times are
## collected into a ring buffer and reduced at the end to mean / 1% low / P95.
## Nothing about this is simulated — the renderer draws every frame.

const OUT_JSON := "res://evidence/performance.json"
const OUT_MD := "res://evidence/performance.md"

var _active := false
var _seconds := 60.0
var _ticks: Array[float] = []
var _start_us := 0
var _shooting := true
var _peak_draw_calls := 0
var _peak_objects := 0
var _peak_vram_mb := 0.0
var _fps_samples: Array[float] = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--perf":
			_active = true
		if a.begins_with("--perf-seconds="):
			_seconds = maxf(10.0, a.get_slice("=", 1).to_float())
	if not _active:
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")


func _process(_delta: float) -> void:
	if not _active or _start_us == 0:
		return
	var objects := Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	var draw_calls := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	_peak_objects = maxi(_peak_objects, int(objects))
	_peak_draw_calls = maxi(_peak_draw_calls, int(draw_calls))
	var vram := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0)
	_peak_vram_mb = maxf(_peak_vram_mb, vram)


func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var root_scene := get_tree().current_scene
	var d: GameDirector = root_scene.get_node_or_null("Director")
	if d == null:
		print("[perf] no director")
		get_tree().quit(1)
		return

	print("[perf] GPU: ", RenderingServer.get_video_adapter_name())
	print("[perf] driver: ", RenderingServer.get_video_adapter_api_version())
	print("[perf] renderer: ", ProjectSettings.get_setting("rendering/renderer/rendering_method"))
	print("[perf] resolution: ", get_viewport().get_visible_rect().size)
	print("[perf] quality: ", GameConfig.quality_label())
	print("[perf] vsync: ", GameConfig.vsync, "  fps_cap: ", GameConfig.fps_cap)
	print("[perf] duration: %.1f s" % _seconds)

	d.start_match(0, WeaponData.VX)   # elimination keeps the arena stocked
	await get_tree().process_frame

	# Warm up for one second so shader compilation and mesh uploads do not
	# pollute the measurement.
	await get_tree().create_timer(1.0).timeout
	_ticks.clear()
	_fps_samples.clear()
	_start_us = Time.get_ticks_usec()
	var last := Time.get_ticks_usec()

	# Drive the firefight: keep firing and keep the arena replenished.
	var deadline := Time.get_ticks_usec() + int(_seconds * 1_000_000.0)
	var spawn_accum := 0.0
	while Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var dt_ms := float(now - last) / 1000.0
		last = now
		_ticks.append(dt_ms)

		# Sustained fire through the real weapon path.
		if _shooting and d.weapon:
			d.weapon.tick_trigger(0.016)
		# Keep ~6 enemies alive so the combat load stays constant.
		spawn_accum += dt_ms / 1000.0
		if spawn_accum >= 0.9 and d.alive_count() < 6:
			spawn_accum = 0.0
			var p := d.player.global_position
			var forward := Vector3(-d.player.global_basis.z.x, 0.0, -d.player.global_basis.z.z).normalized()
			var pos: Vector3 = p + forward * 14.0
			d.spawn_enemy("skirmisher" if randf() < 0.6 else "bruiser", pos)

	var elapsed_s := float(Time.get_ticks_usec() - _start_us) / 1_000_000.0
	_report(elapsed_s, d)
	await _write_files(elapsed_s)
	get_tree().quit(0)


func _report(elapsed_s: float, d: GameDirector) -> void:
	var n := _ticks.size()
	if n < 10:
		print("[perf] too few frames sampled: ", n)
		return
	var sorted := _ticks.duplicate()
	sorted.sort()
	var total := 0.0
	for t in _ticks:
		total += t
	var mean := total / float(n)
	var fps := 1000.0 / mean
	# 1% low = the mean FPS of the slowest 1% of frames. This is the number
	# that correlates with perceived stutter, not the absolute worst frame.
	var one_pct_n := maxi(1, int(round(n * 0.01)))
	var low_sum := 0.0
	for i in one_pct_n:
		low_sum += sorted[n - 1 - i]
	var one_pct_low_fps := 1000.0 / (low_sum / float(one_pct_n))
	var p95: float = sorted[maxi(0, int(round(n * 0.95)) - 1)]
	var p99: float = sorted[maxi(0, n - 1 - one_pct_n)]
	var min_fps: float = 1000.0 / sorted[n - 1]
	var max_fps: float = 1000.0 / sorted[0]

	print("\n[perf] ============ MEASURED RESULT ============")
	print("[perf] frames            %d over %.2f s" % [n, elapsed_s])
	print("[perf] average FPS       %.1f" % fps)
	print("[perf] 1%% low FPS        %.1f" % one_pct_low_fps)
	print("[perf] average frame     %.2f ms" % mean)
	print("[perf] P95 frame         %.2f ms" % p95)
	print("[perf] P99 frame         %.2f ms" % p99)
	print("[perf] worst frame       %.2f ms (%.0f fps)" % [sorted[n - 1], min_fps])
	print("[perf] best frame        %.2f ms (%.0f fps)" % [sorted[0], max_fps])
	print("[perf] draw calls (peak) %d" % _peak_draw_calls)
	print("[perf] objects (peak)    %d" % _peak_objects)
	print("[perf] VRAM (peak)       %.0f MB" % _peak_vram_mb)
	print("[perf] enemies alive at end: %d" % d.alive_count())
	print("[perf] =========================================")

	_perf = {
		"gpu": RenderingServer.get_video_adapter_name(),
		"driver": RenderingServer.get_video_adapter_api_version(),
		"renderer": String(ProjectSettings.get_setting("rendering/renderer/rendering_method")),
		"resolution": str(get_viewport().get_visible_rect().size),
		"quality": GameConfig.quality_label(),
		"vsync": GameConfig.vsync,
		"fps_cap": GameConfig.fps_cap,
		"duration_s": elapsed_s,
		"frames": n,
		"avg_fps": fps,
		"one_percent_low_fps": one_pct_low_fps,
		"avg_frame_ms": mean,
		"p95_frame_ms": p95,
		"p99_frame_ms": p99,
		"worst_frame_ms": sorted[n - 1],
		"draw_calls_peak": _peak_draw_calls,
		"objects_peak": _peak_objects,
		"vram_peak_mb": _peak_vram_mb,
		"scene": "Kestrel-9 · 限时歼灭 · 持续交火",
	}


var _perf: Dictionary = {}


func _write_files(elapsed_s: float) -> void:
	if _perf.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://evidence"))
	var f := FileAccess.open(OUT_JSON, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_perf, "  "))
		f.close()

	var md := "\n".join([
		"# 实测性能数据",
		"",
		"所有数字来自 `--perf` 在真实交火场景中的逐帧采样，不是理论估算。",
		"",
		"| 指标 | 实测值 |",
		"| --- | --- |",
		"| GPU | %s |" % _perf["gpu"],
		"| 驱动 / API | %s |" % _perf["driver"],
		"| 渲染器 | %s |" % _perf["renderer"],
		"| 分辨率 | %s |" % _perf["resolution"],
		"| 画质档 | %s |" % _perf["quality"],
		"| 垂直同步 | %s |" % _perf["vsync"],
		"| 帧率上限 | %s |" % _perf["fps_cap"],
		"| 采样时长 | %.2f s |" % _perf["duration_s"],
		"| 采样帧数 | %d |" % _perf["frames"],
		"| 平均帧率 | **%.1f FPS** |" % _perf["avg_fps"],
		"| 1%% Low | **%.1f FPS** |" % _perf["one_percent_low_fps"],
		"| 平均帧耗时 | %.2f ms |" % _perf["avg_frame_ms"],
		"| P95 帧耗时 | %.2f ms |" % _perf["p95_frame_ms"],
		"| P99 帧耗时 | %.2f ms |" % _perf["p99_frame_ms"],
		"| 最差单帧 | %.2f ms |" % _perf["worst_frame_ms"],
		"| 绘制调用峰值 | %d |" % _perf["draw_calls_peak"],
		"| 场景对象峰值 | %d |" % _perf["objects_peak"],
		"| 显存峰值 | %.0f MB |" % _perf["vram_peak_mb"],
		"",
		"场景：%s" % _perf["scene"],
		"",
		"采样方法：与真实游玩相同的渲染路径，持续开火并维持约 6 台敌人。前 1 秒预热不计入统计。",
		"1% Low 定义为最慢 1% 帧的平均帧率。",
		"",
	])
	var m := FileAccess.open(OUT_MD, FileAccess.WRITE)
	if m:
		m.store_string(md)
		m.close()
	print("[perf] wrote ", OUT_JSON, " and ", OUT_MD)
