# Rift Ops · 裂隙行动

原创单人 3D 第一人称射击游戏。当前主版本是 **Godot 4.8 原生实现**，v1.1.0 起以 Godot 为开发主线。

上一版 v1.0.0 是 Unreal Engine 5.6 C++ 源码版，保留在独立分支 `codex/ue5-1.0`，历史与标签不动。

## 快速开始

**直接游玩**：解压 Release 压缩包，双击 `RiftOps.exe`。无需安装任何运行时。

**从源码运行**：安装 [Godot 4.8](https://godotengine.org/download)，或用命令行：

```bash
cd Godot
godot --path . --resolution 1920x1080
```

也可以直接用 Godot 编辑器打开 `Godot/project.godot` 后按 F5。

## 操作

| 键位 | 动作 |
| --- | --- |
| W A S D | 移动 |
| 左 Shift | 冲刺 |
| 空格 | 跳跃（松开可缩短跳跃高度） |
| C | 高速移动时滑铲，静止时切换蹲伏 |
| Ctrl | 按住蹲伏 |
| 鼠标左键 | 开火 |
| 鼠标右键 | 瞄准 |
| R | 换弹 |
| 1 / 2 / 3 | VX-9 / KR-7 / SR-4 |
| 鼠标滚轮 | 循环切枪 |
| Q | 震荡波（半径 11 m，冷却 16 秒） |
| V | 恢复平视（把俯仰角归零） |
| Esc 或 P | 暂停 |
| F3 | 调试信息（帧率、绘制调用、图元数） |
| F11 | 切换全屏 |

## 游戏模式

| 模式 | 目标 | 时限 |
| --- | --- | --- |
| 限时歼灭 | 击毁 22 台机甲 | 120 秒 |
| 轮换占点 | 在青色信标内累计坚守 42 秒，据点每 22 秒轮换 | 170 秒 |
| 波次生存 | 抵御 5 波，共 45 台 | 无时限 |
| 靶场训练 | 自由练习，无失败条件 | 无时限 |

## 三种装备

三种武器的手感刻意做得不同，不只是数值差异：

| 装备 | 类型 | 特点 |
| --- | --- | --- |
| **VX-9 脉冲** | 自动步枪 | 620 RPM，后坐可控，中距离最稳。默认首选。 |
| **KR-7 破片** | 战斗霰弹枪 | 一次 9 枚弹丸，贴脸两发清场，26 m 外伤害衰减到 18%。 |
| **SR-4 穿刺** | 精密轨道步枪 | 52 RPM 单发，爆头必杀，可穿透两台机甲。瞄准时 FOV 收窄 44 度。 |

## 敌人

| 敌人 | 血量 | 行为 |
| --- | --- | --- |
| 侦察机 | 74 | 高速突进，频繁侧翼包抄 |
| 重装机 | 210 | 缓慢但厚甲，会蓄力冲锋撞击 |
| 哨戒机 | 96 | 保持 26 m 距离，蓄力 0.86 秒后开枪 |

所有敌人都用 `NavigationAgent3D` 在烘焙好的导航网格上寻路，且**开火瞬间会重新检查视线**，所以躲在掩体后不会被穿墙击中。

## 鼠标输入

WebGL 旧版的「轻推鼠标视角瞬间锁死到天空或地面」问题在 Godot 版里逐条处理：

- 只用 `screen_relative`（不是 `relative`，后者会被视口缩放污染）。
- 位移直接换算成角度，**不乘 delta time**。
- 按轴过滤异常位移，而不是整段丢弃——横转不会因为纵向出现异常就被吃掉。
- 捕获/释放/相机切换后有 120 ms 稳定窗口，吸收操作系统重新定位光标产生的假位移。
- 俯仰角限制在 ±89°，只有俯仰受限，偏航不受限。
- V 键恢复平视；失焦自动暂停且重新捕获不会跳变。

这些行为有自动化断言覆盖，见 [TESTING.md](TESTING.md)。

## 工程结构

```
Godot/
  project.godot
  scenes/Main.tscn
  scripts/
    autoload/   输入映射、配置、事件总线、程序化音频
    core/       根状态机、对局总控
    player/     视角、移动、第一人称视图模型
    weapons/    武器数据、射击/弹药/换弹
    enemies/    敌人基类 + 三种类型 + 训练靶
    modes/      四种游戏模式
    world/      关卡生成、材质库、天空与环境
    hud/  ui/   抬头显示、主菜单、暂停、结算
    fx/         对象池化特效
    debug/      冒烟测试、性能实测、布局审计（发行版不含）
  assets/external/   外部 CC0 素材与授权台账
```

架构细节与数据流见 [ARCHITECTURE.md](ARCHITECTURE.md)。

## 素材与许可

代码与文档为 MIT。外部素材全部为 CC0，逐项来源见 [ASSETS.md](ASSETS.md) 与 `Godot/assets/external/LICENSE-INDEX.md`。

未使用任何商业游戏的提取资源。所有音效在运行时由代码合成，不含第三方音频文件。

## 文档

- [AGENTS.md](AGENTS.md) — 接手任何 AI Agent 或开发者先读
- [ARCHITECTURE.md](ARCHITECTURE.md) — 系统架构与数据流
- [ROADMAP.md](ROADMAP.md) — 后续路线
- [CHANGELOG.md](CHANGELOG.md) — 版本变更
- [ASSETS.md](ASSETS.md) — 素材来源与授权
- [TESTING.md](TESTING.md) — 测试方法与验收标准
- [PERFORMANCE.md](PERFORMANCE.md) — 实测性能数据
- [HANDOFF.md](HANDOFF.md) — 当前进度、已知问题、下一步
- [Docs/Verification.md](Docs/Verification.md) — 历史 UE5 版的验收清单

## 许可

原创代码与文档：MIT，见 [LICENSE](LICENSE)。
引擎本身需自行安装并遵循其许可条款。
