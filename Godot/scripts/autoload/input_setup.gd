extends Node
## Builds the whole InputMap at runtime instead of hand-authoring the verbose
## InputEvent object syntax in project.godot. Physical keycodes are used so the
## layout matches the key legend on the physical keyboard (W stays W on AZERTY).
##
## Keep this in sync with README.md / AGENTS.md key tables.

const ACTIONS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"jump": [KEY_SPACE],
	"sprint": [KEY_SHIFT],
	"crouch": [KEY_CTRL, KEY_C],
	"slide": [KEY_C],
	"fire": [],          # mouse primary — bound below
	"aim": [],           # mouse secondary
	"reload": [KEY_R],
	"melee": [KEY_F],
	"weapon_1": [KEY_1, KEY_KP_1],
	"weapon_2": [KEY_2, KEY_KP_2],
	"weapon_3": [KEY_3, KEY_KP_3],
	"weapon_next": [],   # wheel down
	"weapon_prev": [],   # wheel up
	"ability": [KEY_Q],
	"recenter": [KEY_V],
	"sens_down": [KEY_MINUS, KEY_KP_SUBTRACT],
	"sens_up": [KEY_EQUAL, KEY_KP_ADD],
	"pause": [KEY_ESCAPE, KEY_P],
	"scoreboard": [KEY_TAB],
}

func _ready() -> void:
	_build()
	# Per-event mouse motion: no accumulation, lowest possible input latency.
	Input.use_accumulated_input = false
	Engine.max_fps = 0

func _build() -> void:
	for action_name: String in ACTIONS:
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name, 0.25)
		for key: int in ACTIONS[action_name]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			if not InputMap.action_has_event(action_name, ev):
				InputMap.action_add_event(action_name, ev)
	_bind_mouse("fire", MOUSE_BUTTON_LEFT)
	_bind_mouse("aim", MOUSE_BUTTON_RIGHT)
	_bind_mouse("weapon_next", MOUSE_BUTTON_WHEEL_DOWN)
	_bind_mouse("weapon_prev", MOUSE_BUTTON_WHEEL_UP)
	_bind_mouse("melee", MOUSE_BUTTON_MIDDLE)

func _bind_mouse(action_name: String, button: MouseButton) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	if not InputMap.action_has_event(action_name, ev):
		InputMap.action_add_event(action_name, ev)
