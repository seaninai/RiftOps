class_name WeaponData
extends RefCounted
## Static weapon definitions. Three archetypes with deliberately different
## handling so switching guns changes how the game feels, not just the number.
##
## `id` is the index used everywhere (EventBus, HUD, save file). Appending a new
## weapon is safe; reordering is not.

const VX := 0     # VX-9 脉冲  — controllable full-auto rifle
const KR := 1     # KR-7 破片  — wide shotgun, brutal in a corridor
const SR := 2     # SR-4 穿刺  — scoped railgun, one-shot precision

const COUNT := 3

const DEFS := [
	{
		"id": VX,
		"name": "VX-9 脉冲",
		"short": "VX-9",
		"role": "自动步枪",
		"desc": "稳定的全自动步枪。后坐力可压，中距离最可靠。",
		"sound": "shot_rifle",
		"damage": 27.0,
		"crit_mult": 2.15,
		"pellets": 1,
		"rpm": 620.0,
		"mag": 32,
		"reserve": 320,
		"spread_base": 0.0072,      # radians at hip
		"spread_ads": 0.0014,
		"spread_move": 0.0075,      # extra radians at full sprint speed
		"spread_per_shot": 0.0016,  # bloom added per shot
		"spread_max": 0.021,
		"bloom_recovery": 0.055,    # radians per second of recovery
		"recoil_pitch": 0.0043,
		"recoil_yaw": 0.0022,
		"recoil_recovery": 0.55,
		"kick_visual": 0.052,
		"ads_fov_reduction": 18.0,
		"zoom": 1.0,
		"reload_time": 1.62,
		"swap_time": 0.42,
		"range": 220.0,
		"falloff_start": 38.0,
		"falloff_end": 120.0,
		"falloff_min": 0.62,
		"tracer_chance": 0.55,
		"shell_eject": true,
		"crosshair": "rifle",
		"hud_color": Color(0.72, 0.90, 1.00),
	},
	{
		"id": KR,
		"name": "KR-7 破片",
		"short": "KR-7",
		"role": "战斗霰弹枪",
		"desc": "一次射出九枚破片。贴脸两发足以清场，远距几乎无效。",
		"sound": "shot_shotgun",
		"damage": 15.5,             # per pellet
		"crit_mult": 1.75,
		"pellets": 9,
		"rpm": 96.0,
		"mag": 7,
		"reserve": 56,
		"spread_base": 0.062,
		"spread_ads": 0.046,
		"spread_move": 0.012,
		"spread_per_shot": 0.008,
		"spread_max": 0.10,
		"bloom_recovery": 0.10,
		"recoil_pitch": 0.0125,
		"recoil_yaw": 0.0045,
		"recoil_recovery": 0.42,
		"kick_visual": 0.135,
		"ads_fov_reduction": 8.0,
		"zoom": 1.0,
		"reload_time": 2.35,
		"swap_time": 0.50,
		"range": 70.0,
		"falloff_start": 9.0,
		"falloff_end": 26.0,
		"falloff_min": 0.18,
		"tracer_chance": 0.22,
		"shell_eject": true,
		"crosshair": "shotgun",
		"hud_color": Color(1.00, 0.74, 0.42),
	},
	{
		"id": SR,
		"name": "SR-4 穿刺",
		"short": "SR-4",
		"role": "精密轨道步枪",
		"desc": "一次充能一发。爆头即击杀，穿透两层机甲。",
		"sound": "shot_sniper",
		"damage": 96.0,
		"crit_mult": 2.6,
		"pellets": 1,
		"rpm": 52.0,
		"mag": 4,
		"reserve": 32,
		"spread_base": 0.013,
		"spread_ads": 0.0004,
		"spread_move": 0.030,
		"spread_per_shot": 0.004,
		"spread_max": 0.035,
		"bloom_recovery": 0.09,
		"recoil_pitch": 0.0205,
		"recoil_yaw": 0.0031,
		"recoil_recovery": 0.30,
		"kick_visual": 0.115,
		"ads_fov_reduction": 44.0,
		"zoom": 3.4,
		"reload_time": 2.05,
		"swap_time": 0.62,
		"range": 400.0,
		"falloff_start": 200.0,
		"falloff_end": 380.0,
		"falloff_min": 0.85,
		"tracer_chance": 1.0,
		"penetration": 2,           # extra enemies a shot can pass through
		"shell_eject": false,
		"crosshair": "sniper",
		"hud_color": Color(0.86, 0.78, 1.00),
	},
]


static func get_def(id: int) -> Dictionary:
	return DEFS[clampi(id, 0, COUNT - 1)]


static func display_name(id: int) -> String:
	return DEFS[clampi(id, 0, COUNT - 1)]["name"]


static func short_name(id: int) -> String:
	return DEFS[clampi(id, 0, COUNT - 1)]["short"]


## Rounds-per-minute converted to seconds between shots.
static func shot_interval(id: int) -> float:
	return 60.0 / float(DEFS[clampi(id, 0, COUNT - 1)]["rpm"])


## Damage after distance falloff. Keeps the shotgun from sniping and the rifle
## from feeling like a pea shooter at the far end of the map.
static func damage_at(id: int, distance: float, critical: bool) -> float:
	var d := get_def(id)
	var base: float = d["damage"]
	var start: float = d["falloff_start"]
	var end: float = d["falloff_end"]
	var floor_k: float = d["falloff_min"]
	var k := 1.0
	if distance > start and end > start:
		k = lerpf(1.0, floor_k, clampf((distance - start) / (end - start), 0.0, 1.0))
	var dmg := base * k
	if critical:
		dmg *= float(d["crit_mult"])
	return dmg
