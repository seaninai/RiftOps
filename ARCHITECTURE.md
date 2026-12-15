# 系统架构

## 一句话

`Root` 管界面状态，`GameDirector` 管对局生命周期，其余系统之间只通过 `EventBus` 信号通信。

## 顶层节点树

```
Main (Node, root.gd)
├── WorldSetup (Node3D, world_setup.gd)     天空、太阳、补光、飘雪粒子
└── Director (Node3D, game_director.gd)
    ├── Level (Node3D, level_builder.gd)
    │   ├── World
    │   │   ├── Collision (StaticBody3D)     所有静态碰撞体，加入 nav_source 组
    │   │   ├── Props                        无碰撞装饰件
    │   │   └── MergeStem                    有碰撞的可见体
    │   └── Navigation (NavigationRegion3D)
    ├── Look (Node, player_look.gd)          偏航/俯仰状态 + 鼠标捕获
    ├── Player (CharacterBody3D, player_controller.gd)
    │   └── Camera3D
    │       └── ViewModel (Node3D)
    │           └── Rig → Geom(缩放) → Weapon0/1/2 + Arms
    ├── MenuCamera (Camera3D)                主菜单背景环绕镜头
    ├── Effects (Node3D, effect_pool.gd)
    ├── Weapons (Node, weapon_manager.gd)
    ├── [Mode] (Node, mode_*.gd)             当前游戏模式，重启时替换
    └── [Enemy] × N (CharacterBody3D, enemy_*.gd)

CanvasLayer 层（由 Root 创建，挂在自己身上）
├── HUD (GameHUD, layer 2)
├── MainMenu
├── PauseMenu
└── ResultsScreen
```

## 关键设计决策

### 为什么把视角状态和相机分开

`PlayerLook` 只持有 `yaw`/`pitch` 两个浮点数，不管相机节点。`GameDirector._on_look_changed` 把 `yaw` 写给玩家本体（让移动方向和视线对齐），把 `pitch` 写给相机（让胶囊体永不倾倒）。后坐力由 `PlayerController._tick_recoil` 叠加在相机旋转上，作为独立偏移，不污染 `look.pitch`——这就是为什么松开扳机后视角会精确回到原来的瞄准点。

### 为什么主菜单要有独立相机

第一版让菜单环绕镜头直接操纵游戏相机，结果留下了一个 `look_at` 产生的旋转，导致每局开场朝向错误、视图模型不可见。现在 `MenuCamera` 和玩家相机是两个 Camera3D，只通过 `current` 标志切换，互不污染。

### 为什么视图模型的缩放和位置分离

`Rig`（外层，只放位置和旋转）→ `Geom`（内层，只放缩放）→ 武器几何。如果缩放放在外层，位置偏移也会被一起缩放，武器就会贴到近裁剪面上占满屏幕。这个 bug 在截图审查里抓了两次才定位到。

### 为什么命中框用 Area3D + meta

敌人的头/身命中框是 `Area3D`，各自 `set_meta("enemy", self)` 与 `set_meta("critical", is_head)`。武器射线拿到 collider 后先读 meta，因此：
- 爆头是真实碰撞体判定，不是拿射线终点和敌人身高比较。
- 一个 Area3D 上不需要存节点引用链，敌人被回收也不会产生悬垂指针。

### 为什么敌人开火要重新检查视线

`EnemyUnit._act` 的 `ATTACK` 分支在 `_windup_end` 到点时**再调一次** `_has_line_of_sight()`。只在进入 ATTACK 状态时检查的话，玩家可以在敌人蓄力期间走进掩体，仍然被打中——这是"穿墙攻击"最常见的形式。

### 为什么导航烘焙用组而不是根节点

`NavigationMesh.geometry_source_geometry_mode = SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN` + `geometry_source_group_name = "nav_source"`，静态碰撞体挂进这个组。用 `ROOT_NODE_CHILDREN` 会从 `NavigationRegion3D` 自己往下找，而它没有几何体，结果烘焙出 0 个多边形、敌人全部撞墙。这是实测发现的问题，烘焙结果现在会打印多边形数（当前 853 个）。

## 数据流

### 一局的启动

```
MainMenu.start_match(mode_id, weapon_id)
  → Root._on_start_match
    → GameDirector.start_match
       ├─ 清理上一局：_clear_enemies, fx.clear_all, mode.queue_free
       ├─ 重置玩家：reset_state, 位置、朝向、相机、current 标志
       ├─ 重置武器：reset_ammo, set_weapon(instant)
       ├─ 实例化模式：ModeElimination / ZoneControl / Survival / Range
       ├─ mode.setup(self), mode.start()
       └─ state = PLAYING, look.set_paused(false)
```

### 一发射击

```
WeaponManager.tick_trigger  (每帧由 GameDirector 调用)
  ├─ 检查冷却、弹匣、换弹、切枪
  ├─ _fire
  │   ├─ EventBus.weapon_fired → GameDirector 生成曳光/枪口闪光/抛壳
  │   ├─ AudioDirector.play(枪声)
  │   ├─ EventBus.recoil_applied → PlayerController.add_recoil
  │   └─ _cast_pellets  每个弹丸一次射线
  │       ├─ 命中敌人 → on_damage.call(enemy, dmg, point, critical)
  │       │              → GameDirector._on_enemy_damage
  │       │                 → enemy.take_hit → EventBus.enemy_damaged
  │       │                 → EventBus.damage_number（HUD 飘字）
  │       │                 → 击杀时 enemy.died → mode.on_enemy_killed
  │       └─ 命中场景 → on_impact.call → EffectPool.impact + decal
  └─ EventBus.weapon_hit_confirmed(kind) → HUD 命中标记
```

`kind`：0 = 命中，1 = 暴击，2 = 击杀，-1 = 未命中。

### 敌人一次开火

```
EnemyUnit._physics_process
  ├─ _decide → 进入 ATTACK → _begin_attack（蓄力，播充能音）
  ├─ 蓄力到时 → 再次 _has_line_of_sight()
  │   ├─ 有视线 → _fire
  │   │   ├─ 从 muzzle 到玩家眼睛射线
  │   │   ├─ 命中玩家 → player.take_damage
  │   │   │              → EventBus.player_damaged（HUD 方向弧 + 暗角）
  │   │   └─ 未命中 → 偏移目标，曳光从旁边飞过（可见的近失）
  │   └─ 无视线 → 放弃，回到 CHASE，冷却 0.4 s
```

## 事件总线用途

`EventBus` 是唯一的跨模块通信通道。它带来两个好处：

1. HUD 不需要持有任何 gameplay 节点引用，隐藏 HUD 后游戏照常运行。
2. 新增表现层（比如击杀特效、成就）只要订阅信号，不用改 gameplay 代码。

信号清单见 `scripts/autoload/event_bus.gd`，每组都有注释说明用途。

## 性能结构

| 层 | 手段 |
| --- | --- |
| 静态几何 | 共享 `PrimitiveMesh` 缓存（同尺寸的盒子只建一次几何体）、共享材质实例 |
| 战斗特效 | `EffectPool` 预热全部对象，开火路径零 `instantiate` |
| 敌人 | 3 个类型，每类复用材质，命中闪白用 `material_override` 的副本（不影响同类敌人） |
| 导航 | 关卡加载时烘焙一次，运行时只查询 |
| 音频 | 所有音效启动时合成成 `AudioStreamWAV` 缓存，24 个 2D 声部 + 24 个 3D 声部轮转 |
| 画质 | 四档预设直接改 `Environment` 的 SSAO/SSIL/SSR/glow/体积雾/SDFGI 与阴影距离 |

实测数字见 [PERFORMANCE.md](PERFORMANCE.md)。

## 扩展点

- **新武器**：`weapon_data.gd` 的 `DEFS` 加一条 → `view_model.gd` 加一个 `_build_xxx` → 音效 key → 菜单卡片。
- **新敌人**：继承 `EnemyUnit`，在 `_init` 里设数值，覆写 `build_body()`；如需特殊攻击模式，覆写 `_act`。
- **新模式**：继承 `GameModeBase`，实现 `mode_name/start/tick/on_enemy_killed/build_stats`，在 `GameDirector.start_match` 加分支。
- **新地图**：`LevelBuilder` 已经按方法分段（地形/边界/主建筑/中央平台/侧楼/掩体/细节），可以整体替换实现，接口只需保留 `spawn_point/spawn_yaw/zones/enemy_spawn_points/get_spawn_transform/pick_spawn_position`。
