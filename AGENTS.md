# Agent 接手指南

Rift Ops · 裂隙行动。当前主版本是 Godot 4.8 原生实现。先读 [README.md](README.md)，再看本文件与 [ARCHITECTURE.md](ARCHITECTURE.md)。

## 项目现状一句话

Godot 版已可完整游玩：4 种模式、3 种武器、3 种敌人、导出的 Windows EXE、自动化冒烟测试 56 项全通过。实测性能数据见 [PERFORMANCE.md](PERFORMANCE.md)。

v1.0.0 的 Unreal Engine 5 C++ 源码版保留在分支 `codex/ue5-1.0`，不要删除、不要覆盖它。Godot 主线在 `godot/1.1.0` → `main`。

## 从哪里开始改

| 任务 | 入口 | 必须同步改的地方 |
| --- | --- | --- |
| 鼠标/视角手感 | `scripts/player/player_look.gd` | `scripts/debug/smoke_harness.gd` 的 `_test_mouse_look` 断言、README 的输入说明 |
| 移动/滑铲/跳跃 | `scripts/player/player_controller.gd` | 导出参数就是调参入口，改逻辑要重跑冒烟测试的 movement 段 |
| 新增武器 | `scripts/weapons/weapon_data.gd` 的 `DEFS` | `WeaponData.COUNT`、`view_model.gd` 的 `_build_models` 分支、HUD 武器槽、`AudioDirector._generate_all` 里的枪声 key、主菜单装备卡 |
| 新增敌人 | 新建 `enemy_*.gd` 继承 `EnemyUnit` | `GameDirector.spawn_enemy` 的分支、模式里的 `_pick_kind`、README 敌人表 |
| 新增游戏模式 | 新建 `mode_*.gd` 继承 `GameModeBase` | `GameDirector.start_match` 的 match 分支、主菜单 `MODES` 常量、结算 `build_stats` 键、README 模式表 |
| 关卡布局 | `scripts/world/level_builder.gd` | 改完必须跑 `--audit` 确认出生点 `on_floor=true, on_wall=false` |
| 光照/氛围 | `scripts/world/world_setup.gd` | 曝光值改动会显著影响观感，改完必须截图确认 |
| 材质 | `scripts/world/material_library.gd` | 材质 key 被 level_builder 直接引用，改名要全文搜索 |
| HUD | `scripts/hud/hud.gd` | 全部数据来自 EventBus 信号，不要直接读 gameplay 节点 |
| 菜单/设置 | `scripts/ui/main_menu.gd` | 设置项必须写回 `GameConfig` 并调用对应 apply 函数 |

## 硬性约束

**视角输入**
- 只用 `InputEventMouseMotion.screen_relative`。用 `relative` 会让灵敏度随视口缩放变化。
- 鼠标位移**绝不乘 delta time**。它是位移量，不是速度。
- 异常位移按轴过滤，不要整段丢弃——横转不能被纵向的异常吃掉。
- 俯仰限制 ±89°，只限俯仰。
- 捕获/释放/相机切换后必须有稳定窗口。
- 改完后跑 `godot --path Godot -- --smoke`，`_test_mouse_look` 的断言必须全过。

**敌人**
- 开火瞬间必须重新检查视线。只在决策时检查会导致穿墙攻击。
- 移动必须走 `move_and_slide`，导航网格失效时也不能瞬移穿墙。
- 命中框是 `Area3D`，必须 `set_meta("enemy", self)` 和 `set_meta("critical", is_head)`，否则射线解析不到敌人。

**对象池**
- 战斗中的视觉反馈走 `EffectPool`，不要在开火路径里 `instantiate`。当前池容量：火花 48、曳光 24、弹孔 64、弹壳 18、闪光灯 6。

**命名遮蔽**
- `GameDirector` 有成员 `mode`。`start_match` 的参数**不能**叫 `mode`，否则编译器把成员当 int。曾经踩过。

**GDScript 4 语法**
- 没有 `? :` 三元，用 `a if cond else b`。
- 函数体不能用 `{ }`，用 `:` 加缩进。
- 静态函数里不能访问实例变量。
- 类型推断失败时显式标注类型（`var x: float = ...`）。

**静态函数与 class_name**
- 新增 `class_name` 后需要 `godot --headless --import` 刷新类缓存，否则其他脚本引用会报"找不到类型"。

**导出版本**
- `scripts/debug/*` 的四个 harness 挂在 autoload 上（`SmokeHarness`/`PhysicsProbe`/`LayoutAudit`/`PerfHarness`）。它们只在传对应命令行参数时激活，平时 `set_process(false)`，不影响发布。导出前请在 `export_presets.cfg` 里保留 `exclude_filter`，或接受它们随包发布（体积很小、无副作用）。

## 验证命令

```bash
GODOT="/c/Users/15471/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.8-stable_win64.exe"

cd Godot

# 1. 只查语法（注意：--check-only 对 autoload 标识符会误报，正常）
"$GODOT" --headless --import

# 2. 功能冒烟测试（56 项断言 + 8 张截图）
"$GODOT" --path . --resolution 1600x900 -- --smoke

# 3. 出生点/物理布局审计
"$GODOT" --path . --resolution 1280x720 -- --audit

# 4. 性能实测（真实交火，默认 60 秒）
"$GODOT" --path . --resolution 1920x1080 -- --perf --perf-seconds=60

# 5. 导出 Windows
"$GODOT" --headless --path . --export-release "Windows Desktop" ../Builds/RiftOps.exe
```

`--check-only` 单独跑单个脚本时，`EventBus`/`GameConfig`/`AudioDirector` 会报 "Identifier not found"。这是 autoload 未注册时的必然现象，**不是**真实错误。判断语法正确的标准是：`--import` 无 Parse Error，且 `--smoke` 能跑起来。

## 素材规则

- 只用 CC0 或明确允许再分发的资源。台账在 `Godot/assets/external/LICENSE-INDEX.md` 与 `ASSETS.md`。
- 新增外部素材必须同时更新这两份台账，写清来源 URL、作者、许可。
- 不允许从任何商业游戏提取资源。
- 音效全部由 `AudioDirector` 在运行时合成，不引入第三方音频文件。

## 提交前检查

1. `--import` 无 Parse Error。
2. `--smoke` RESULT: PASS。
3. `--audit` 显示 `on_floor=true on_wall=false`。
4. 有改视觉的，看 `Godot/evidence/*.png` 截图确认没有穿模、溢出、粉色材质。
5. 有改性能相关的，重跑 `--perf` 并更新 `PERFORMANCE.md` 的数字。
6. 不提交 `.godot/`、`Builds/`、`evidence/` 之外的大体积产物，不提交任何凭据。
