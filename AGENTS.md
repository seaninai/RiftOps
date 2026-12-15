# Rift Ops 开发交接

先读 README.md 和 Docs/Verification.md。项目目标为 UE 5.6.x、Win64、单机。当前版本 1.0.0 的独立 C++ 测试可运行，UE 集成尚待首次构建。请优先拿到真正的编译和实机证据。

## 从哪里开始改

文件均位于 Source/RiftOps/，以下省略同名 .h/.cpp 的扩展名。

| 任务 | 入口 | 必须保持一致的部分 |
| --- | --- | --- |
| 启动与出生 | RiftGameMode、Config/DefaultEngine.ini | Entry 是引擎空地图。GameMode 指定 Pawn 和 HUD，ChoosePlayerStart 提供出生变换 |
| 输入与暂停 | RiftPawn::Tick、Config/DefaultInput.ini | 轴名 RiftLookX/Y。输入来自玩家控制器，暂停时停止对局模拟。首次进入和恢复丢弃一帧视角增量 |
| 玩法与平衡 | RiftSim::start / step，实际类型 Rift::Sim | 三模式目标、计时、冷却、连击、射线、遮挡、寻路与复位均在此。保持纯标准 C++11，禁止包含 UE 头 |
| 场景、动画、机甲与特效 | RiftStage::Build / Present | Build 仅运行一次，Present 更新动态实例。静态碰撞来自 Rift::Walls，单独添加可见物体不会自动获得碰撞 |
| 提示与结算 | RiftHUD::DrawHUD | 核对模式目标、弹匣容量、菜单文字及 README 同步，新增字符需验证字体覆盖 |
| 合成音效 | RiftAudio::Play | 每次播放独立 FIFO，缓存 PCM。核对并发、延迟停止及组件回收 |
| 自动验收 | Tests/SimTests.cpp、Scripts/Test.ps1、.github/workflows/simulation.yml | 使用真实 RiftSim.cpp。不要在测试中重新实现一套判定规则 |

## 运行时约定

- 坐标为 +X 前、+Y 右、+Z 上。模拟使用米、秒、角度，UE 世界单位为厘米。Box 的 x/y 是中心，w/d 是全宽，h 从地面起算。碰撞是平面移动配合三维命中检测，当前没有攀爬或多层导航。
- Pawn 每帧采集一次输入。长帧拆成至多 50 ms 的小步，单次停顿最多计 1 秒。按键边沿和鼠标增量只送入第一步，持续按住的动作每步传递。不要对鼠标增量再乘 DeltaSeconds。
- 模拟每步清空事件，Pawn 汇总后先调用场景，再调用音效，最后清空。最多 12 个机甲槽位、64 个事件。扩大规模时同步测寻路耗时、实例更新和事件容量。
- 原始异常症状为轻微移动后视角直跳上下极限。保留按轴过滤、开局保护、单步纵向限幅、V 归平和失焦暂停。加速或平滑改动必须覆盖微调、快速横转、反向离开极限以及 60/144 Hz。
- 调射速时保留连续开火的跨帧余量。松开、换弹和切换时不积攒连发次数。不要为了修单次失败而放宽既有测试。
- 三模式索引为 0 歼灭、1 占点、2 生存。装备为 0 VX、1 KR、2 SR。若加第四项，逐一检查输入、菜单取模、Sim 数组、相机缩放、音色、显示名称和测试。
- 不提交 Binaries、Intermediate、Saved、DerivedDataCache、Dist、账号凭据、未经授权的素材或引擎代码。引入大型二进制资产前先约定 LFS、版权台账和打包范围。

## 下一位 agent 的第一项任务

1. 从干净分支运行独立测试，记录编译器和退出码。检查 UE_ROOT 和 Windows SDK，再执行 UE.ps1 Build。若失败，保存第一条 UHT、C++ 或链接错误及所在文件，修复后重新运行。
2. 按 Docs/Verification.md 的清单运行 Standalone，再验证 Win64 打包版。重点核对 Entry 地图能否生成 Pawn、BasicShapeMaterial 的 Color 参数是否生效、相机与右键输入、各菜单和音效。
3. 记录截图、实际帧时间和音频组件数量。优先解决首轮编译与交互问题，再做美术升级。不要把其他运行环境的帧率作为本项目基线。
4. 保留原发布标签。后续补丁用独立分支和 PR，在 CHANGELOG 写明变化。发版同步 DefaultGame.ini、uproject 描述、README 与标签。
