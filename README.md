# 折叠的山河 · 四渡赤水互动教学系统

> **纪念中国工农红军长征胜利 90 周年（1936—2026）**  
> 广东生态工程职业学院 2026 年“数智新技艺”作品遴选活动 参赛作品  
> 当前基线：`v20.0.0`（双版本统一工程 · Godot 4.7.2 + Node.js 18+）  
> **专门数据来源与授权文档**：[DATA_SOURCES.md](DATA_SOURCES.md)（含全部 27 条权威党史文献、DEM/OSM 地理数据、肖像与开源许可）

---

## 一、项目简介

**《折叠的山河》** 是一套面向高校思政课堂与历史讲座的四渡赤水三维空间互动教学系统。它试图改变“按已知结果倒推战史、死记时间点”的传统讲法，把学生放回 1935 年 1 月至 5 月的信息视野里——先看当时可知的电报与地形，独立作出判断，再由教师统一揭示历史后来。

### 核心亮点

- **会“折叠”的三维山河**：桌 A 呈现基于真实省界与 **802 点赤水河干流** 绘制的白底二维战役图；一键展开后，桌 B 由真实 DEM 高程数据实时隆起为象牙白模三维地形，山谷起伏、渡口高差与四渡全部路线一目了然。
- **双版本统一工程，彻底隔离运行**：一套源码同时承载 **正常讲座版**（档案纸 × 黄铜）与 **毛选讲课版**（宣纸 × 朱砂）；教师端、学生端与 Godot 研究室自动切换视觉主题、数据源与文案覆盖稿，互不串线。
- **苟坝会议推演与课堂门禁协同**：内置苟坝会议多视角史料与时间账推演；学生提交独立判断后，教师汇总全体主机与浏览器端进度、统一点击 **“揭示历史后来”**，自动记录 7 阶段学习轨迹并支持导出。
- **无头显教室也能开箱即用**：Windows 发布包内置免安装 `node.exe` 运行时，双击一键开课即可生成当次随机配对码与全屏二维码；学生在手机/电脑浏览器访问 `/s` 即可体验同源三维白模地形与实时同步。
- **可核验的史实红线底座**：历史口径经多源权威党史文献交叉核对，内置 `canonical_facts.json` 30 条自动化规则与 14 条全局红线守卫，严格区分“部署意图（3 月 20 日电报）”与“执行结果（3 月 21—22 日渡河）”。

---

## 二、版本与课堂形态一览

### 1. 软件内置双发行版

| 软件版本 | 视觉主题 | 教学重心 | 启动标识 | 默认端口 |
| --- | --- | --- | --- | --- |
| **正常讲座版** | 档案纸 + 黄铜 | 战役进程、空间推演、历史现场（非考试，不要求背诵日期） | `--edition lecture`（默认） | `8765` |
| **毛选讲课版** | 宣纸 + 朱砂 | 《毛泽东选集》七篇原著讲读、思想方法与学生批注回收 | `--edition maoxuan` | `8800` |

> **注**：配套《毛泽东思想和中国特色社会主义理论体系概论》第一章第二节“实事求是”的 **毛概讲述版** 课件、讲稿与课堂实录成片随 GitHub Releases 附件一同分发。

### 2. 界面一览

| 教师端控制台与白底省界战役图 | 教师端在线文案编辑与即时同步 |
| :---: | :---: |
| ![教师端总览](tools/teacher/guide/guide_01_overview.png) | ![教师端文案编辑](tools/teacher/guide/guide_02_copy.png) |

---

## 三、快速上手

### 方式 A：直接运行 Windows 免安装发布包（推荐教室使用）

前往本仓库 **Releases** 页面下载 `Spatial-Atlas-20261225-dual-edition.zip` 并解压（**无需在目标电脑安装 Node.js 或 Godot**）：

1. **正常讲座版开课**：双击 `启动-正常讲座版.cmd`（默认端口 `8765`，自动生成随机配对码并打开带码教师端，学生同 Wi-Fi 扫码或访问 `/s`）。
2. **毛选讲课版开课**：双击 `启动-毛选讲课版.cmd`（默认端口 `8800`）。
3. **启动 Godot 3D 研究室**：双击 `ShanheUnified.exe`，或运行 `Start-Host.cmd --host --edition lecture|maoxuan --teacher-host <IP> --teacher-token <配对码> --port <端口>` 连接教师机。

### 方式 B：从源码运行

**环境要求**：Node.js 18+、Chrome / Edge 浏览器；3D 研究室为可选模块，需 Godot 4.7.2（Forward+）。

```bash
# 1. 启动正常讲座版课堂服务（教师端 / + 学生端 /s）
node tools/teacher/server.js --edition lecture --port 8765 --lan

# 2. 启动毛选讲课版课堂服务
node tools/teacher/server.js --edition maoxuan --port 8800 --lan

# Windows 统一命令行入口（支持 --server / --host / --edition / --port / --lan）
Start-Host.cmd --server --edition lecture --port 8765 --lan
Start-Host.cmd --server --edition maoxuan --port 8800 --lan
```

- **本机访问**：不加 `--lan` 时仅监听 `127.0.0.1` 回环地址（本机免配对）；开启 `--lan` 后，非回环访问 `/ws`、`/api/pairing`、`/api/data` 等接口未携带当次有效配对码一律返回 `403`。
- **双版预览与文案隔离**：支持 `?edition=lecture` / `?edition=maoxuan` 预览参数；教师端右上角 **“文案编辑”** 修改后分别保存至运行时目录 `data/copy_overrides/`（不污染默认基线，不纳入 Git 跟踪），支持单阶段一键恢复默认。

#### 启动 Godot 4.7.2 虚拟历史研究室（可选）

```bash
# 正常讲座版
Godot_v4.7.2-stable_win64_console.exe --path . -- --edition=lecture

# 毛选讲课版
Godot_v4.7.2-stable_win64_console.exe --path . -- --edition=maoxuan
```

版本判定顺序：`--edition` 参数 > 环境变量 `SHANHE_EDITION` > 导出特性（`maoxuan` / `lecture`） > 默认 `lecture`（见 `scripts/core/edition.gd`）。无头显设备自动进入桌面漫游模式（`WASD` 移动、`E`/左键交互、`M` 展开/折回桌 B 三维地形、`K` 打开阶段任务、`Tab` 打开课程目录）。

---

## 四、目录结构

```text
.
├── Start-Host.cmd              # 统一启动入口（自动识别源码仓与发布包）
├── 启动-正常讲座版.cmd            # 一键启动正常讲座版（内置配对码与浏览器打开）
├── 启动-毛选讲课版.cmd            # 一键启动毛选讲课版
├── project.godot               # Godot 4.7.2 工程配置
├── tools/
│   ├── export_windows.ps1      # Windows 双版本统一发布包导出脚本
│   └── teacher/                # 教师端 / 学生端网页与 Node 课堂服务
│       ├── server.js           # HTTP / WebSocket 教学会话、地图与文案覆盖接口
│       ├── index.html          # 教师端控制台 / 七讲讲读台
│       ├── student.html        # 学生端 /s（WebGL 白模三维地形 + 双版本内容）
│       ├── anniversary.html    # 长征胜利 90 周年纪念切片页
│       ├── make_qr.py          # 动态二维码生成辅助脚本
│       └── guide/              # 教师端内置图解（PNG）
├── scripts/
│   ├── core/edition.gd         # 双版本判定与数据加载路由
│   ├── ui/ui_theme.gd          # 双版本调色板与界面主题
│   ├── experience/             # 研究室、双桌沙盘、苟坝会议与统一入口
│   ├── map/ & terrain/         # 同源白底省界图与 DEM 三维地形渲染
│   └── session/ & records/     # 课堂联机同步与学习记录
├── scenes/                     # Godot 场景（统一入口、研究室、XR、苟坝会议等）
├── data/
│   ├── editions/lecture/       # 正常讲座版节点数据（timeline_nodes.json）
│   ├── editions/maoxuan/       # 毛选讲课版七讲讲读数据（lectures.json）
│   ├── experience/             # 公共阶段节点基线
│   ├── prototype/              # 省界（provinces_plan.json）、地点与路线数据
│   ├── terrain_real/           # 赤水河干流（802 点）与高程切片
│   └── history/                # 权威来源清单（sources.json）与红线守卫（canonical_facts.json）
├── assets/
│   ├── terrain/shanhe_terrain.glb  # 学生端三维地形网格（白模着色器渲染）
│   ├── fonts/                  # 思源宋体 / 思源黑体（SIL OFL 1.1）
│   └── figures/                # 历史人物与场景素材
└── docs/                       # 审计报告、使用说明与上传边界文档
```

---

## 五、自动化回归与文档索引

```bash
# 1. 教师端服务语法检查
node --check tools/teacher/server.js

# 2. Godot 4.7.2 无头全流程与史实守卫自检
Godot_v4.7.2-stable_win64_console.exe --headless --path . -- --autotest

# 3. Godot 统一入口双版本探针
Godot_v4.7.2-stable_win64_console.exe --headless --path . res://scenes/experience/hub.tscn -- --hubtest --edition=lecture
Godot_v4.7.2-stable_win64_console.exe --headless --path . res://scenes/experience/hub.tscn -- --hubtest --edition=maoxuan
```

### 核心文档与数据来源

- **数据来源、史料索引与授权说明（专门总表）**：[DATA_SOURCES.md](DATA_SOURCES.md)
- 课堂部署与双版本使用说明：[docs/Spatial-Atlas.md](docs/Spatial-Atlas.md)
- 打包前 P0/P1 修复与回归报告：[docs/BUGFIX_REPORT_20261224.md](docs/BUGFIX_REPORT_20261224.md)
- 全量文案史实审查与修正报告：[docs/FACT_AUDIT_REPORT_20261225.md](docs/FACT_AUDIT_REPORT_20261225.md)
- 地理数据审查报告：[docs/GeoAudit-01_地理审查报告.md](docs/GeoAudit-01_地理审查报告.md)
- 人物肖像与授权档案：[docs/苟坝会议人物肖像与授权档案.md](docs/苟坝会议人物肖像与授权档案.md)
- GitHub 仓库边界与发布指南：[docs/GitHub上传说明.md](docs/GitHub上传说明.md)

---

## 六、Releases 大文件附件说明

本仓库仅保存源码、教学数据与核心资产；以下大体积成品通过 **GitHub Releases** 分发（不进入 Git 历史）：

- `Spatial-Atlas-20261225-dual-edition.zip`：Windows 免安装双版本统一发布包（含 `ShanheUnified.exe`、内置 `node.exe` 运行时与许可文件）
- `折叠的山河-项目精华演示片-20261225.mp4`：3 分钟实机 3D 沙盘与双版本协同精华演示片
- `折叠的山河-正常讲座版-课堂实录-短VR演示版-20261225.mp4`：93 分钟正常讲座版完整课堂实录（含 8 段实机 3D 演示）
- `折叠的山河-毛概讲述版-课堂实录-短VR演示版-20261225.mp4`：91 分钟毛概讲述版完整课堂实录（含 7 段实机 3D 演示与随堂测验）
- 终版配套 PPT、讲稿、断句稿与 `SHA256SUMS.txt` 全量校验清单

---

## 七、合规声明与已知边界

1. **地图审图状态（`unapproved`）**：省界示意线、AWS DEM 地形、OpenStreetMap 802 点赤水河干流及天地图路线派生图仅用于**校内教学与赛事评审**；公开上线、出版或对外传播前须按《地图管理条例》履行审图流程或替换标准地图。
2. **史实口径边界**：历史内容以 `docs/第一关_四渡赤水_历史内容基线_v0.1.md` 与 `data/history/canonical_facts.json` 为准入基线；四渡赤水“3 月 20 日部署电报”与“3 月 21—22 日实际执行”严格分离，皎平渡船只与天数并列保留权威党史文献记载。
3. **实机待测边界**：真 OpenXR 头显透视与手柄交互、大班真实教室 Wi-Fi 多终端并发压测需在对应实机环境补测；无头显电脑使用桌面漫游或单眼模拟视野运行。

---

## 八、许可与致谢

- **项目代码与原创教学资产**：参赛作品，限校内教学与赛事评审交流使用。
- **开源字体（`assets/fonts/`）**：思源宋体 / 思源黑体（Noto Serif SC / Noto Sans SC），采用 [SIL Open Font License 1.1](https://scripts.sil.org/OFL)。
- **矢量河道数据**：赤水河干流源自 OpenStreetMap 贡献者，采用 ODbL 1.0（详见 `data/terrain_real/chishui_river_layer.json`）。
- **引擎与运行时**：基于 Godot Engine 4.7.2（MIT License）与 Node.js（MIT License，随 Windows 发布包 `Notices/` 附完整许可文本）。
