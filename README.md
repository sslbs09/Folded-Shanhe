# 折叠的山河 · 四渡赤水课堂

纪念中国工农红军长征胜利 90 周年
广东生态工程职业学院 2026 年“数智新技艺”作品遴选活动 参赛作品

《折叠的山河》是一套面向高校思政课堂的四渡赤水互动教学软件。当前工程版本 `20.0.0`：同一套工程内置两个发行版本，教师端网页、学生端网页与 Godot 研究室都按版本切换视觉主题；两版共用阶段流程，但文案修改按版本分别保存。

| 版本 | 视觉主题 | 教学重心 | 启动参数 / 标识 |
| --- | --- | --- | --- |
| 正常讲座版 | 档案纸 + 黄铜 | 战役进程、空间推演、历史现场 | `--edition lecture`（默认） |
| 毛选讲课版 | 宣纸 + 朱砂 | 原文讲读、思想方法、学生问题 | `--edition maoxuan` |

## 1. 快速启动（教师端 + 学生端，无需安装学生软件）

环境：Node.js（18 及以上）、Edge / Chrome 浏览器；Godot 研究室为可选部分，需要 Godot 4.7.2。

```bash
# 正常讲座版（档案纸 + 黄铜）
node tools/teacher/server.js --edition lecture --port 8799 --lan

# 毛选讲课版（宣纸 + 朱砂）
node tools/teacher/server.js --edition maoxuan --port 8800 --lan
```

- 教师端：`http://127.0.0.1:8799/`（讲座版）或 `http://127.0.0.1:8800/`（毛选版）。
- 学生端（浏览器）：同一端口的 `/s`，例如 `http://127.0.0.1:8800/s`；课堂里打开 `--lan` 后终端打印的配对码网址，同一 Wi-Fi 下手机或电脑直接访问。
- 不加 `--lan` 时只监听本机回环，本机访问免配对；开启局域网后，非回环访问需要终端打印的随机配对码，不会把默认口令写死在代码里。
- `--port` 可自行更换；默认端口为 `8765`。

### 教师端界面与文案编辑

- 教师端右栏收拢为四块：**上课 · 发布 / 课堂入口 / 学生状态 / 文案编辑**；学生主机、学生端画面、历史复盘、关注地点和地图图层收在 **“更多工具”** 折叠区。
- 顶部 **“使用说明”** 内置四页图解：快速上手、文案编辑、课堂入口与状态、常见问题；也可以从说明里直接打开文案编辑。图解文件位于 `tools/teacher/guide/`（`guide_01_overview.png`、`guide_02_copy.png`、`guide_03_right_cards.png`）。
- 点击右上角 **“文案编辑”** 可以修改当前阶段标题、日期、一句话概述、问题、背景、已知、尚未知、沙盘观察、历史后来、下一步提示等字段；点 **“保存并生效”** 后，已打开的教师端与学生端即时刷新，无需重开网页。
- **“恢复本阶段默认”** 只还原当前阶段。原始默认稿在 `data/experience/timeline_nodes.json`，不会被覆盖；两版修改分别写入 `data/copy_overrides/maoxuan.json` 与 `data/copy_overrides/lecture.json`（运行时文件，不纳入版本库）。

### 学生端与三维地形

- 浏览器学生端 `/s` 右侧是当前阶段文案、史料原文、已知 / 尚未知与问题，随教师端同步更新。
- 左侧为三维地形（`assets/terrain/shanhe_terrain.glb`），支持拖动旋转、缩放，以及 **“折叠 / 展开”** 与 **“复位”**。若模型缺失，会退回白底省界示意图。
- 教师端地图为白底简易省界图：四川 / 重庆 / 贵州 / 云南四省市边界用虚线区分，叠加省名水印；赤水河干流为 OSM 完整干流简化后的 802 个坐标点（源头至合江入长江）。

### Godot 研究室（可选）

主场景为 `scenes/experience/research_room.tscn`，使用 Godot 4.7.2（Forward+，无头显也可桌面运行）。

```bash
# 正常讲座版
Godot_v4.7.2-stable_win64_console.exe --path . -- --edition=lecture

# 毛选讲课版
Godot_v4.7.2-stable_win64_console.exe --path . -- --edition=maoxuan
```

版本判定顺序：`--edition=` 参数 > 环境变量 `SHANHE_EDITION` > 导出特性（`maoxuan` / `lecture`） > 默认 `lecture`（见 `scripts/core/edition.gd`）。研究室的主题切换由 `scripts/ui/ui_theme.gd` 与 `scripts/experience/research_room.gd` 接入。

## 2. 目录结构

```text
tools/teacher/          教师端 / 学生端网页与 Node 服务
  server.js             教学会话服务、地图数据接口、/api/copy、/guide 路由与 WebSocket
  index.html            教师端（讲读台 / 控制台）：地图、右栏四块、使用说明、文案编辑
  student.html          浏览器学生端 /s：三维折叠地形 + 阶段文案
  guide/                页面内四页图解（PNG）
scripts/
  core/edition.gd       双版本判定（lecture / maoxuan）与文案子目录约定
  ui/ui_theme.gd        双版本调色板与主题
  experience/research_room.gd  Godot 研究室与版本主题接入
data/
  experience/           阶段节点文案（timeline_nodes.json 为默认稿）
  prototype/            地点、行动、路线、省界等教学示意数据
  terrain_real/         赤水河干流图层与地形晕渲数据
  history/ memorial/ teaching/  史料来源、纪念稿、教学流程
assets/
  terrain/shanhe_terrain.glb   学生端三维地形模型
  fonts/ figures/       开源字体与人物 / 场景资产
scenes/                  Godot 场景（研究室、研究室 XR 等）
docs/                    历史审计、设计说明与历次版本文档
builds/                  本机导出的演示包（不纳入版本库）
```

## 3. 地图与史实边界（重要）

- 历史内容以 `docs/第一关_四渡赤水_历史内容基线_v0.1.md` 为唯一准入基线，界面文字可追溯到 S01–S07 来源与 H-01–H-06 事实卡。
- 省界、地形与河道均为**教学示意**：省界为简化示意线，赤水河为 OSM 干流中线经约 45 m 容差简化（ODbL 署名共享），不代表官方水文岸线或行政界线。正式公开或参赛展示前，仍需按学校流程办理地图审核或改用标准地图。
- “部署（3.20 计划）”与“实施（3.21–22 执行）”始终分开呈现；电文仅用关键摘录并标注待核。
- 学生端 / 教师端用于课堂演示；Godot XR 入口需要本机 OpenXR 运行时，无头显时使用桌面模式。

## 4. 自动验收与文档

```bash
# Godot headless 自动验收（桌面主流程）
Godot_v4.7.2-stable_win64_console.exe --headless --path . -- --autotest
```

- 工程审计与性能记录：`docs/ENGINEERING_AUDIT_2026-12-07.md`
- 历史与空间数据说明：`docs/GeoAudit-01_地理审查报告.md`
- 教师 / 学生使用说明与版本设计文档：`docs/` 目录下有关教师使用说明、学生任务与评价依据及各版本说明。

## 5. 许可与字体

- 项目代码与内容：参赛作品，仅限赛事用途。
- 思源宋体 / 思源黑体（`assets/fonts/`）：SIL Open Font License 1.1，可随项目分发。
- 赤水河矢量干流：OpenStreetMap 贡献者，ODbL 1.0（详见 `data/terrain_real/chishui_river_layer.json` 中的 `source` / `license_note`）。