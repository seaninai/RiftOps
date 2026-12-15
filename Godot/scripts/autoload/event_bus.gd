extends Node
## Decoupling hub. Gameplay emits, presentation listens. No module reaches into
## another module's node tree for state.

signal player_damaged(amount: float, from_position: Vector3, lethal: bool)
signal player_healed(amount: float)
signal player_health_changed(current: float, maximum: float)
signal player_died

signal enemy_damaged(enemy: Node, amount: float, hit_position: Vector3, critical: bool)
signal enemy_killed(enemy: Node, position: Vector3, critical: bool, weapon_id: int)

signal weapon_fired(weapon_id: int, muzzle: Vector3, shots: int)
signal weapon_hit_confirmed(kind: int)      # 0 body, 1 critical, 2 kill
signal weapon_switched(weapon_id: int, display_name: String)
signal ammo_changed(mag: int, reserve: int, capacity: int)
signal reload_started(duration: float)
signal reload_finished
signal weapon_equipped_empty
signal recoil_applied(kick: float)

signal objective_changed(text: String, progress: float)
signal mode_progress(value: float, goal: float)
signal wave_changed(wave: int, total_waves: int)
signal kill_streak(streak: int)
signal ability_state(ready: bool, ratio: float)
signal match_started(mode_id: int)
signal match_ended(victory: bool, stats: Dictionary)
signal toast(text: String)

signal damage_number(position: Vector3, amount: float, critical: bool)
signal impact_effect(position: Vector3, normal: Vector3, kind: int)
signal screen_shake(strength: float)

signal mouse_look_started
signal mouse_look_stopped
signal settings_dirty
