# Rift Ops · 裂隙行动 1.0

单人 3D 竞技场 FPS。用 Unreal Engine 5.6 和 C++ 实现，目标平台为 Windows x64。雪山科研站、机甲和三款虚构装备在运行时生成。游戏通过原生视口读取鼠标，不依赖浏览器。当前 HUD 使用英文。

**v1.0.0 是源码发布。** 对局逻辑已在 Windows 用 g++ 独立编译测试，也通过了 [Linux 回归测试](https://github.com/seaninai/RiftOps/actions/runs/49484785384)。没有随附 EXE。尚未在 UE 5.6 编译、打包或实机验收，首次构建可能需要修正引擎接口。没有可信的 UE 帧率数据。

[构建与验收](Docs/Verification.md) · [Agent 交接](AGENTS.md) · [版本说明](CHANGELOG.md) · [源码许可](LICENSE)

## 从克隆到启动

1. 用 Epic Games Launcher 安装 **UE 5.6.x**，保留 Windows 目标平台与引擎默认内容。参考 [Epic 安装说明](https://dev.epicgames.com/documentation/en-us/unreal-engine/install-unreal-engine)。
2. 安装 Visual Studio 2022 17.14，选择“使用 C++ 的游戏开发”、MSVC v143 和 Windows SDK。详见 [Epic 的 5.6 工具链说明](https://dev.epicgames.com/documentation/en-us/unreal-engine/setting-up-visual-studio-development-environment-for-cplusplus-projects-in-unreal-engine?application_version=5.6)。
3. 在 PowerShell 中执行以下命令。若使用默认安装路径，可省略设置 UE_ROOT 的一行。

~~~powershell
git clone https://github.com/seaninai/RiftOps.git
cd RiftOps
$env:UE_ROOT = 'D:\Epic Games\UE_5.6'
.\Scripts\UE.ps1 Check
.\Scripts\UE.ps1 Run
~~~

`Run` 会先调用 UnrealBuildTool 构建 RiftOpsEditor，再以独立游戏窗口打开。第一次启动需要编译着色器。编辑器用户可在 Build 成功后双击 `RiftOps.uproject`，选择 Standalone Game。编辑器中未按 Play 时空场景是预期行为，场景由 C++ 构建。打包命令为 `.\Scripts\UE.ps1 Package`，目标目录为 `Dist/`，保留整个输出目录。

## 第一局

左右方向键选模式，上下方向键选初始装备，Enter 开始。初次建议选 Elimination 和 VX。红、黄、橙色机甲分别对应普通、迅捷和重型。受伤后避开交火约 3 秒开始恢复，击毁机甲也能回复生命。间隔小于 2.6 秒的连续击毁会累积，每三次额外回血并刷新震荡波。

| 模式 | 目标 |
| --- | --- |
| Elimination | 120 秒内击毁 25 台机甲 |
| Zone Control | 150 秒内在目标区累计停留 35 秒，区域每 25 秒轮换 |
| Survival | 五波依次出现 5、6、7、8、9 台，波次之间补满生命和弹药 |

| 键位 | 动作 |
| --- | --- |
| WASD、左 Shift、空格、C | 移动、冲刺、跳跃、滑铲 |
| 鼠标左键、右键、R | 开火、瞄准、换弹 |
| 1 / 2 / 3 或滚轮 | VX 脉冲、KR 散射、SR 精确 |
| Q | 震荡波，冷却 16 秒 |
| V、加减键 | 恢复平视、调整灵敏度 |
| P 或 Esc | 暂停或继续。编辑器内优先用 P，Esc 可能退出 PIE |
| 暂停中按 M、结算后按 Enter | 返回大厅、重新开局 |

## 只改玩法时

无需安装 UE。Windows 安装 g++ 后运行 `.\Scripts\Test.ps1`。Linux 或 macOS 在仓库根执行以下命令。

~~~sh
g++ -std=c++11 -Wall -Wextra -Werror -ISource/RiftOps Source/RiftOps/RiftSim.cpp Tests/SimTests.cpp -o /tmp/RiftTests
/tmp/RiftTests
~~~

[自动测试](.github/workflows/simulation.yml) 在 Linux 上同时启用地址与未定义行为检查。测试会布置敌人位置以验证命中和通关，不能据此判断真人难度、视觉质量或游戏帧率。

## 许可与贡献

本仓库原创代码及文档采用 MIT。Unreal Engine、引擎内置材质和网格由使用者另行安装，遵循 [Epic 的许可条款](https://www.unrealengine.com/eula/unreal)。仓库不包含引擎源码、商业游戏资产或其他项目的构建产物。贡献前请阅读 [AGENTS.md](AGENTS.md)，在 PR 中写明通过的命令、尚未覆盖的部分及画面证据。
