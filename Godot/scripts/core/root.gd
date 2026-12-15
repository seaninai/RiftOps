class_name Root
extends Node
## Top-level scene script. Owns the state machine that connects menu → match →
## pause → results, and nothing else. All gameplay lives in GameDirector.

enum Screen { MENU, PLAYING, PAUSED, RESULTS }

var director: GameDirector
var hud: GameHUD
var menu: MainMenu
var pause_menu: PauseMenu
var results: ResultsScreen
var _screen: Screen = Screen.MENU
var _pending_mode := 0
var _pending_weapon := 0
var _debug := false


func _ready() -> void:
	director = GameDirector.new()
	director.name = "Director"
	add_child(director)
	director.match_state_changed.connect(_on_match_state)

	_build_ui()
	_show(Screen.MENU)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Engine.max_fps = GameConfig.fps_cap


func _build_ui() -> void:
	hud = GameHUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.project_references(_build_ui_refs())

	menu = MainMenu.new()
	menu.name = "MainMenu"
	add_child(menu)
	menu.start_match.connect(_on_start_match)
	menu.quit_requested.connect(_on_quit)

	pause_menu = PauseMenu.new()
	pause_menu.name = "PauseMenu"
	add_child(pause_menu)
	pause_menu.resume_requested.connect(_on_resume)
	pause_menu.restart_requested.connect(_on_restart)
	pause_menu.main_menu_requested.connect(_on_to_menu)

	results = ResultsScreen.new()
	results.name = "Results"
	add_child(results)
	results.replay_requested.connect(_on_restart)
	results.main_menu_requested.connect(_on_to_menu)

	# The director emits the final stats; the results screen renders them. This
	# is the only wiring between the two, so a game mode never has to know that
	# a UI exists at all.
	EventBus.match_ended.connect(_on_match_ended)


func _build_ui_refs() -> Dictionary:
	return {"director": director, "weapon": director.weapon, "player": director.player, "camera": director.camera}


func _show(s: Screen) -> void:
	_screen = s
	menu.visible = s == Screen.MENU
	pause_menu.visible = s == Screen.PAUSED
	results.visible = s == Screen.RESULTS
	hud.visible = s == Screen.PLAYING or s == Screen.PAUSED
	if s == Screen.MENU:
		menu.open()
	elif s == Screen.RESULTS:
		results.open()
	if s == Screen.PLAYING:
		hud.on_match_start()


func _on_start_match(mode_id: int, weapon_id: int) -> void:
	_pending_mode = mode_id
	_pending_weapon = weapon_id
	director.start_match(mode_id, weapon_id)
	_show(Screen.PLAYING)


func _on_match_state(s: int) -> void:
	match s:
		GameDirector.State.PLAYING:
			if _screen != Screen.PLAYING:
				_show(Screen.PLAYING)
		GameDirector.State.PAUSED:
			_show(Screen.PAUSED)
			pause_menu.set_status(_status_text())
		GameDirector.State.RESULTS:
			_show(Screen.RESULTS)
		GameDirector.State.MENU:
			_show(Screen.MENU)


func _status_text() -> String:
	var m := director.mode
	if m == null:
		return ""
	var kills := m.kills
	var name := m.mode_name()
	if m.time_limit > 0.0:
		return "%s · 击毁 %d · 剩余 %d 秒" % [name, kills, int(m.time_left())]
	return "%s · 击毁 %d" % [name, kills]


func _on_resume() -> void:
	director.resume_match()
	_show(Screen.PLAYING)


func _on_restart() -> void:
	get_tree().paused = false
	director.start_match(_pending_mode, _pending_weapon)
	_show(Screen.PLAYING)


func _on_to_menu() -> void:
	get_tree().paused = false
	director.return_to_menu()
	_show(Screen.MENU)


func _on_quit() -> void:
	get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if _screen == Screen.PLAYING:
			director.pause_match()
			get_viewport().set_input_as_handled()
		elif _screen == Screen.PAUSED:
			_on_resume()
			get_viewport().set_input_as_handled()
		elif _screen == Screen.RESULTS:
			_on_to_menu()
			get_viewport().set_input_as_handled()
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_F3:
			_debug = not _debug
			hud.set_debug(_debug)
			get_viewport().set_input_as_handled()
		elif (event as InputEventKey).physical_keycode == KEY_F11:
			var win := get_window()
			win.mode = Window.MODE_WINDOWED if win.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
			get_viewport().set_input_as_handled()


func _on_match_ended(victory: bool, stats: Dictionary) -> void:
	if results:
		results.show_results(victory, stats)


func _process(_delta: float) -> void:
	# Auto-pause when the window loses focus during play. Everything stops, so a
	# player who alt-tabs cannot take damage while away from the keyboard.
	if _screen == Screen.PLAYING and DisplayServer.window_get_mode() != Window.MODE_MINIMIZED:
		if not get_window().has_focus():
			director.pause_match()
	_tick_crosshair()


## Feeds the HUD the live weapon cone so the reticle matches where bullets go.
## Without this the crosshair would be decorative, which is exactly the kind of
## dishonest feedback that makes a shooter feel wrong.
func _tick_crosshair() -> void:
	if _screen != Screen.PLAYING:
		return
	if hud == null or director == null or director.weapon == null:
		return
	var d := WeaponData.get_def(director.weapon.current_id)
	hud.set_crosshair_spread(director.weapon.current_spread(d))
