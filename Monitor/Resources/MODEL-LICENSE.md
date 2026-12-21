# 3D 人物模型授权与来源（AllTime / Monitor 健康栏）

本仓库中的 `realistic-male-character.usdz` 是**现成下载复用的第三方模型**，不是本项目生成的。

| 项目 | 内容 |
| --- | --- |
| 模型名 | Realistic Male Character |
| 来源页面 | https://mint.gg/free-3d-models/realistic-male-character |
| 授权 | CC0 1.0 Universal（公有领域贡献） |
| 授权要点 | 可商用、可修改、可再分发，无需署名（本项目仍在此登记来源） |
| 三角面数 | 19,464 |
| 原始格式 | GLB，约 1.5 MB |
| 落地文件 | `Monitor/Resources/realistic-male-character.usdz` |
| 文件大小 | 4,059,352 字节 |
| sha256 | `adfb151a92e83ca56ecd6038ffcebe13f0c5ef653f1d116199da30e5e52cc02e` |
| 下载日期 | 2026-12-21 |
| 包内结构 | `model.usda` + 3 张贴图 |
| 包围盒 | 0.804 × 1.9 × 0.382 m（Y-up） |
| 骨骼 | **静态模型，无骨骼、无动画**（不驱动动作，仅静态展示 + 容器节点旋转 / 缩放） |

## 使用说明

- 运行时通过 `Entity(contentsOf:)` 异步加载 Bundle 内的 usdz，用 `visualBounds` 归一化到 1.55 m 高并居中，脚底落在 y = 0。
- 体重联动只是把人物容器在 X 方向做 0.90–1.08 倍宽度缩放，**纯视觉示意，不是医学、体成分或健身建议**。
- 模型文件本身随 App 打包（Copy Bundle Resources）；本文件仅作授权登记，不进 Resources 阶段。

## 授权原文

CC0 1.0 Universal (CC0 1.0) Public Domain Dedication
https://creativecommons.org/publicdomain/zero/1.0/
