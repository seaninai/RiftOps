# 当前进度与交接

最后更新：2026-12-15 · 分支 `godot/1.1.0`

## 已完成并验证

| 项 | 状态 | 证据 |
| --- | --- | --- |
| Godot 4.8 工程可启动 | ✅ | `--import` 无 Parse Error |
| 鼠标视角 11 项断言 | ✅ | `--smoke` 中 `_test_mouse_look` 全过 |
| 四种模式可玩 | ✅ | `--smoke` 中 `_test_modes` 全过 + 截图 |
| 移动/跳跃/蹲伏 | ✅ | `--smoke` 中 `_test_movement` 全过 |
| 射击/击杀/暴击/衰减 | ✅ | `--smoke` 中 `_test_combat` 全过 |
| 暂停/恢复视角不跳 | ✅ | `--smoke` 中 `_test_pause` 全过 |
| 结算界面 | ✅ | `--smoke` 中 `_test_results` 全过 |
| 出生点无遮挡 | ✅ | `--audit` 显示 `on_floor=true on_wall=false colliders=0` |
| 导航网格 | ✅ | 853 个多边形，敌人可寻路 |
| 主菜单铺满屏幕 | ✅ | 改用 `set_anchors_and_offsets_preset` |
| HUD 标签定位 | ✅ | toast/连击/调试三个标签改用 offsets |
| 伤害方向弧 | ✅ | 方位角公式改为 `atan2(local.z, local.x)` |
| 斜坡护栏遮挡视野 | ✅ | 已删除错误偏移的护栏 |
| 性能实测 | ✅ | 见 [PERFORMANCE.md](PERFORMANCE.md) |

冒烟测试最近一次结果：**56 项通过 / 0 失败**。

## 进行中 / 未完成

- [ ] **Windows EXE 导出**：Godot 4.8 导出模板 1.35 GB 在此机器上 GitHub 直连只有 ~150 B/s，改用镜像后到 ~1 GB 仍在下载。模板未就位前无法导出。见下方"如何继续"。
- [ ] **视图模型观感**：几何比例已修正到不遮挡视野（缩放与位置分层，`Rig` 放位置、`Geom` 放缩放），但武器本身仍是盒子组合，观感偏简陋。ROADMAP v1.3.0 计划替换为真模型。
- [ ] **曝光调校**：从 1.05 逐步降到 0.38，画面不再过曝，但雪地仍偏亮。需要一轮人工目视微调。
- [ ] **Kenney 模型未在运行时使用**：217 个 GLB 已入库，目前全部美术由代码生成。

## 如何继续（下一步第一条命令）

```bash
# 检查导出模板是否下载完成（需要 1,351,038,273 字节）
ls -la ~/AppData/Roaming/Godot/export_templates/templates.tpz

# 若已完成：
cd ~/AppData/Roaming/Godot/export_templates && unzip -o templates.tpz && ls

# 然后导出：
cd /d/game/RiftOpsGodot/Godot
"$GODOT" --headless --path . --export-release "Windows Desktop" ../Builds/RiftOps.exe
```

导出模板的镜像源（按速度排序，实测 gh-proxy.com 最快）：

```
https://gh-proxy.com/https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz
https://ghfast.top/https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz
```

支持 `curl -C -` 断点续传。

## 已知问题

1. **`--check-only` 误报**：单脚本 check-only 会因 autoload 未注册报 `Identifier not found`。这不是缺陷，判断标准见 TESTING.md。
2. **中文依赖系统字体**：headless 无法验证字形，导出到无 CJK 字体的环境会缺字。
3. **绘制调用偏高**：静态几何未合并，每个盒子一个 MeshInstance3D。实测数字见 PERFORMANCE.md。
4. **ADS 未对齐瞄具中心**：视图模型有缩放/位置分层，但还没给每把枪标瞄具参考点，所以瞄准时枪没有精确居中对准星。

## 环境备忘

- Godot：`C:/Users/15471/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.8-stable_win64.exe`
- GPU：RTX 3080（20 GB），驱动 617.14，Vulkan 1.4.351
- 显示器：2560×1440 @ 240 Hz
- 导出模板目录：`~/AppData/Roaming/Godot/export_templates/`

## 分支与仓库

- 仓库：https://github.com/seaninai/RiftOps
- 当前开发分支：`godot/1.1.0`
- UE5 历史：`main` 与 `codex/ue5-1.0` 分支，标签 `v1.0.0`，**不要删除或覆盖**
- Godot 工程在仓库根的 `Godot/` 子目录，UE5 源码在 `Source/`、`Config/`、`Content/`，两者共存互不影响
