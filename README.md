# 《折叠的山河》第一关：一封电报与一条河

广东生态工程职业学院 2026 年"数智新技艺"作品遴选活动 参赛作品
纪念中国工农红军长征胜利 90 周年

**作品定位**：历史档案与空间推演相结合的 VR 交互教学作品（不是普通长征 VR 展览）。
本仓库为第一关垂直切片 v0.1。

学习者扮演**当代历史资料研究者**：在虚拟档案研究室中阅读档案 → 展开"四渡赤水"示意地图为概略三维河谷地形 → 定位渡口地点 → 完成证据分类 → 复盘"部署 vs 执行"。

---

## 1. 运行环境

- Windows 11 + Godot **4.7.2 stable**（标准版，无需 .NET）
- 显卡需支持 Vulkan（Forward+ 渲染器）；亦可用 `--rendering-driver opengl3` 兼容模式
- VR（可选）：OpenXR 运行时（如 SteamVR / Oculus）。**无头显时自动回退桌面调试模式**

## 2. 快速启动

```bash
# 方式一：编辑器打开
Godot_v4.7.2-stable_win64.exe --path E:\ZCODE\work\FOLDED-SHANHE-VR

# 方式二：直接运行（无头显机器推荐加 --xr-mode off 避免 OpenXR 探测等待）
Godot_v4.7.2-stable_win64.exe --path E:\ZCODE\work\FOLDED-SHANHE-VR --xr-mode off
```

### 桌面调试操作

| 输入 | 功能 |
| --- | --- |
| 点击画面 | 锁定准星（Esc 释放） |
| WASD / 鼠标 | 移动 / 环视 |
| E 或 左键 | 与准星目标交互（读档案 / 展开地图 / 定位渡口 / 开托盘 / 复盘屏） |
| 右键拖动 | 旋转地形沙盘（展开后） |
| 滚轮 | 缩放地形沙盘 |
| T / R / M / L | 快捷打开：证据分类 / 复盘 / 展开地图 / 学习记录 |

### 自动验收（P0 自检，无需显示器）

```bash
Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path E:\ZCODE\work\FOLDED-SHANHE-VR -- --autotest
# 输出 AUTOTEST_PASS / AUTOTEST_FAIL，退出码 0/1
```

### 演示截图采集

```bash
Godot_v4.7.2-stable_win64_console.exe --xr-mode off --path E:\ZCODE\work\FOLDED-SHANHE-VR -- --screenshots --shot-dir=<目录>
```

## 3. 目录结构

```
data/history/          历史数据（JSON，可独立替换审查）
  ├ sources.json         S01–S07 来源登记
  ├ fact_cards.json      H-01–H-06 核心事实卡 + 重要区分条款
  ├ events.json          时间轴事件（部署≠执行 规则）
  ├ places.json          渡口地点（示意位置 + 别名注记）
  ├ documents.json       工作台档案卡内容
  ├ evidence_items.json  证据分类任务（6条，含判定依据）
  └ review_task.json     复盘任务（部署 vs 执行）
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
docs/                  交付文档（启动方法 / 测试报告 / XR状态 / 来源清单 / 截图）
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
