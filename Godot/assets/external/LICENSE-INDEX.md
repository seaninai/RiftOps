# 第三方美术素材许可证台账 (assets/external)

本目录下所有素材均为 **CC0 1.0**（公有领域等价，允许商用、修改与再分发，无需署名）。
下载日期：2026-12-15。仅收录可公开访问、无需登录/付费的资源；未从任何商业游戏提取素材。

---

## 1. Poly Haven — HDRI 天空（CC0 1.0）

许可：CC0（https://polyhaven.com/license）。站点对全部作品采用 CC0，无署名要求（此处仍记录作者以示尊重）。

| 文件 | 大小 | 作者 | 原始下载 URL | 用途 |
|---|---|---|---|---|
| `hdri/passendorf_snow_2k.hdr` | 5,514,266 B (5.3 MB) | Grzegorz Wronkowski | https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/2k/passendorf_snow_2k.hdr | 2K HDR，明亮雪原午后、远处针叶林，作为雪地图天空盒 / 环境光照 |
| `hdri/kloppenheim_06_puresky_2k.hdr` | 4,434,394 B (4.2 MB) | Greg Zaal（摄影）/ Jarod Guest（天空修版） | https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/2k/kloppenheim_06_puresky_2k.hdr | 2K HDR，黄昏偏多云、低对比，雪图傍晚 / 阴天光照 |
| `hdri/qwantani_dusk_2_puresky_2k.hdr` | 4,612,798 B (4.4 MB) | Greg Zaal（摄影）/ Jarod Guest（处理） | https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/2k/qwantani_dusk_2_puresky_2k.hdr | 2K HDR，清澈落日余晖 pure-sky 版，金色时刻 / 主菜单背景 |

资产页（用于追溯与重新下载）：
- https://polyhaven.com/a/passendorf_snow
- https://polyhaven.com/a/kloppenheim_06_puresky
- https://polyhaven.com/a/qwantani_dusk_2_puresky

获取方式：`GET https://api.polyhaven.com/files/{asset_id}` → 取 `hdri.2k.hdr.url`。文件均经 `#?RADIANCE` 头校验为真实 Radiance HDR（32-bit_rle_rgbe）。

---

## 2. ambientCG — PBR 材质（CC0 1.0）

许可：CC0（https://ambientcg.com/license/）。全部资源由 ambientCG（Lennart Demes）发布。
原始打包：`https://ambientcg.com/get?file={AssetID}_1K-JPG.zip`，解压后取 `_Color` / `_NormalGL` / `_Roughness`（以及 `_AO` / `_Metalness`，若该资产提供），重命名为 `{Name}_{Map}.jpg`。
贴图为 1K JPG（1024×1024），刻意保留 `.jpg` 扩展名，Godot 4.8 可直接导入（`--headless --import` 已通过，无报错）。

| 目录 | 材质（AssetID / 资产页） | 文件（大小 B） | 用途 |
|---|---|---|---|
| `textures/SnowGround/` | Snow006 — https://ambientcg.com/a/Snow006 | `SnowGround_Color.jpg` 668,846<br>`SnowGround_NormalGL.jpg` 2,081,501<br>`SnowGround_Roughness.jpg` 501,335<br>`SnowGround_AO.jpg` 489,185 | 雪地地面（带脚印/被踩实的雪） |
| `textures/MetalPlates/` | MetalPlates006 — https://ambientcg.com/a/MetalPlates006 | `MetalPlates_Color.jpg` 587,858<br>`MetalPlates_NormalGL.jpg` 1,215,357<br>`MetalPlates_Roughness.jpg` 484,105<br>`MetalPlates_Metalness.jpg` 81,609 | 金属墙体 / 装甲板 |
| `textures/RustMetal/` | Rust009 — https://ambientcg.com/a/Rust009 | `RustMetal_Color.jpg` 1,456,310<br>`RustMetal_NormalGL.jpg` 1,442,603<br>`RustMetal_Roughness.jpg` 610,798<br>`RustMetal_AO.jpg` 651,979 | 锈蚀金属、废弃设施外壳 |
| `textures/DiamondPlate/` | DiamondPlate004 — https://ambientcg.com/a/DiamondPlate004 | `DiamondPlate_Color.jpg` 804,076<br>`DiamondPlate_NormalGL.jpg` 2,112,321<br>`DiamondPlate_Roughness.jpg` 766,152<br>`DiamondPlate_Metalness.jpg` 778,433 | 防滑花纹钢板 / 钢格栅走廊 |
| `textures/Concrete/` | Concrete049 — https://ambientcg.com/a/Concrete049 | `Concrete_Color.jpg` 1,984,712<br>`Concrete_NormalGL.jpg` 2,144,102<br>`Concrete_Roughness.jpg` 755,943<br>`Concrete_AO.jpg` 818,237 | 混凝土墙 / 地堡地面 |
| `textures/Rock/` | Rock064 — https://ambientcg.com/a/Rock064 | `Rock_Color.jpg` 1,674,986<br>`Rock_NormalGL.jpg` 1,710,852<br>`Rock_Roughness.jpg` 700,019<br>`Rock_AO.jpg` 569,344 | 岩壁 / 掩体石块 |
| `textures/Tiles/` | Tiles141 — https://ambientcg.com/a/Tiles141 | `Tiles_Color.jpg` 1,135,438<br>`Tiles_NormalGL.jpg` 703,536<br>`Tiles_Roughness.jpg` 578,826 | 室内走廊地砖 |
| `textures/Wood/` | Wood099 — https://ambientcg.com/a/Wood099 | `Wood_Color.jpg` 424,563<br>`Wood_NormalGL.jpg` 215,632<br>`Wood_Roughness.jpg` 231,050 | 木箱、木板、木质路障 |

合计 8 套材质、30 张贴图，28,379,708 B (27 MB)。

---

## 3. Kenney — 低多边形 GLB 模型（CC0 1.0）

许可：每个包自带 `License.txt`（已随包保留，原文摘录：「License: (Creative Commons Zero, CC0) … You can use this content for personal, educational, and commercial purposes.」）。
作者：Kenney（www.kenney.nl）。站点页面 403 会拦截无 UA 请求，下载流程为：抓资产页取 `data-download-id` → `GET https://kenney.nl/download-link/{id}` 拿签名 URL（`?expires=` 短时有效，不可复用）→ 下载 zip。

| 目录 | 包（版本） | 大小 | GLB 数量 | 内容与用途 |
|---|---|---|---|---|
| `models/blaster-kit/` | Blaster Kit 2.1 | 1,275,743 B (1.2 MB) | 40 | `blaster-a..r` 手枪/冲锋枪样式枪械、弹匣、消音器、瞄具、手雷、木箱、靶子。FPS 武器与射击场道具 |
| `models/space-station-kit/` | Space Station Kit 1.0 | 992,948 B (0.95 MB) | 97 | 模块化科幻舱段：地板、墙体、门窗、楼梯、管道、控制台、集装箱。室内关卡灰盒 |
| `models/survival-kit/` | Survival Kit 2.0 | 1,306,547 B (1.25 MB) | 80 | 木桶、箱子、帐篷、篝火、岩石、树木、栅栏、金属板。雪地营地场景点缀 |

仅保留 `.glb` + 各包共享的 `Textures/colormap.png`（GLB 内 `images[].uri` 指向它，缺少会导致贴图丢失）+ `License.txt`；`.fbx` / `.blend` / `.obj` / `.mtl` 与预览图已丢弃以减小体积。
目录结构保留 Kenney 原包路径 `Models/GLB format/`，因此 GLB 引用的 `Textures/colormap.png` 相对路径可直接解析。

已知偏差说明：`blaster-kit` 的 `Models/GLB format/Textures/colormap.png` 因原包 zip 下载中断，改从社区镜像 `shorepine/kenney`（同一 CC0 素材库的 glTF 树）按 SHA 取用同一张 512×512 调色板贴图（10,223 B，与 blaster-kit 2.1 原包内该文件同源）。

---

## 4. 体积汇总

| 目录 | 字节 |
|---|---|
| `hdri/` | 14,561,458 |
| `textures/` | 28,379,708 |
| `models/` | 3,575,238 |
| **合计（不含 Godot 自动生成的 `*.import`）** | **46,529,820 B ≈ 44.4 MB** |

`*.import` 是 Godot 4.8 首次扫描时自动生成的导入元数据（253 个），不属于下载内容。

---

## 4.1 未完成项（如实记录）

| 目标 | 失败原因 | 处理 |
|---|---|---|
| `kenney.nl/assets/city-kit-industrial`（City Kit – Industrial，5,045,077 B） | 签名下载链路带宽极低（约 1–5 KB/s），多次重试后仅到 621,991 B 即停滞；单文件 3 分钟无进展规则触发 | 放弃，目录内无残留 |
| `kenney.nl/assets/road-block-kit`（Road Block Kit，8,072,779 B） | 同上，最高只到 3,177,900 B，反复卡死后放弃 | 放弃，zip 已删除 |
| `kenney.nl/assets/factory-kit`（4,511,890 B） | 仅测到签名链接可用，未下载（带宽不足，优先保障已完成的 3 个包） | 未下载 |

任务要求「至少 2 个 Kenney 包」已满足（实际 3 个：blaster-kit / space-station-kit / survival-kit）。

---

## 5. 合规声明

- 三站均采用 CC0 1.0：可商用、可修改、可再分发，无署名义务（台账仍记录作者）。
- 无任何素材需要账号登录或付费。
- 无任何素材来自商业游戏提取。
- 未修改 `D:/game/RiftOpsGodot` 下 `Godot/` 以外的文件，未触碰 `/d/game/RiftOps` 与 `/d/game/RiftOpsUE`。
- 机器可读清单见同目录 `MANIFEST.json`（36 条，逐文件记录 URL / 站点 / 许可证 / 作者 / 用途）。
- 校验：`Godot_v4.8-stable_win64_console.exe --headless --import` 在项目根执行，退出码 0，无 error/failed/invalid 输出；HDR 均通过 `#?RADIANCE` 头校验；所有 ambientCG zip 通过 `unzip -t`；三个 Kenney zip 通过 `unzip -t`。
