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

# 统一入口批处理（自动区分本机 Godot 工程与发布包，支持 --edition / --port / --lan / --server）
Start-Host.cmd --server --edition lecture --port 8799 --lan
Start-Host.cmd --server --edition maoxuan --port 8800 --lan

# 零命令行一键双击入口（自动生成当次随机配对码并打开带码教师端浏览器）
启动-正常讲座版.cmd
启动-毛选讲课版.cmd
```

- 教师端：`http://127.0.0.1:8799/`（讲座版）或 `http://127.0.0.1:8800/`（毛选版）；也支持 `?edition=lecture` / `?edition=maoxuan` 预览参数，数据、主题、文案修改与恢复严格按版本隔离。
- 学生端（浏览器）：同一端口的 `/s`，例如 `http://127.0.0.1:8800/s`；课堂里打开 `--lan` 后终端打印随机配对码与网址（每次重启刷新，不复用过期二维码），同一 Wi-Fi 下手机或电脑直接访问。
- 不加 `--lan` 时只监听本机回环，本机访问免配对；开启局域网后，非回环访问 `/ws`、`/api/pairing`、`/api/data` 等接口未带正确配对码均返回 `403`。
- `--port`（1–65535）与 `--edition`（`lecture` / `maoxuan`）均支持 `--flag value` 和 `--flag=value`，参数错误或端口占用（`EADDRINUSE`）会输出中文提示并非零退出；默认端口为 `8765`。
- 验收口径：正常讲座版对应 32 页课件 + 21 组阶段问答 + 14 组现场问答 + 8 段每段 2 分钟的 VR 演示；毛选讲课版对应七讲讲读、学生批注回收与讲读要点揭示。

### 教师端界面与文案编辑

- 教师端右栏收拢为四块：**上课 · 发布 / 课堂入口 / 学生状态 / 文案编辑**；学生主机、学生端画面、历史复盘、关注地点和地图图层收在 **“更多工具”** 折叠区。
- 顶部 **“使用说明”** 内置四页图解：快速上手、文案编辑、课堂入口与状态、常见问题；也可以从说明里直接打开文案编辑。图解文件位于 `tools/teacher/guide/`（`guide_01_overview.png`、`guide_02_copy.png`、`guide_03_right_cards.png`）。
- 点击右上角 **“文案编辑”** 可以修改当前阶段标题、日期、一句话概述、问题、背景、已知、尚未知、沙盘观察、历史后来、下一步提示等字段；点 **“保存并生效”** 后，已打开的教师端与学生端即时刷新，无需重开网页。
- **“恢复本阶段默认”** 只还原当前阶段。原始默认稿分别在 `data/editions/lecture/timeline_nodes.json`（讲座版）、`data/experience/timeline_nodes.json`（公共基线）与 `data/editions/maoxuan/lectures.json`（毛选七讲讲读），不会被覆盖；两版修改分别写入 `data/copy_overrides/lecture.json`、`data/copy_overrides/maoxuan.json` 与 `data/copy_overrides/maoxuan_lectures.json`（运行时文件，不纳入版本库）。

### 学生端与三维地形

- 浏览器学生端 `/s` 右侧按版本渲染内容：讲座版显示当前阶段文案、史料原文、已知 / 尚未知与阶段问题；毛选版以今日读本、原文节选、读思题、学生批注与讲读要点为主线，随教师端同步更新。
- 左侧为象牙白模三维地形（`assets/terrain/shanhe_terrain.glb` 网格配白模着色器，叠加贴地今省界虚线、完整 802 点赤水河干流、会议小房子与全部四渡路线），支持拖动旋转、缩放、**“折叠 / 展开”** 与 **“复位”**；若 WebGL 不可用，自动退回同源白底省界示意图。
- 教师端网页地图、学生端网页地图、Godot 桌 A 纸图与 Godot 桌 B 白模共用同一份省界（`data/prototype/provinces_plan.json`）与赤水河干流（`data/terrain_real/chishui_river_layer.json`，802 点），所有章节常显四渡全部路线，不再使用旧棕色晕渲底图。

### Godot 研究室（可选）

主场景为 `scenes/experience/research_room.tscn`，统一入口场景为 `scenes/experience/hub.tscn`，使用 Godot 4.7.2（Forward+，无头显也可桌面运行）。

```bash
# 正常讲座版
Godot_v4.7.2-stable_win64_console.exe --path . -- --edition=lecture

# 毛选讲课版
Godot_v4.7.2-stable_win64_console.exe --path . -- --edition=maoxuan

# 或通过统一脚本启动主机并连接教师端
Start-Host.cmd --edition maoxuan --teacher-host 192.168.1.10 --teacher-token <配对码> --port 8800
```

版本判定顺序：`--edition=` / `--edition` 参数 > 环境变量 `SHANHE_EDITION` > 导出特性（`maoxuan` / `lecture`） > 默认 `lecture`（见 `scripts/core/edition.gd`）。Godot 端按版本读取 `data/editions/lecture/timeline_nodes.json` 或 `data/editions/maoxuan/lectures.json`，切换窗口标题、统一入口、开场面板、HUD、课程/七讲目录、阶段/讲读任务卡与 XR 课程板；多人批注实时回收与在线文案编辑由网页控制台（`tools/teacher/`）承载。

## 2. 目录结构

```text
Start-Host.cmd          统一启动入口（支持 --edition / --port / --lan / --server / 教师连接参数）
tools/teacher/          教师端 / 学生端网页与 Node 服务
  server.js             教学会话服务、地图数据接口、/api/copy、/guide 路由与 WebSocket
  index.html            教师端（讲读台 / 控制台）：白底省界图、右栏四块、使用说明、文案编辑
  student.html          浏览器学生端 /s：象牙白模三维折叠地形 + 双版本内容
  make_qr.py            学生端扫码二维码生成脚本（随重启刷新，避免旧码残留）
  guide/                页面内四页图解（PNG）
scripts/
  core/edition.gd       双版本判定（lecture / maoxuan）与 data_subdir()/nodes_path()/load_lectures()
  ui/ui_theme.gd        双版本调色板与主题
  experience/research_room.gd  Godot 研究室与版本主题/数据接入
data/
  editions/lecture/     正常讲座版节点数据（timeline_nodes.json）
  editions/maoxuan/     毛选讲课版七讲讲读数据（lectures.json）
  experience/           公共阶段节点基线（timeline_nodes.json）
  prototype/            地点、行动、路线、省界（provinces_plan.json）等教学示意数据
  terrain_real/         赤水河干流图层（802 点）与高程数据
  history/ memorial/ teaching/  史料来源、纪念稿、教学流程
assets/
  terrain/shanhe_terrain.glb   学生端三维地形网格（渲染时以白模着色器覆盖）
  fonts/ figures/       开源字体与人物 / 场景资产
scenes/                  Godot 场景（统一入口、研究室、研究室 XR、苟坝会议等）
docs/                    历史审计、设计说明、修复报告与历次版本文档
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

# 统一入口与场景路由探针（双版本）
Godot_v4.7.2-stable_win64_console.exe --headless --path . res://scenes/experience/hub.tscn -- --hubtest --edition=lecture
Godot_v4.7.2-stable_win64_console.exe --headless --path . res://scenes/experience/hub.tscn -- --hubtest --edition=maoxuan
Godot_v4.7.2-stable_win64_console.exe --headless --path . res://scenes/experience/hub.tscn -- --hubroute=course --quit-after 60

# 教师端服务语法与接口回归
node --check tools/teacher/server.js
node E:\ZCODE\work\_audit_scripts\teacher_server_test.js tools/teacher/server.js 8799
```

- 工程审计与性能记录：`docs/ENGINEERING_AUDIT_2026-12-07.md`
- 历史与空间数据说明：`docs/GeoAudit-01_地理审查报告.md`
- 教师 / 学生使用说明与版本设计文档：`docs/` 目录下有关教师使用说明、学生任务与评价依据及各版本说明。

## 5. 许可与字体

- 项目代码与内容：参赛作品，仅限赛事用途。
- 思源宋体 / 思源黑体（`assets/fonts/`）：SIL Open Font License 1.1，可随项目分发。
- 赤水河矢量干流：OpenStreetMap 贡献者，ODbL 1.0（详见 `data/terrain_real/chishui_river_layer.json` 中的 `source` / `license_note`）。