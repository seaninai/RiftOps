extends Node
## Procedural audio. The project ships no licensed audio files, so every sound
## is synthesised at start-up into an AudioStreamWAV and cached. Each voice gets
## its own player so layered sounds (shot + tail + shell) never cut each other.
##
## Layers per weapon: body (transient), tail (decaying noise), and a positional
## 3D voice for enemies. Sounds are pre-rendered, never mixed per frame.

const MIX_RATE := 44100
const VOICES := 24

var _cache: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _next := 0
var _next_3d := 0
var _sfx_bus := 0
var _ready_yet := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_init_buses()
	_generate_all()
	_spawn_pool()
	_ready_yet = true


func _init_buses() -> void:
	_sfx_bus = AudioServer.bus_count
	AudioServer.add_bus(_sfx_bus)
	AudioServer.set_bus_name(_sfx_bus, "SFX")
	AudioServer.set_bus_send(_sfx_bus, "Master")
	AudioServer.set_bus_volume_db(_sfx_bus, linear_to_db(0.95))
	apply_volumes()


func apply_volumes() -> void:
	if AudioServer.bus_count == 0:
		return
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Master"), linear_to_db(maxf(GameConfig.master_volume, 0.0001)))
	if _sfx_bus < AudioServer.bus_count:
		AudioServer.set_bus_volume_db(_sfx_bus, linear_to_db(maxf(GameConfig.sfx_volume, 0.0001)))


func _spawn_pool() -> void:
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX" if _sfx_bus < AudioServer.bus_count else "Master"
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_pool.append(p)
		var q := AudioStreamPlayer3D.new()
		q.bus = p.bus
		q.unit_size = 12.0
		q.max_distance = 70.0
		q.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		q.panning_strength = 1.0
		add_child(q)
		_pool_3d.append(q)


## True when a named sound exists in the cache. Used by tests to prove a sound
## the gameplay references was actually generated, rather than silently missing.
func has_sound(sound: String) -> bool:
	return _cache.has(sound) and _cache[sound] != null


func play(sound: String, volume_db: float = 0.0, pitch_shift: float = 0.0) -> void:
	if not _ready_yet:
		return
	var stream: AudioStream = _cache.get(sound)
	if stream == null:
		return
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + pitch_shift
	p.play()


func play_at(sound: String, position: Vector3, volume_db: float = 0.0, pitch_shift: float = 0.0) -> void:
	if not _ready_yet:
		return
	var stream: AudioStream = _cache.get(sound)
	if stream == null:
		return
	var p := _pool_3d[_next_3d]
	_next_3d = (_next_3d + 1) % _pool_3d.size()
	p.stream = stream
	p.global_position = position
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + pitch_shift
	p.play()


func _generate_all() -> void:
	# --- Weapons -----------------------------------------------------------
	_cache["shot_rifle"] = _gunshot(0.13, 210.0, 0.55, 0.9, 3200.0)
	_cache["shot_smg"] = _gunshot(0.09, 340.0, 0.42, 0.75, 4200.0)
	_cache["shot_shotgun"] = _gunshot(0.26, 120.0, 0.85, 1.0, 2400.0)
	_cache["shot_sniper"] = _gunshot(0.42, 85.0, 0.9, 0.68, 2800.0)
	_cache["shot_pistol"] = _gunshot(0.10, 280.0, 0.4, 0.7, 3600.0)
	_cache["dry_fire"] = _click(0.05, 0.35)
	_cache["reload_out"] = _mech(0.20, 0.50, 0.65)
	_cache["reload_in"] = _mech(0.24, 0.62, 0.9)
	_cache["weapon_swap"] = _mech(0.16, 0.38, 1.1)

	# --- Feedback ----------------------------------------------------------
	_cache["hit_body"] = _blip(0.055, 1180.0, 0.22)
	_cache["hit_crit"] = _blip(0.085, 1750.0, 0.34)
	_cache["kill"] = _chord(0.22, [830.0, 1240.0], 0.36)
	_cache["headshot_kill"] = _chord(0.30, [1400.0, 2100.0, 940.0], 0.42)
	_cache["enemy_die"] = _explosion(0.55, 0.55, 0.5, 1200.0)
	_cache["enemy_fire"] = _laser(0.22, 0.3)
	_cache["enemy_charge"] = _rising(0.62, 320.0, 1450.0, 0.2)
	_cache["player_hurt"] = _thud(0.22, 0.45)
	_cache["player_die"] = _thud(0.85, 0.7)
	_cache["heal"] = _sweep(0.30, 620.0, 1180.0, 0.18)
	_cache["ability"] = _boom(0.55, 0.60, 0.55)
	_cache["pickup"] = _blip(0.10, 1520.0, 0.28)

	# --- Footsteps ---------------------------------------------------------
	_cache["step_a"] = _step(0.09, 1)
	_cache["step_b"] = _step(0.09, 2)
	_cache["step_c"] = _step(0.09, 3)
	_cache["land"] = _step(0.16, 4, true)
	_cache["slide"] = _slide(0.45)
	# Jump: a short upward pitch sweep. Distinct from the footstep set so the
	# player can tell jumping apart from running without looking.
	_cache["jump"] = _sweep(0.16, 380.0, 720.0, 0.20)

	# --- Interface ---------------------------------------------------------
	_cache["ui_hover"] = _blip(0.035, 720.0, 0.10)
	_cache["ui_click"] = _blip(0.06, 1020.0, 0.16)
	_cache["ui_deny"] = _blip(0.10, 320.0, 0.20)
	_cache["countdown"] = _blip(0.14, 560.0, 0.22)
	_cache["match_start"] = _chord(0.55, [440.0, 660.0], 0.30)
	_cache["victory"] = _chord(0.85, [523.0, 659.0, 784.0], 0.34)
	_cache["defeat"] = _sweep(0.75, 400.0, 180.0, 0.26)


# ----------------------------------------------------------------------------
# Synthesis primitives
# ----------------------------------------------------------------------------
static func _is_finite(v: float) -> bool:
	return is_finite(v)


func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var v := clampf(samples[i], -1.0, 1.0)
		bytes.encode_s16(i * 2, int(v * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX_RATE
	w.stereo = false
	w.data = bytes
	return w


## Rocket-like gunshot: fast pitch-dropping body, hyped crack transient and a
## noise tail that decays at a different rate so the shot reads as layered.
func _gunshot(duration: float, body_hz: float, body_amp: float, crack: float, lowpass_hz: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	# One-pole low pass state, asymmetric so the tail stays bright.
	var lp := 0.0
	var lp_coeff := exp(-TAU * lowpass_hz / MIX_RATE)
	for i in n:
		var t := float(i) / MIX_RATE
		var env := exp(-t * 24.0)
		# Body: descending sine, the "boom" of the shot.
		var f := body_hz * (1.0 + 2.4 * exp(-t * 55.0))
		var body := sin(TAU * f * t) * env * body_amp
		# Crack: very short bright transient that carries the punch.
		var crack_env := exp(-t * 260.0)
		var noise := randf() * 2.0 - 1.0
		lp = noise + (lp - noise) * lp_coeff
		var bright := (noise - lp * 0.55) * crack_env * crack
		# Tail: length-appropriate room rumble.
		var tail := lp * exp(-t * 7.5) * 0.42
		out[i] = _soft_clip((body + bright + tail) * 0.95)
	return _wav(out)


func _click(duration: float, amp: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / MIX_RATE
		var env := exp(-t * 140.0)
		out[i] = _soft_clip(((randf() * 2.0 - 1.0) * 0.6 + sin(TAU * 2400.0 * t) * 0.4) * env * amp)
	return _wav(out)


## Mechanical two-stage click used for reload/swap. Two transients 60% apart.
func _mech(duration: float, pitch_scale: float, amp: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var split := 0.55
	for i in n:
		var t := float(i) / MIX_RATE
		var frac := t / duration
		var env1 := exp(-t * 90.0)
		var env2 := exp(-maxf(0.0, frac - split) * duration * 90.0) if frac >= split else 0.0
		var v := sin(TAU * 1500.0 * pitch_scale * t) * env1
		v += sin(TAU * 900.0 * pitch_scale * t) * env2 * 0.8
		v += (randf() * 2.0 - 1.0) * 0.25 * (env1 + env2)
		out[i] = _soft_clip(v * amp)
	return _wav(out)


## Bright confirmation blip. Reads as "your hit registered" without masking the
## gunshot, which is why it is short and high.
func _blip(duration: float, hz: float, amp: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / MIX_RATE
		var env := exp(-t * 55.0) * (1.0 - exp(-t * 900.0))
		out[i] = _soft_clip(sin(TAU * hz * t) * env * amp)
	return _wav(out)


func _chord(duration: float, freqs: Array[float], amp: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / MIX_RATE
		var env := exp(-t * 5.5) * (1.0 - exp(-t * 260.0))
		var v := 0.0
		for f in freqs.size():
			v += sin(TAU * freqs[f] * t * (1.0 + 0.006 * sin(t * 30.0))) / float(freqs.size())
		out[i] = _soft_clip(v * env * amp)
	return _wav(out)


func _explosion(duration: float, amp: float, noise_amp: float, lp_hz: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var coeff := exp(-TAU * lp_hz / MIX_RATE)
	for i in n:
		var t := float(i) / MIX_RATE
		var env := exp(-t * 9.0)
		var boom := sin(TAU * 70.0 * t * exp(-t * 6.0)) * env * amp
		lp = (randf() * 2.0 - 1.0) * noise_amp + lp * coeff
		out[i] = _soft_clip(boom * 0.7 + lp * env * 1.4)
	return _wav(out)


func _boom(duration: float, amp: float, sweep: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / MIX_RATE
		var env := exp(-t * 6.5)
		var f := 180.0 * (1.0 + 3.0 * exp(-t * 30.0))
		var v := sin(TAU * f * t) * sweep
		lp = (randf() * 2.0 - 1.0) + lp * 0.92
		out[i] = _soft_clip((v + lp * 0.55) * env * amp)
	return _wav(out)


func _laser(duration: float, amp: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / MIX_RATE
		var env := exp(-t * 30.0)
		var f := 900.0 - 520.0 * (t / duration)
		out[i] = _soft_clip((sin(TAU * f * t) + sin(TAU * f * 2.0 * t) * 0.35) * env * amp)
	return _wav(out)


func _rising(duration: float, lo: float, hi: float, amp: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / MIX_RATE
		var k := t / duration
		var f := lerpf(lo, hi, k * k)
		phase += TAU * f / MIX_RATE
		var env := sin(PI * k) * amp
		out[i] = _soft_clip(sin(phase) * env)
	return _wav(out)


func _sweep(duration: float, lo: float, hi: float, amp: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / MIX_RATE
		var k := clampf(t / duration, 0.0, 1.0)
		var f := lerpf(lo, hi, k)
		phase += TAU * f / MIX_RATE
		var env := exp(-k * 3.0) * (1.0 - exp(-t * 60.0)) * amp
		out[i] = _soft_clip(sin(phase) * env)
	return _wav(out)


func _thud(duration: float, amp: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / MIX_RATE
		var env := exp(-t * 16.0)
		var f := 130.0 * (1.0 + exp(-t * 40.0))
		lp = (randf() * 2.0 - 1.0) * 0.5 + lp * 0.8
		out[i] = _soft_clip((sin(TAU * f * t) * 0.75 + lp) * env * amp)
	return _wav(out)


func _step(duration: float, variant: int, heavy: bool = false) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var seed_val := float(variant) * 0.37
	for i in n:
		var t := float(i) / MIX_RATE
		var env := exp(-t * (45.0 if heavy else 95.0))
		var f := (78.0 if heavy else 150.0) + seed_val * 22.0
		var grain := sin(TAU * f * t + seed_val * TAU)
		var noise := randf() * 2.0 - 1.0
		lp = noise * 0.6 + lp * 0.7
		out[i] = _soft_clip((grain * 0.55 + lp * 0.7) * env * (0.55 if heavy else 0.30))
	return _wav(out)


func _slide(duration: float) -> AudioStreamWAV:
	var n := int(duration * MIX_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / MIX_RATE
		var k := t / duration
		var env := sin(PI * k) * 0.30
		lp = (randf() * 2.0 - 1.0) * 0.5 + lp * 0.93
		out[i] = _soft_clip(lp * env)
	return _wav(out)


## Tanh-style soft clip. Keeps loud layers from hard-clipping into a buzz while
## preserving the transient peak that sells a gunshot.
static func _soft_clip(v: float) -> float:
	return v - (v * v * v) / 3.0 if absf(v) < 1.0 else signf(v) * 0.6667
