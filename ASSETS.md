# 素材来源与授权

本项目**不使用**任何商业游戏的提取资源。所有外部素材均为 CC0 1.0（公有领域），允许商用与再分发。

完整逐项台账（含每个文件的字节数与下载 URL）在 [`Godot/assets/external/LICENSE-INDEX.md`](Godot/assets/external/LICENSE-INDEX.md) 与机器可读的 [`MANIFEST.json`](Godot/assets/external/MANIFEST.json)。

## HDRI 天空（Poly Haven · CC0）

| 文件 | 作者 | 用途 |
| --- | --- | --- |
| `hdri/passendorf_snow_2k.hdr`（5.5 MB） | Grzegorz Wronkowski | **主用**天空，雪地晴空 |
| `hdri/kloppenheim_06_puresky_2k.hdr`（4.4 MB） | Greg Zaal / Jarod Guest | 备用纯天空 |
| `hdri/qwantani_dusk_2_puresky_2k.hdr`（4.6 MB） | Greg Zaal / Jarod Guest | 备用黄昏 |

来源：`https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/2k/{id}_2k.hdr`，通过 `api.polyhaven.com/files/{id}` 取得真实地址。

`WorldSetup` 按优先级列表加载第一个存在的文件；HDR 缺失时自动回退到 `ProceduralSkyMaterial` 冷色程序化天空，不会崩。

## PBR 材质（ambientCG · CC0）

八套 1024×1024 贴图，每套含 Color / NormalGL / Roughness（部分含 AO、Metalness）。

| 目录 | ambientCG ID | 在本项目里用于 |
| --- | --- | --- |
| `SnowGround` | Snow006 | 地面 |
| `MetalPlates` | MetalPlates006 | 实验楼墙体、集装箱 |
| `RustMetal` | Rust009 | 锈蚀管道、烟囱、交叉支撑 |
| `DiamondPlate` | DiamondPlate004 | 中央平台格栅、坡道 |
| `Concrete` | Concrete049 | 混凝土掩体、地基、支柱 |
| `Rock` | Rock064 | 外围雪障岩块 |
| `Tiles` | Tiles141 | 室内地面 |
| `Wood` | Wood099 | 备用 |

来源：`https://ambientcg.com/get?file={ID}_1K-JPG.zip`，逐包 `unzip -t` 校验通过。

材质 key 到目录的映射在 `Godot/scripts/world/material_library.gd`。**改目录名时必须同步改这个文件**，否则贴图静默回退成纯色。

## 模型（Kenney · CC0）

| 目录 | 包 | 文件数 | 用途 |
| --- | --- | --- | --- |
| `models/blaster-kit/` | Blaster Kit 2.1 | 40 GLB | 备用武器外观参考 |
| `models/space-station-kit/` | Space Station Kit 1.0 | 97 GLB | 备用场景道具 |
| `models/survival-kit/` | Survival Kit 2.0 | 80 GLB | 备用场景道具 |

各包含原包 `License.txt`（CC0 原文）与 `Textures/colormap.png`（GLB 的 `images[].uri` 指向它，删掉会丢贴图）。

**当前状态**：v1.1.0 的武器、敌人、场景全部由代码程序化生成（`view_model.gd`、`enemy_*.gd`、`level_builder.gd`），Kenney 模型作为后续替换美术的储备已下载并入库，但**尚未在运行时加载**。这是"备用素材就位但未使用"，不是"已使用"。

## 未完成下载的素材

以下 Kenney 包因 kenney.nl 签名链路带宽只有 1–5 KB/s，多次重试后放弃，**未入库**：

- `city-kit-industrial`（约 5.0 MB）
- `road-block-kit`（约 8.1 MB）
- `factory-kit`（约 4.5 MB）

已在 `LICENSE-INDEX.md` §4.1 记录。需要时可按台账里的回溯方式重新下载。

## 音频

**没有任何第三方音频文件。** 所有音效由 `Godot/scripts/autoload/audio_director.gd` 在启动时用代码合成：正弦扫频、噪声整形、简易低通、软限幅，合成结果转成 `AudioStreamWAV` 缓存。

因此音频部分不涉及授权问题。

## 引擎与字体

- Godot Engine 4.8，MIT 许可，由使用者自行安装，仓库不含引擎源码。
- 界面中文使用 Godot 默认字体回退到系统字体（Windows 上是微软雅黑等）。**导出到无中日韩字体的环境可能出现方块字**，这是已知限制；项目内未捆绑任何字体文件以规避授权问题。

## 许可摘要

- 原创代码与文档：MIT（见 [LICENSE](LICENSE)）。
- 外部素材：CC0 1.0，可自由使用、修改、再分发，无需署名（台账仍保留作者信息以便追溯）。
- 引擎：遵循 Godot 的 MIT 许可。
- 仓库不含引擎源码、商业游戏资产、其他项目的构建产物或任何账号凭据。
