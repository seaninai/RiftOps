class_name PlayerLook
extends Node
## Native FPS mouse look. Owns both the capture state and the yaw/pitch pair.
##
## Why this file is careful
## -----------------------
## The WebGL build's failure mode was a camera that snapped to the sky or the
## floor after a small vertical motion. The root causes were (a) reading deltas
## that had already been scaled by the caller, (b) accumulating a "budget" that
## discounted legitimate input, and (c) not discarding the OS cursor-recenter
## spike that arrives right after pointer lock.
##
## Rules enforced here:
##   * `screen_relative` only. `relative` is multiplied by the viewport stretch
##     transform, so it changes sensitivity with render scale. Never use it.
##   * Deltas are applied once, in degrees, and never multiplied by delta time.
##     Mouse motion is already a displacement.
##   * Per-axis spike rejection instead of range clamping. A real 180 flick
##     passes through; a 30000-count recenter jump does not. We reject only the
##     offending axis so the other axis survives.
##   * A settle window after every capture/release/camera cut drops the burst of
##     spurious events the OS emits while it warps the cursor.
##   * Pitch is clamped to just under +-90 deg, and only pitch is clamped.

signal view_changed(yaw: float, pitch: float)

## Degrees of rotation per raw mouse count at sensitivity 1.0.
## 0.022 deg/count -> ~360 deg over 45 cm at 800 DPI, a common competitive default.
const DEG_PER_COUNT := 0.022
const PITCH_LIMIT := deg_to_rad(89.0)

## Reject an axis if a single event is larger than this many counts. 240 Hz mice
## at 6400 DPI plus a 8 kHz poll rate can legitimately produce 400-count events
## during a flick, so the ceiling is set well above real motion.
const SPIKE_COUNTS := 2600.0
## Events with a smaller magnitude than this are OS-level jitter, not aiming.
const JITTER_FLOOR := 0.0

## How long after (re)capture we ignore huge deltas, in milliseconds.
const SETTLE_MS := 120.0

var yaw := 0.0
var pitch := 0.0
var ads := false

var _captured := false
var _settle_until := 0
var _paused := false
## Diagnostics consumed by tests and the F3 overlay. Counts rejected events so a
## regression that re-introduces snapping is visible instead of silent.
var rejected_events := 0
var applied_events := 0
var last_raw := Vector2.ZERO
var last_applied := Vector2.ZERO


func _ready() -> void:
	set_process_unhandled_input(true)
	# Godot must not resample the mouse. Accumulation batches motion into the
	# next frame, which is exactly the input latency we are trying to avoid.
	Input.use_accumulated_input = false


func is_captured() -> bool:
	return _captured


func request_capture() -> bool:
	if _paused:
		return false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		# Some window managers refuse capture while the window is not focused.
		return false
	_captured = true
	_begin_settle()
	EventBus.mouse_look_started.emit()
	return true


func release_capture() -> void:
	if _captured:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_captured = false
		EventBus.mouse_look_stopped.emit()


## Called when the game leaves the PLAYING state. Releases the cursor so the
## player can reach the pause menu without the OS eating click events.
func set_paused(value: bool) -> void:
	_paused = value
	if value:
		release_capture()
	else:
		request_capture()


func _begin_settle() -> void:
	_settle_until = Time.get_ticks_msec() + int(SETTLE_MS)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT:
			# Focus loss must never leave the game capturing a cursor it cannot
			# read, and must never keep turning the camera.
			if _captured:
				_captured = false
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				EventBus.mouse_look_stopped.emit()
		NOTIFICATION_WM_WINDOW_FOCUS_IN, NOTIFICATION_APPLICATION_FOCUS_IN:
			# Re-entry is handled by GameRoot re-issuing request_capture() only
			# after the pause menu closes. Starting a settle window here stops the
		# first event after refocus from jerking the view.
			_begin_settle()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _captured and not _paused:
		var motion := event as InputEventMouseMotion
		# screen_relative is measured in OS cursor counts. relative is scaled by
		# the viewport stretch mode, so it silently changes sensitivity when the
		# player changes render scale. Always prefer screen_relative.
		var delta: Vector2 = motion.screen_relative if _has_screen_relative(motion) else motion.relative
		apply_look_delta(delta)
		get_viewport().set_input_as_handled()


static func _has_screen_relative(motion: InputEventMouseMotion) -> bool:
	# Godot 4.2+ exposes screen_relative. Fall back gracefully if a plugin or an
	# older build ever hands us a motion event without it populated.
	var p := motion.screen_relative
	return p != Vector2.ZERO or motion.relative == Vector2.ZERO


## Applies one mouse motion sample. Split out from _unhandled_input so the
## headless input tests can drive it directly.
func apply_look_delta(raw: Vector2) -> void:
	last_raw = raw
	applied_events += 1

	if not _is_finite(raw):
		rejected_events += 1
		return

	var dx := raw.x
	var dy := raw.y
	var settling := Time.get_ticks_msec() < _settle_until

	# --- Per-axis spike rejection -------------------------------------------
	# During the settle window we are defensive: the OS has just warped the
	# cursor and Godot may report the warp as a delta. Outside it we still guard
	# against absurd single events but let genuine flicks through.
	var ceiling := SPIKE_COUNTS * (0.12 if settling else 1.0)
	var rejected_axis := false
	if absf(dx) > ceiling:
		dx = 0.0
		rejected_axis = true
	if absf(dy) > ceiling:
		dy = 0.0
		rejected_axis = true
	if rejected_axis:
		rejected_events += 1

	# --- Jitter floor -------------------------------------------------------
	# Sub-count noise from a wireless sensor at low poll rates. Dropping it costs
	# nothing visually and stops the "drift" that makes a still camera creep.
	if JITTER_FLOOR > 0.0:
		if absf(dx) < JITTER_FLOOR: dx = 0.0
		if absf(dy) < JITTER_FLOOR: dy = 0.0

	var scale := DEG_PER_COUNT * GameConfig.sensitivity
	if ads:
		scale *= GameConfig.ads_sensitivity
	if GameConfig.invert_y:
		dy = -dy

	last_applied = Vector2(dx, dy)

	# --- Apply -------------------------------------------------------------
	# Deliberately NOT multiplied by delta time: relative motion is already a
	# per-event displacement. Multiplying by dt is what made the Web build's
	# camera speed depend on frame rate.
	yaw = wrapf(yaw - deg_to_rad(dx * scale), -PI, PI)
	pitch = clampf(pitch - deg_to_rad(dy * scale), -PITCH_LIMIT, PITCH_LIMIT)
	view_changed.emit(yaw, pitch)


static func _is_finite(v: Vector2) -> bool:
	return is_finite(v.x) and is_finite(v.y)


## V key: restore a level horizon without touching yaw. Also clears the settle
## window so the recenter itself cannot be interpreted as a large delta.
func recenter_pitch() -> void:
	pitch = 0.0
	_begin_settle()
	view_changed.emit(yaw, pitch)


## Camera-cut helper (spawn, teleport, respawn).
func set_view(new_yaw: float, new_pitch: float) -> void:
	yaw = wrapf(new_yaw, -PI, PI)
	pitch = clampf(new_pitch, -PITCH_LIMIT, PITCH_LIMIT)
	_begin_settle()
	view_changed.emit(yaw, pitch)


## Absolute equivalent of apply_look_delta, used by viewmodel sway so it can
## read the raw input without stealing the event.
func sensitivity_now() -> float:
	var s := DEG_PER_COUNT * GameConfig.sensitivity
	if ads:
		s *= GameConfig.ads_sensitivity
	return s
