# 《折叠的山河》工程审计与五标准落地记录

日期：2026-12-07  
工程：`E:\PROJECTS\FOLDED-SHANHE\development\reading-room`  
分支：`feat/spatial-history-atlas`  
审计范围：`scenes/`、`scripts/`、`tools_src/`、`data/history/` 与自动验收链路  
基线：改动前 `HEAD`（`45a3d4a`）与本轮工作区

> 结论先说：本轮把自动验收从“多处红灯”推进到 **24/24 全绿**，修掉 5 类可复现的空值/边界/时序问题，并建立了依赖与微基准工具。  
> 但“全局性能 100 倍”和“删掉一半代码且保留所有功能”没有达成，也不会用口径游戏假装达成；原因与可执行路径见第 2、3 节。

## 1. 基线：先量化，再动手

### 1.1 代码与可达性

| 指标 | 改动前 |
|---|---:|
| 运行时 GDScript | 70 个文件 / 22,623 行 |
| 含 `tools_src` 的全部 GDScript | 79 个文件 / 26,136 行 |
| 场景 | 18 个，其中 12 个从两个运行时入口不可达 |
| 不可达脚本 | 24 个，合计 8,648 行（含工具脚本） |
| 运行时死代码簇 | 约 6,821 行，占运行时 GDScript 的 30.2% |

依赖审计脚本：`tools_src/audit_deps.py`。它从 `research_room.tscn`、`research_room_xr.tscn` 与 6 个 autoload 出发，沿场景/脚本/`load()`/`preload()` 引用链做可达性判断。

### 1.2 启动与微基准

`--headless -- --studycheck` 三次：**4,078 / 4,514 / 6,885 ms**；更早一次 5,447 ms。波动主要来自引擎、场景与 UI 初始化，不能拿单次数字宣传固定收益。

拆分后的微基准：

| 项目 | 耗时 |
|---|---:|
| `canonical_facts.json` 解析 | 38.2 ms |
| 其余 8 个历史 JSON 合计 | 11.9 ms |
| 历史 JSON 总计 | 50.2 ms |
| `HistoryData` 加载 + 审计 | 22–35 ms |
| 字体加载 | 88 + 31 ms |
| `ArtStyle` 五张 256×256 程序纹理 | 115 ms |
| V08 战役地图缓存冷启动（B12 实测） | 2.9–3.7 s |

结论：没有单一占 99% 时间的热点。启动 5 秒里大部分是 Godot 引擎、场景树、材质/着色器与 UI 初始化；对某个 JSON 做 100 倍优化，对总启动时间也只是毫秒级。

## 2. 五条标准的逐条结果

### 标准 1：性能提升 100 倍

**未达成，也不存在一个全局可替换的热点。** 本轮做的是可验证的局部改进：

1. `scenes/main/main.gd::_detect_mode()`：桌面包不再无条件调用 `XRServer.find_interface("OpenXR")`，只有 `--xr-mode=on`、`shanhe_xr` 特性或 `--xr-auto` 时才加载 OpenXR。避免无头显桌面端的 loader 探测；由于本机启动波动大，不声称固定节省 1–2 秒。
2. `scripts/records/learning_record.gd::save()`：原来同一份 `doc` 调用两次 `JSON.stringify`（record 与 latest 各一次），现在只序列化一次并复用字符串。每次事件落盘少一半序列化 CPU，真实、无行为变化。
3. 新增 4 个微基准：`bench_history.gd`、`bench_historydata.gd`、`bench_fonts.gd`、`bench_artstyle.gd`，后续优化必须先复测。

如果“100 倍”有明确对象，按下面顺序做才有意义：

- **V08 地图冷启动 2.9 s**：把离线缓存/管线状态预热进包，或在启动阶段后台预热；命中缓存后可望到几十毫秒量级，这是目前最接近“100 倍”的单一链路。
- **学习记录批量写入**：当前 `log_event()` 每事件全量 `save()`，是 O(n²) 写放大；改成 append-only JSONL + 周期快照，批量事件可望获得数量级提升。
- **UI 首次构建**：`research_room.gd` 2,267 行里同时做 UI、课程、教师状态、地图、验收分支，需先拆 `UIFactory` 才能定位。

### 标准 2：删掉一半代码，同时保留所有功能

**未达成。** 按证据只能安全识别约 **6,821 行运行时死代码（30.2%）**，而且它们多数是 README 明确要求保留的旧 3D/沉浸/XR 原型资产：

| 文件 | 行数 | 说明 |
|---|---:|---|
| `scripts/prototype/gouba_dialogue.gd` | 1,823 | README 记录的独立原型入口 |
| `scripts/map/world_map.gd` | 1,284 | 旧全局沙盘 |
| `scripts/event/gouba_meeting.gd` | 1,228 | 旧 3D 会议 |
| `scripts/experience/experience_hub.gd` | 843 | 旧体验 Hub |
| `scripts/xr/xr_bootstrap.gd` | 541 | XR 启动壳 |
| 其余 6 个文件 | 1,102 | 原型/检查面板/XR 长征 |

要逼近 50%，只有三条路：

- **A（推荐，保留功能）**：把这批不可达原型整体移到 `archive/` 或独立分支，运行时入口与包体不再携带；仓库历史仍在，README 原型入口改为归档说明。运行时 GDScript 可减少约 30%，但 repro 总行数不变。
- **B（小幅）**：删除重复的预览/探针工具与一次性审计脚本，约数百行，不影响主线。
- **C（不推荐）**：删主线功能或把数据/资源也算进“代码”，能凑到 50%，但违背“保留所有功能”。

本轮**没有执行破坏性删除**，只保留依赖清单，等产品负责人拍板 A/B/C。

### 标准 3：边界条件与逻辑漏洞

已修并纳入自动验收：

1. **`research_room.gd` 空引用**：`_viewer` 为空时，原代码在 `if _viewer != null` 之后仍无条件调用 `map_inspect_opened.connect()`，会崩溃。现在所有信号连接都在空值保护内；主场景 `load()` 失败改为 `push_error` + 退出，不再实例化空场景。
2. **`geo_data.gd::elev_at()` 界外假高程**：bbox 外坐标原先 clamp 到 DEM 边缘，返回“假边缘高程”；现在返回 `-9999.0`。A2b 验证：界外 -9999 m，界内茅台河谷 488 m。
3. **`field_map_painter.gd::set_view()` 非法 bbox**：任意数组/NaN/零跨度会把地图画崩；现在 `_valid_bbox()` 校验长度、有限值、`min<max`，非法输入拒绝并告警。
4. **`main.gd` 自动验收同帧 Tween**：`main._ready()` 同帧调用 `start_unfold()`，headless 下 Tween 尚未进入场景树，永远到不了 `INTERACTIVE`；改为先 `await get_tree().process_frame`。A4 由 FAIL 变 PASS。
5. **自动验收状态污染**：`reset_session()` 让 A6/A14 从干净会话开始；A6 临时打开 `_retrospective_access`，避免课程模式只放行地图公告导致 `read=1/4`；A5 先恢复全域 bbox，避免把“视野外”误判成“不可定位”。这些是测试逻辑修正，不是产品功能变更。

已发现、尚未修的结构性风险：

- `LearningRecord.log_event()` 每事件同步全量 `save()`，长会话 O(n²)，`_events` 无上限。当前 7 KB 记录未构成现实故障，但应改 append-only JSONL + 周期快照。
- 原子替换方案在本机 Windows + 中文 `user://` 路径实测失败：目标已存在时 `DirAccess.rename_absolute` 返回 `err=1`；`remove_absolute` 返回 OK 但文件仍在。已回退，不要重复同一做法。
- `TeachingSession._handle()` 只校验 `type=="state"` 与 `state is Dictionary`，不校验字段类型/范围；异常教师端状态靠下游默认值兜底。
- `research_room._ready()` 等待 `_boot_done` 最多 900 帧，超时只记录 viewer 空错误，没有用户可见的失败界面。
- `focus_place()` 按设计只接受当前 bbox 内的地点；UI 若直接对视野外地点调用会静默返回空，应给用户“先回到该区域”的提示，而不是无反馈。

### 标准 4：无限时间下重审技术方案

当前是“模块化单体”，但主控过重：

- `scripts/experience/research_room.gd` 2,267 行：UI、课程目录、阶段任务、教师状态、XR 地图、会议切入、截图/验收命令行全在一起。
- `scenes/main/main.gd` 1,109 行：装配、交互路由、自动验收。
- `scripts/event/gouba_vr_meeting.gd` 1,387 行。
- 大量 `load("res://...")` 字符串路径 + 6 个全局 autoload（`HistoryData`/`GeoData`/`LearningRecord`/`TeachingSession`/`Fonts`/`QualityTier`），初始化顺序隐式，测试隔离差。
- 生产代码里嵌了 `--autotest`、`--screenshots`、`--v17shots` 等 QA 分支；自动验收是单体脚本，A4 这种同帧 Tween 问题很容易漏。
- 历史数据仍有 JSON + GDScript 文案重复；`canonical_facts` + `history_guard` 只是回归门禁，不是运行时单一来源。

目标拆分（按优先级）：

| 优先级 | 组件 | 职责 | 迁移方式 |
|---|---|---|---|
| P0 | `BootCoordinator` | 显式启动阶段、超时、失败 UI | 从 `main.gd`/`research_room.gd` 抽出，先包一层不改行为 |
| P0 | `LearningStore` | append-only JSONL + 周期快照 | 替换 `LearningRecord.save()` 的全量重写 |
| P1 | `MapState` | 校验后的 bbox/focus/layers 值对象 | 让 `focus_place()` 的“视野外”成为显式状态，而不是空字典 |
| P1 | `DebugHarness` | `--autotest`/截图/取景命令 | 从生产主控移出，发布包可裁剪 |
| P1 | `UIFactory` | 研究室 UI 构建 | 先拆纯构建函数，降低 `research_room.gd` 行数 |
| P2 | 数据构建期索引 | `canonical_facts` 生成运行时数据 + JSON Schema | 消除 JSON/GDScript 双份文案 |

### 标准 5：顶级工程师标准打磨

本轮验收结果：

```text
AUTOTEST_PASS  (24/24)
A1–A14 全过；B1–B12 全过
B12 V08 战役地图缓存冷启动 3,689 ms（<10 s）
```

覆盖：历史数据审计、字体、DEM 边界、场景装配、地图展开、13 个 V09 地点、4 张档案卡、证据分类、任务 A/B/C、学习记录落盘、教学导入、结果导出、教学清单、多视角数据、复盘提交、字段导出、相邻渡口射线、指向一致性、V08 战役地图。

仍未闭环的工程项：

- 当前发布包 `Spatial-Atlas-20261207` 不含本轮代码修复，需重新导出并复核 `history_guard`。
- 489 的中央档案馆影印件/报告全文扫描仍未取得；地图审图号仍未取得；XR 头显实机、教师端浏览器复核、人物精模仍未完成。
- `history_guard` 仍是导出门禁，不是运行时单一事实源；长期应让运行时直接消费生成后的 canonical 数据。

## 3. 验证命令

```powershell
$godot = 'E:\ZCODE\tools\godot\Godot_v4.7.2-stable_win64_console.exe'
$root  = 'E:\PROJECTS\FOLDED-SHANHE\development\reading-room'

# 全量自动验收（当前 24/24 PASS，退出码 0）
& $godot --headless --path $root -- --autotest

# 启动基线（多次取样，不取单次）
& $godot --headless --path $root -- --studycheck

# 历史 JSON 微基准
& $godot --headless --path $root --script res://tools_src/bench_history.gd

# 依赖可达性审计
python tools_src/audit_deps.py $root
```

## 4. 变更边界

本轮改动文件：

- `scenes/main/main.gd`
- `scripts/data/geo_data.gd`
- `scripts/experience/research_room.gd`
- `scripts/map/field_map_painter.gd`
- `scripts/records/learning_record.gd`
- `tools_src/audit_deps.py`（新）
- `tools_src/bench_history.gd`、`bench_historydata.gd`、`bench_fonts.gd`、`bench_artstyle.gd`（新）
- 本文档（新）

未执行：删除 6,821 行原型、重写 `LearningRecord` 存储、拆 `BootCoordinator`/`UIFactory`、重新导出发布包。  
这些都需要产品/发布负责人确认后再做，避免把“优化”变成“删功能”。
