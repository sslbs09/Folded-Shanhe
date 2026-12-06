# 《折叠的山河》第一关：一封电报与一条河

广东生态工程职业学院 2026 年"数智新技艺"作品遴选活动 参赛作品
纪念中国工农红军长征胜利 90 周年

**作品定位**：可用于高校思政课堂的完整教学模块（不是普通长征 VR 展览）。
本仓库为第一关教学模块 v0.2（按《教学定位纠偏_V4指令》由技术样机最小改动升级）。

拟应用课程：高职《毛泽东思想和中国特色社会主义理论体系概论》（拟应用主题：从四渡赤水理解实事求是、理论与实际相结合、具体问题具体分析；**章节对应与教学表述待思政教师审看确认**）。

学习者扮演**当代历史资料研究者**，在虚拟档案研究室中完成 20 分钟四阶段教学闭环：
**阶段1 教师导入 → 阶段2 VR实践（读档案 / 地图展开三维地形 / 任务A 时间与事件 / 任务B 史料与地形 / 任务C 理论联系 / 证据分类）→ 阶段3 课堂研讨 → 阶段4 学习评价（导出四项可检查学习成果）**。

教师材料：`docs/教师使用说明.md`、`docs/学生任务与评价依据.md`、`docs/历史脚本_教师审看版.md`。

地理数据审查：`docs/GeoAudit-01_地理审查报告.md`（坐标系/投影误差/DEM 一致性/公开地图审核事项）。
结论摘要：全链路 WGS84、未用 GCJ-02；苟坝点位为 OSM 候选（±300 m），打鼓新场与金沙县官方县域范围/海拔带一致；
公开或参赛展示前仍需学校办理地图审核或改用标准地图（工程自检不能代替行政审批）。

---

## 1. 运行环境

- Windows 11 + Godot **4.7.2 stable**（标准版，无需 .NET）
- 显卡需支持 Vulkan（Forward+ 渲染器）；亦可用 `--rendering-driver opengl3` 兼容模式
- VR（可选）：OpenXR 运行时（不绑定具体头显/运行时）。启动模式显式区分：
  `desktop`（不请求 XR）/ `xr-auto`（有运行时进 XR，否则桌面回退）/ `xr-on`（强制 XR，不可用则明确退出 2/3）。
  详见 `docs/V11_XR启动模式与实机验收.md`。**本机无运行时/头显，VR 实机验证仍为待测。**

## 2. 快速启动

```bash
# 方式一：编辑器打开
Godot_v4.7.2-stable_win64.exe --path E:\PROJECTS\FOLDED-SHANHE\development\reading-room

# 方式二：桌面主流程（默认，完全不请求 OpenXR）
启动_XR.bat desktop

# 方式三：XR（auto=有运行时进 XR，否则桌面回退；on=强制 XR，失败明确退出）
启动_XR.bat auto
启动_XR.bat on
```

### 研究室双桌 + 教师 2.5D 战役地图（V17，默认入口）

```bash
# 1) 启动教学会话服务（仅本机；--lan 开启局域网并生成随机配对码）
node tools/teacher/server.js
# 或双击 tools/teacher/启动教师控制台.bat

# 2) 学生端：虚拟历史研究室（桌 A 真实地理二维图 / 桌 B 同视野 DEM 地形 / 可进入苟坝会议）
Godot_v4.7.2-stable_win64_console.exe --path E:\\ZCODE\\work\\FOLDED-SHANHE-VR --scene res://scenes/experience/research_room.tscn
```

同一份 `GeoData`（locations_v09 / ops_v09 / map_view / DEM / hillshade）驱动教师地图、桌 A、桌 B 与会议沙盘；
教师改动先在网页预览，点“发布到学生端”才通过 WebSocket 下发。详见
`docs/V17_统一数据与教师战役地图.md`（数据来源、坐标核对、预览/发布、XR 入口、验证与未完成项）。
XR 入口：`scenes/xr/research_room_xr.tscn`（`启动_XR.bat auto|on`；无头显时仅桌面模拟）。

### 完整体验（V12）：全局长征沙盘 → 苟坝 VR 会议 → 复盘

```bash
# 桌面（无需 XR Runtime）：全局沙盘 → 历史主线 7 节点 → 苟坝空间面板会议 → 判断/揭示 → 复盘/导出
Godot_v4.7.2-stable_win64_console.exe --path E:\PROJECTS\FOLDED-SHANHE\development\reading-room --scene res://scenes/experience/long_march.tscn

# XR 入口（研究室双桌；需 OpenXR 运行时）
Godot_v4.7.2-stable_win64_console.exe --path . --scene res://scenes/xr/research_room_xr.tscn --xr-mode on
```

说明：`docs/V12_完整体验.md`（V12 流程/空间面板/沙盘/门禁）与
`docs/V13_会议室主场景纠偏.md`（V13：会议室主场景）与
`docs/V14_会议人物重建.md`（V14：低模红军人物）与
`docs/V15_会议室与沙盘视觉定稿.md`（V15：厚木桌 + 实体木框沙盘 + 纸张卷宗 UI）与
`docs/V15_实机走查与修复.md`（房间八机位走查、时间门控与局部观察底座）与
`docs/V16_研究室双桌与教师联动.md`（V16：恢复研究室双桌与教师 WS 会话）与
`docs/V17_统一数据与教师战役地图.md`（V17：统一 GeoData、教师 2.5D 战役地图、桌 A/B 真实 DEM、XR 入口）与
`docs/教师操作说明_V17.md` / `docs/学生操作说明_V17.md` / `docs/作品介绍与演示流程_V17.md` /
`docs/正式公开合规待办_V17.md` / `docs/README_最终交付_V17.md`（参赛交付与合规边界）。
Windows 演示包：`builds/LongMarchV12/`（桌面）与 `builds/LongMarchV12_XR/`（XR 入口），由 `tools/export_windows.ps1` 生成。

### 苟坝会议推演原型（路线调整，独立场景）

```bash
# 左人物 / 中对话 / 右地点快照与兵线态势；复用既有 Beat/claims/史料
Godot_v4.7.2-stable_win64_console.exe --path E:\PROJECTS\FOLDED-SHANHE\development\reading-room --scene res://scenes/prototype/gouba_dialogue.tscn
```

说明：`docs/苟坝会议推演UI原型.md`（布局/交互/自检）、
`docs/苟坝会议人物肖像与授权档案.md`（六人肖像的来源/授权/年代与“照片≠观点”规则）与
`docs/苟坝会议推演_与3D会议路线取舍.md`（为何不再强化 3D 会场演出）。
旧 3D 会议/沉浸/XR 场景保留，但降级为非主线资产。

### 桌面调试 / 投屏操作（教学模块 v0.2）

| 输入 | 功能 |
| --- | --- |
| 点击画面 | 锁定准星（Esc 释放/关面板） |
| WASD / 鼠标 | 移动 / 环视 |
| E 或 左键 | 与准星目标交互（读档案 / 展开地图 / 定位渡口 / 开托盘 / 复盘屏） |
| 右键拖动 | 旋转地形沙盘（展开后） |
| 滚轮 | 缩放地形沙盘 |
| **F / R / B / C / T** | 教学导入 / 任务A / 任务B提交 / 任务C / 证据分类 |
| **O** | 导出学习结果包（阶段4，供教师核查四项成果） |
| M / L | 展开地图 / 学习记录目录 |

### 自动验收（P0 + 教学闭环自检，无需显示器）

```bash
Godot_v4.7.2-stable_win64_console.exe --headless --path E:\PROJECTS\FOLDED-SHANHE\development\reading-room -- --autotest
# A1–A9 功能 + A10–A14 教学闭环；输出 AUTOTEST_PASS / AUTOTEST_FAIL，退出码 0/1
```

### 演示截图采集

```bash
Godot_v4.7.2-stable_win64_console.exe --xr-mode off --path E:\PROJECTS\FOLDED-SHANHE\development\reading-room -- --screenshots --shot-dir=<目录>
```

### 工程审计（2026-12-07）

性能基线、依赖可达性、边界修复与架构重审见
[`docs/ENGINEERING_AUDIT_2026-12-07.md`](docs/ENGINEERING_AUDIT_2026-12-07.md)。
当前 headless 自动验收 **24/24 PASS**（`AUTOTEST_PASS`，退出码 0）；
V08 战役地图冷启动由 2.9–3.7 s 降到 **0.35–0.57 s**（地形遮挡改为 DEM 高度场采样，见报告）。

## 3. 目录结构

```
data/history/          历史与教学数据（JSON，可独立替换审查）
  ├ sources.json         S01–S07 来源登记
  ├ fact_cards.json      H-01–H-06 核心事实卡 + 重要区分条款
  ├ events.json          时间轴事件（部署≠执行 规则）
  ├ places.json          渡口地点（示意位置 + 别名注记）
  ├ documents.json       工作台档案卡内容
  ├ evidence_items.json  证据分类任务（6条，含判定依据）
  ├ review_task.json     任务A（部署 vs 执行 判别 + 错误陈述纠正）
  └ teaching_flow.json   教学流程（目标/导入/任务B/C/研讨/评价/评分/投屏）
scenes/main/           main.tscn + main.gd（主控装配）
scripts/
  ├ history/             HistoryData autoload（加载 + 审计）
  ├ records/             LearningRecord autoload（学习记录落盘）
  ├ core/                FontProvider / TextureFactory
  ├ terrain/             TerrainGenerator / MapPainter / TerrainViewer（地图展开）
  ├ archive/             ArchiveDocument（档案卡道具）
  ├ interaction/         Interactable / InteractionSystem / Desktop / XR 装具
  ├ room/                RoomBuilder / HUD / TimelineBoard / ResultBoard / WallBoard
  └ ui/                  UITheme / ReaderPanel / EvidencePanel / ReviewPanel
                         / IntroPanel(导入) / LocatePanel(任务B) / EssayPanel(任务C)
docs/                  交付文档（启动方法 / 测试报告 / XR状态 / 来源清单 / 截图
                        / 教师使用说明 / 学生任务与评价依据 / 历史脚本审看版 / V4指令存档）
assets/fonts/          思源黑体 CN Regular（SIL OFL 1.1 开源许可）
```

## 4. 历史内容边界（重要）

- 唯一准入基线：`docs/第一关_四渡赤水_历史内容基线_v0.1.md`
- 所有界面文字可追溯到来源编号（S01–S07）与事实卡编号（H-01–H-06）
- 三维地形为**程序生成的概略教学示意模型**，不标注经纬度、不输出精确行军路径/兵力动画
- 部署（3.20 计划）与实施（3.21–22 执行）在时间轴、档案卡、复盘面板中始终分开呈现
- 电文全文待权威版本核对后录入，当前仅使用关键摘录并明确标注"待核"

## 5. 许可与字体

- 项目代码：参赛作品，仅限赛事用途
- 思源黑体：SIL Open Font License 1.1（可随项目分发）
